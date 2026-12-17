#!/usr/bin/env python3
"""
NDVICam - Cliente de captura y subida  (corre EN la Raspberry Pi)
==================================================================

Captura el par de imagenes RGB / IR conmutando el filtro IR-Cut por GPIO
y las sube a la coleccion 'capturas' de PocketBase.

Si la red falla, el par NO se pierde: queda en una cola local y se
reintenta en la siguiente ejecucion. Eso importa en campo, donde la
cobertura es intermitente.

Compatible con Raspberry Pi OS Buster / Bullseye (pila legacy de camara,
raspistill) y Python 3.7 en adelante.

-------------------------------------------------------------------------
INSTALACION EN LA PLACA
    sudo apt install python3-requests python3-gpiozero

USO
    # Comprobar que alcanza el servidor antes de salir a campo
    python3 ndvicam_subir.py --servidor http://127.0.0.1:8090 --probar

    # Capturar 5 pares, uno cada 10 s, en la parcela norte
    python3 ndvicam_subir.py --servidor http://127.0.0.1:8090 \
        --sesion parcela-norte --parcela "Lote 3 Norte" --pares 5 --cada 10

    # Reintentar lo que quedo pendiente por falta de red
    python3 ndvicam_subir.py --servidor http://127.0.0.1:8090 --pendientes

    # Ver que capturas ya estan en el servidor
    python3 ndvicam_subir.py --servidor http://127.0.0.1:8090 --listar

    # Probar el flujo completo sin camara (en una PC, por ejemplo)
    python3 ndvicam_subir.py --sin-camara --pares 1
-------------------------------------------------------------------------
"""
import argparse
import json
import os
import shutil
import socket
import subprocess
import sys
import time
from datetime import datetime

try:
    import requests
except ImportError:
    sys.exit("Falta la libreria requests.  Instala con: "
             "sudo apt install python3-requests")

# --- Valores por defecto ---------------------------------------------------
SERVIDOR = os.environ.get("NDVICAM_SERVIDOR", "http://127.0.0.1:8090")
USUARIO = os.environ.get("NDVICAM_USUARIO", "raspberry@ndvicam.local")
CLAVE = os.environ.get("NDVICAM_CLAVE", "")

COLECCION = "capturas"
PIN_FILTRO = 17            # GPIO que mueve el mecanismo IR-Cut
COLA = os.path.expanduser("~/ndvicam_pendientes")
ALMACEN = os.path.expanduser("~/Desktop/NDVIPhotos/capturas")  # copia local de lo ya subido
ANCHO, ALTO = 1280, 960    # el sensor OV5647 da hasta 2592x1944

# Ajustes de la camara que cambia la app de administracion (pestana Ajustes).
# Si el archivo no existe o esta mal, se usan los valores de arriba.
try:
    with open(os.path.expanduser("~pi/ndvicam_config.json"), encoding="utf-8") as _f:
        AJUSTES = json.load(_f)
except (OSError, ValueError):
    AJUSTES = {}
ANCHO = int(AJUSTES.get("ancho", ANCHO))
ALTO = int(AJUSTES.get("alto", ALTO))
CALIDAD = int(AJUSTES.get("calidad", 90))
ROTACION = int(AJUSTES.get("rotacion", 0))
ESPERA_FILTRO = float(AJUSTES.get("espera_filtro", 1.5))


# ==========================================================================
# Filtro IR-Cut
# ==========================================================================
class Filtro:
    """Conmuta el filtro IR-Cut por GPIO.

    Convencion tomada de la memoria del prototipo:
        nivel alto (on)  -> filtro IR puesto   -> imagen RGB
        nivel bajo (off) -> filtro IR retirado -> imagen infrarroja

    Si el cableado quedo al reves, usa --invertir-filtro.
    """

    def __init__(self, simulado=False, invertido=False):
        self.simulado = simulado
        self.invertido = invertido
        self.pin = None
        if simulado:
            return
        try:
            from gpiozero import LED
            self.pin = LED(PIN_FILTRO)
        except Exception as e:                      # noqa: BLE001
            print(f"  [aviso] GPIO no disponible ({e}); se simula el filtro")
            self.simulado = True

    def _poner(self, alto):
        if self.invertido:
            alto = not alto
        if self.simulado or self.pin is None:
            return
        self.pin.on() if alto else self.pin.off()

    def rgb(self):
        self._poner(True)

    def infrarrojo(self):
        self._poner(False)

    def cerrar(self):
        if self.pin is not None:
            try:
                self.rgb()          # deja la camara en modo visible
                self.pin.close()
            except Exception:       # noqa: BLE001
                pass


# ==========================================================================
# Captura
# ==========================================================================
def capturar(ruta, sin_camara=False):
    """Toma una foto con raspistill. Devuelve True si el archivo existe."""
    if sin_camara:
        # JPEG minimo valido, para probar el flujo sin hardware
        with open(ruta, "wb") as f:
            f.write(bytes.fromhex(
                "ffd8ffe000104a46494600010100000100010000ffdb004300"
                "0806060706050807070709090807"
                "0a0c140d0c0b0b0c1912130f141d1a1f1e1d1a1c1c20242e27"
                "20222c231c1c28372829"
                "2c30313434341f27393d38323c2e333431ffc0000b08000100"
                "0101011100ffc40014"
                "0001000000000000000000000000000000ffda0008010100003f"
                "00d2cf20ffd9"))
        return True

    cmd = ["raspistill", "-o", ruta, "-w", str(ANCHO), "-h", str(ALTO),
           "-q", str(CALIDAD), "-n", "-t", "800"]
    if ROTACION:
        cmd += ["-rot", str(ROTACION)]
    try:
        subprocess.run(cmd, check=True, timeout=30,
                       stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    except FileNotFoundError:
        print("  [error] no se encontro raspistill. Si el sistema es "
              "Bookworm, usa rpicam-still o habilita la pila legacy.")
        return False
    except subprocess.CalledProcessError as e:
        print(f"  [error] raspistill fallo: "
              f"{e.stderr.decode(errors='replace').strip()[:120]}")
        return False
    except subprocess.TimeoutExpired:
        print("  [error] raspistill no respondio en 30 s")
        return False
    return os.path.isfile(ruta)


def capturar_par(carpeta, filtro, sin_camara=False):
    """Captura RGB e IR del mismo objetivo. Devuelve (rgb, ir) o None."""
    rgb = os.path.join(carpeta, "rgb.jpg")
    ir = os.path.join(carpeta, "ir.jpg")

    filtro.rgb()
    time.sleep(ESPERA_FILTRO)       # el mecanismo es lento, no lo apures
    if not capturar(rgb, sin_camara):
        return None

    filtro.infrarrojo()
    time.sleep(ESPERA_FILTRO)
    if not capturar(ir, sin_camara):
        return None

    filtro.rgb()
    return rgb, ir


# ==========================================================================
# PocketBase
# ==========================================================================
class Servidor:
    def __init__(self, base, usuario, clave):
        self.base = base.rstrip("/")
        self.usuario = usuario
        self.clave = clave
        self.sesion = requests.Session()
        self.token = None

    def alcanzable(self, timeout=5):
        try:
            r = self.sesion.get(f"{self.base}/api/health", timeout=timeout)
            return r.status_code == 200
        except requests.exceptions.RequestException:
            return False

    def entrar(self):
        try:
            r = self.sesion.post(
                f"{self.base}/api/collections/users/auth-with-password",
                json={"identity": self.usuario, "password": self.clave},
                timeout=10)
        except requests.exceptions.RequestException as e:
            print(f"  [error] sin conexion con {self.base}: {e}")
            return False
        if r.status_code != 200:
            print(f"  [error] login rechazado: "
                  f"{r.json().get('message', r.status_code)}")
            return False
        d = r.json()
        self.token = d["token"]
        print(f"  [auth] conectado como "
              f"{d['record'].get('name') or d['record']['email']}")
        return True

    def subir(self, rgb, ir, meta):
        """Sube un par. Devuelve el registro creado, o None si fallo."""
        try:
            with open(rgb, "rb") as f_rgb, open(ir, "rb") as f_ir:
                r = self.sesion.post(
                    f"{self.base}/api/collections/{COLECCION}/records",
                    headers={"Authorization": self.token},
                    data=meta,
                    files={"img_rgb": ("rgb.jpg", f_rgb, "image/jpeg"),
                           "img_ir": ("ir.jpg", f_ir, "image/jpeg")},
                    timeout=120)
        except requests.exceptions.RequestException as e:
            print(f"  [red] fallo la subida: {e}")
            return None
        if r.status_code == 200:
            return r.json()
        print(f"  [error] HTTP {r.status_code}: {r.text[:200]}")
        return None

    def listar(self, limite=20):
        """Trae las capturas mas recientes ya subidas al servidor."""
        try:
            r = self.sesion.get(
                f"{self.base}/api/collections/{COLECCION}/records",
                headers={"Authorization": self.token},
                params={"sort": "-created", "perPage": limite}, timeout=15)
        except requests.exceptions.RequestException as e:
            print(f"  [error] sin conexion: {e}")
            return None
        if r.status_code != 200:
            print(f"  [error] HTTP {r.status_code}: {r.text[:200]}")
            return None
        return r.json()


# ==========================================================================
# Cola local
# ==========================================================================
def nueva_carpeta():
    sello = datetime.now().strftime("%Y%m%d-%H%M%S-%f")[:-3]
    ruta = os.path.join(COLA, sello)
    os.makedirs(ruta, exist_ok=True)
    return ruta


def archivar(carpeta):
    """Mueve un par ya subido de la cola al almacen local y devuelve la ruta nueva."""
    os.makedirs(ALMACEN, exist_ok=True)
    destino = os.path.join(ALMACEN, os.path.basename(carpeta))
    shutil.move(carpeta, destino)
    return destino


def guardar_meta(carpeta, meta):
    with open(os.path.join(carpeta, "meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, ensure_ascii=False, indent=2)


def pendientes():
    if not os.path.isdir(COLA):
        return []
    salida = []
    for nombre in sorted(os.listdir(COLA)):
        c = os.path.join(COLA, nombre)
        if (os.path.isdir(c)
                and os.path.isfile(os.path.join(c, "rgb.jpg"))
                and os.path.isfile(os.path.join(c, "ir.jpg"))
                and os.path.isfile(os.path.join(c, "meta.json"))):
            salida.append(c)
    return salida


def vaciar_cola(srv):
    lista = pendientes()
    if not lista:
        print("  no hay capturas pendientes")
        return 0, 0
    print(f"  {len(lista)} captura(s) pendiente(s)")
    subidas = 0
    for carpeta in lista:
        with open(os.path.join(carpeta, "meta.json"), encoding="utf-8") as f:
            meta = json.load(f)
        rec = srv.subir(os.path.join(carpeta, "rgb.jpg"),
                        os.path.join(carpeta, "ir.jpg"), meta)
        if rec:
            print(f"  [ok] {os.path.basename(carpeta)} -> id={rec['id']}")
            archivar(carpeta)
            subidas += 1
        else:
            print(f"  [pendiente] {os.path.basename(carpeta)} se reintentara")
    return subidas, len(lista) - subidas


# ==========================================================================
def main():
    p = argparse.ArgumentParser(
        description="Captura pares RGB/IR y los sube a PocketBase.")
    p.add_argument("--servidor", default=SERVIDOR,
                   help=f"URL de PocketBase (por defecto {SERVIDOR})")
    p.add_argument("--sesion", default="",
                   help="Etiqueta de la corrida (por defecto la fecha)")
    p.add_argument("--parcela", default="", help="Parcela o lote")
    p.add_argument("--notas", default="", help="Observaciones de campo")
    p.add_argument("--pares", type=int, default=int(AJUSTES.get("pares", 1)),
                   help="Cuantos pares capturar")
    p.add_argument("--cada", type=float, default=float(AJUSTES.get("cada", 5.0)),
                   help="Segundos entre pares")
    p.add_argument("--sin-camara", action="store_true",
                   help="Simula la captura, para probar sin hardware")
    p.add_argument("--invertir-filtro", action="store_true",
                   help="Invierte la logica del GPIO del filtro")
    p.add_argument("--probar", action="store_true",
                   help="Solo comprueba conectividad y login, no captura")
    p.add_argument("--pendientes", action="store_true",
                   help="Solo reintenta la cola local, no captura")
    p.add_argument("--listar", action="store_true",
                   help="Muestra las capturas ya subidas al servidor")
    args = p.parse_args()

    equipo = socket.gethostname()
    sesion = args.sesion or datetime.now().strftime("%Y%m%d-%H%M")

    print(f"\nNDVICam - cliente de captura")
    print(f"  servidor   : {args.servidor}")
    print(f"  dispositivo: {equipo}")
    print(f"  cola local : {COLA}\n")

    srv = Servidor(args.servidor, USUARIO, CLAVE)

    # --- Modo comprobacion ------------------------------------------------
    if args.probar:
        print("Comprobando conectividad...")
        if not srv.alcanzable():
            print(f"  [FALLO] no responde {args.servidor}/api/health")
            print("\n  Revisa, en este orden:")
            print("   1. Que PocketBase corra con --http 0.0.0.0:8090")
            print("      (por defecto solo escucha en 127.0.0.1 y la placa")
            print("       no lo alcanza)")
            print("   2. Que el firewall de Windows permita el puerto 8090")
            print("      en redes privadas")
            print("   3. Que ambos equipos se vean:  ping <ip-del-servidor>")
            print("      Las redes escolares suelen aislar a los clientes")
            print("      entre si; si es el caso, usa el hotspot del celular")
            return 1
        print("  [ok] el servidor responde")
        if not srv.entrar():
            return 1
        print(f"  [ok] {len(pendientes())} captura(s) en la cola local")
        print("\nListo para capturar.\n")
        return 0

    # --- Modo listado -------------------------------------------------------
    if args.listar:
        if not srv.alcanzable() or not srv.entrar():
            return 1
        d = srv.listar()
        if d is None:
            return 1
        print(f"  {d['totalItems']} captura(s) en el servidor "
              f"(mostrando hasta {len(d['items'])}):\n")
        for c in d["items"]:
            print(f"  {c['id']}  sesion={c.get('sesion') or '-':<16} "
                  f"parcela={c.get('parcela') or '-':<14} "
                  f"{c.get('created', '')[:16]}")
            if c.get("img_rgb"):
                print(f"      RGB: {srv.base}/api/files/{COLECCION}/"
                      f"{c['id']}/{c['img_rgb']}")
            if c.get("img_ir"):
                print(f"      IR : {srv.base}/api/files/{COLECCION}/"
                      f"{c['id']}/{c['img_ir']}")
        print()
        return 0

    # --- Modo reintento ---------------------------------------------------
    if args.pendientes:
        if not srv.entrar():
            return 1
        subidas, fallidas = vaciar_cola(srv)
        print(f"\nsubidas: {subidas}   siguen pendientes: {fallidas}\n")
        return 0 if fallidas == 0 else 1

    # --- Captura ----------------------------------------------------------
    hay_red = srv.alcanzable(timeout=4) and srv.entrar()
    if not hay_red:
        print("  [aviso] sin servidor: las capturas quedaran en la cola "
              "local\n")

    filtro = Filtro(simulado=args.sin_camara,
                    invertido=args.invertir_filtro or bool(AJUSTES.get("invertir_filtro")))
    guardadas = en_cola = 0

    try:
        for n in range(1, args.pares + 1):
            print(f"[{n}/{args.pares}] capturando par RGB + IR...")
            carpeta = nueva_carpeta()
            par = capturar_par(carpeta, filtro, args.sin_camara)
            if par is None:
                print("  [error] no se pudo completar el par, se descarta")
                shutil.rmtree(carpeta, ignore_errors=True)
                continue

            meta = {"sesion": sesion, "secuencia": n, "parcela": args.parcela,
                    "notas": args.notas, "dispositivo": equipo}
            guardar_meta(carpeta, meta)

            rec = srv.subir(par[0], par[1], meta) if hay_red else None
            if rec:
                print(f"  [ok] subido id={rec['id']}")
                print(f"       {srv.base}/api/files/{COLECCION}/"
                      f"{rec['id']}/{rec['img_rgb']}")
                print(f"       copia en la Pi: {archivar(carpeta)}")
                guardadas += 1
            else:
                print(f"  [cola] guardado en {carpeta}")
                en_cola += 1

            if n < args.pares:
                time.sleep(args.cada)
    except KeyboardInterrupt:
        print("\n  interrumpido")
    finally:
        filtro.cerrar()

    print(f"\nsubidas: {guardadas}   en cola local: {en_cola}")
    if en_cola:
        print("Cuando vuelva la red:")
        print(f"  python3 {os.path.basename(__file__)} "
              f"--servidor {args.servidor} --pendientes")
    print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
