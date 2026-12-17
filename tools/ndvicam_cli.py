"""
NDVICam - Gestor de grabaciones sobre PocketBase
=================================================
Menu de consola para listar, subir, ver y borrar los clips de video
almacenados en el backend PocketBase del proyecto NDVICam.

Uso:  python ndvicam_cli.py
Requiere:  pip install requests   y el servidor PocketBase corriendo.
"""
import getpass
import mimetypes
import os
import sys
import webbrowser
from datetime import datetime

import requests

BASE = "http://127.0.0.1:8090"
COLECCION = "grabaciones"

# Cuenta del dispositivo (permisos acotados: puede leer y subir, no borrar)
DISPOSITIVO_EMAIL = "raspberry@ndvicam.local"
DISPOSITIVO_PASS = os.environ.get("NDVICAM_CLAVE", "")  # clave de la cuenta del dispositivo

ANCHO = 78


# --------------------------------------------------------------------------
# Utilidades de presentacion
# --------------------------------------------------------------------------
def titulo(texto):
    print("\n" + "=" * ANCHO)
    print(f" {texto}")
    print("=" * ANCHO)


def aviso(texto):
    print(f"  [!] {texto}")


def ok(texto):
    print(f"  [OK] {texto}")


def fecha_corta(iso):
    """'2026-09-09 15:29:42.469Z' -> '09/09/2026 15:29'"""
    try:
        return datetime.strptime(iso[:19], "%Y-%m-%d %H:%M:%S").strftime(
            "%d/%m/%Y %H:%M")
    except (ValueError, TypeError):
        return iso or "-"


def pedir(mensaje, defecto=""):
    txt = input(f"  {mensaje}" + (f" [{defecto}]" if defecto else "") + ": ")
    return txt.strip() or defecto


# --------------------------------------------------------------------------
# Cliente de PocketBase
# --------------------------------------------------------------------------
class ClientePocketBase:
    def __init__(self):
        self.sesion = requests.Session()
        self.token = None
        self.usuario = None
        self.es_admin = False

    def login(self, coleccion, identity, password):
        r = self.sesion.post(
            f"{BASE}/api/collections/{coleccion}/auth-with-password",
            json={"identity": identity, "password": password}, timeout=10)
        if r.status_code != 200:
            return False, r.json().get("message", f"HTTP {r.status_code}")
        datos = r.json()
        self.token = datos["token"]
        self.usuario = datos["record"].get("name") or datos["record"]["email"]
        self.es_admin = coleccion == "_superusers"
        return True, self.usuario

    @property
    def cabeceras(self):
        return {"Authorization": self.token} if self.token else {}

    def listar(self):
        r = self.sesion.get(
            f"{BASE}/api/collections/{COLECCION}/records",
            params={"sort": "-created", "perPage": 200},
            headers=self.cabeceras, timeout=10)
        r.raise_for_status()
        return r.json()["items"]

    def subir(self, ruta, campos):
        tipo = mimetypes.guess_type(ruta)[0] or "video/mp4"
        with open(ruta, "rb") as f:
            r = self.sesion.post(
                f"{BASE}/api/collections/{COLECCION}/records",
                headers=self.cabeceras, data=campos,
                files={"clip": (os.path.basename(ruta), f, tipo)}, timeout=120)
        return r

    def borrar(self, rec_id):
        return self.sesion.delete(
            f"{BASE}/api/collections/{COLECCION}/records/{rec_id}",
            headers=self.cabeceras, timeout=10)

    @staticmethod
    def url_video(rec):
        if not rec.get("clip"):
            return None
        return f"{BASE}/api/files/{COLECCION}/{rec['id']}/{rec['clip']}"


# --------------------------------------------------------------------------
# Pantallas
# --------------------------------------------------------------------------
def autenticar(pb):
    titulo("NDVICam - Acceso")
    print("  1) Dispositivo   (Raspberry Pi - puede ver y subir)")
    print("  2) Administrador (superusuario - ademas puede borrar)")
    opcion = pedir("Opcion", "1")

    if opcion == "2":
        correo = pedir("Correo de superusuario")
        clave = getpass.getpass("  Contrasena: ")
        bien, msg = pb.login("_superusers", correo, clave)
    else:
        bien, msg = pb.login("users", DISPOSITIVO_EMAIL, DISPOSITIVO_PASS)

    if not bien:
        aviso(f"No se pudo iniciar sesion: {msg}")
        return False
    rol = "administrador" if pb.es_admin else "dispositivo"
    ok(f"Conectado como {msg} ({rol})")
    return True


def mostrar_lista(grabaciones):
    titulo(f"Grabaciones almacenadas ({len(grabaciones)})")
    if not grabaciones:
        aviso("No hay grabaciones todavia. Usa la opcion 2 para subir una.")
        return
    print(f"  {'#':<3} {'SESION':<14} {'ESP':<4} {'DUR':>5}  "
          f"{'FECHA':<17} ARCHIVO")
    print("  " + "-" * (ANCHO - 4))
    for i, g in enumerate(grabaciones, 1):
        archivo = g.get("clip") or "(sin video)"
        if len(archivo) > 24:
            archivo = archivo[:21] + "..."
        dur = str(g.get("duracion") or 0) + "s"
        print(f"  {i:<3} {(g.get('sesion') or '-')[:14]:<14} "
              f"{(g.get('espectro') or '-'):<4} {dur:>5}  "
              f"{fecha_corta(g.get('created')):<17} {archivo}")


def elegir(grabaciones, accion):
    if not grabaciones:
        aviso(f"No hay grabaciones para {accion}.")
        return None
    mostrar_lista(grabaciones)
    txt = pedir(f"\n  Numero a {accion} (Enter para cancelar)")
    if not txt:
        return None
    if not txt.isdigit() or not 1 <= int(txt) <= len(grabaciones):
        aviso("Numero fuera de rango.")
        return None
    return grabaciones[int(txt) - 1]


def ver_video(pb, grabaciones):
    rec = elegir(grabaciones, "reproducir")
    if not rec:
        return
    url = pb.url_video(rec)
    if not url:
        aviso("Ese registro no tiene archivo de video adjunto.")
        return

    titulo(f"Grabacion {rec['id']}")
    print(f"  Sesion    : {rec.get('sesion') or '-'}")
    print(f"  Secuencia : {rec.get('secuencia')}")
    print(f"  Espectro  : {rec.get('espectro') or '-'}")
    print(f"  Duracion  : {rec.get('duracion')} s")
    print(f"  Notas     : {rec.get('notas') or '-'}")
    print(f"  Creado    : {fecha_corta(rec.get('created'))}")
    print(f"\n  Enlace para reproducir:\n\n    {url}\n")
    print(f"  Para descargar en vez de reproducir:\n\n    {url}?download=1\n")

    if pedir("Abrir en el navegador? (s/n)", "s").lower().startswith("s"):
        webbrowser.open(url)
        ok("Abierto en el navegador.")


def subir_video(pb):
    titulo("Subir una grabacion")
    ruta = pedir("Ruta del archivo de video").strip('"')
    if not os.path.isfile(ruta):
        aviso(f"No existe el archivo: {ruta}")
        return
    tam = os.path.getsize(ruta)
    print(f"  Archivo: {os.path.basename(ruta)} ({tam / 1048576:.2f} MB)")
    if tam > 50 * 1024 * 1024:
        aviso("Pesa mas de 50 MB, el campo 'clip' lo va a rechazar.")
        return

    campos = {
        "sesion": pedir("Sesion", "parcela-01"),
        "secuencia": pedir("Secuencia", "1"),
        "duracion": pedir("Duracion en segundos", "20"),
        "espectro": pedir("Espectro (rgb/ir)", "rgb"),
        "notas": pedir("Notas", ""),
    }
    if campos["espectro"] not in ("rgb", "ir"):
        aviso("El espectro debe ser 'rgb' o 'ir'.")
        return

    print("\n  Subiendo...")
    r = pb.subir(ruta, campos)
    if r.status_code == 200:
        rec = r.json()
        ok(f"Subido. id={rec['id']}  archivo={rec['clip']}")
        print(f"       {pb.url_video(rec)}")
    else:
        aviso(f"Fallo (HTTP {r.status_code}): {r.text[:300]}")


def borrar_video(pb, grabaciones):
    rec = elegir(grabaciones, "borrar")
    if not rec:
        return
    print(f"\n  Vas a borrar: {rec.get('sesion')} / {rec.get('clip') or '-'}")
    if pedir("Seguro? escribe 'si' para confirmar").lower() != "si":
        aviso("Cancelado.")
        return
    r = pb.borrar(rec["id"])
    if r.status_code == 204:
        ok("Grabacion eliminada.")
    elif r.status_code == 403:
        aviso("Permiso denegado: la regla deleteRule solo permite borrar a "
              "superusuarios. Vuelve a entrar con la opcion 2.")
    else:
        aviso(f"Fallo (HTTP {r.status_code}): {r.text[:200]}")


# --------------------------------------------------------------------------
def main():
    pb = ClientePocketBase()
    try:
        pb.sesion.get(f"{BASE}/api/health", timeout=5)
    except requests.exceptions.RequestException:
        aviso(f"No hay respuesta de PocketBase en {BASE}")
        aviso("Levanta el servidor con:  .\\pocketbase.exe serve")
        sys.exit(1)

    if not autenticar(pb):
        sys.exit(1)

    while True:
        try:
            grabaciones = pb.listar()
        except requests.exceptions.RequestException as e:
            aviso(f"Error consultando el servidor: {e}")
            break

        titulo("NDVICam - Menu principal")
        print(f"  1) Ver la lista de grabaciones      ({len(grabaciones)})")
        print("  2) Subir un video")
        print("  3) Elegir y reproducir un video")
        print("  4) Borrar una grabacion")
        print("  5) Salir")
        opcion = pedir("\n  Opcion")

        if opcion == "1":
            mostrar_lista(grabaciones)
        elif opcion == "2":
            subir_video(pb)
        elif opcion == "3":
            ver_video(pb, grabaciones)
        elif opcion == "4":
            borrar_video(pb, grabaciones)
        elif opcion in ("5", "q", ""):
            print("\n  Hasta luego.\n")
            break
        else:
            aviso("Opcion no valida.")


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\n\n  Interrumpido.\n")
