"""
Demo de suscripcion realtime (SSE) a PocketBase - Proyecto NDVICam.

Escucha la coleccion 'grabaciones' y muestra en vivo las altas, cambios
y bajas. Es lo que haria la app movil para enterarse de un clip nuevo
sin estar preguntando cada N segundos.

El registro de prueba se limpia al terminar. Si se ejecuta con la cuenta
del dispositivo, el borrado devuelve 403 (deleteRule solo admite
superusuarios) y el programa indica como eliminarlo.

Uso:
    python realtime_demo.py                      # como dispositivo
    python realtime_demo.py correo contrasena    # como superusuario
"""
import json
import os
import sys
import threading
import time

import requests

BASE = "http://127.0.0.1:8090"
DISPOSITIVO_EMAIL = "raspberry@ndvicam.local"
DISPOSITIVO_PASS = os.environ.get("NDVICAM_CLAVE", "")  # clave de la cuenta del dispositivo

sesion = requests.Session()

# 1) Autenticacion -----------------------------------------------------------
if len(sys.argv) >= 3:
    coleccion, identity, password = "_superusers", sys.argv[1], sys.argv[2]
else:
    coleccion, identity, password = "users", DISPOSITIVO_EMAIL, DISPOSITIVO_PASS

r = sesion.post(f"{BASE}/api/collections/{coleccion}/auth-with-password",
                json={"identity": identity, "password": password}, timeout=10)
if r.status_code != 200:
    print(f"[auth] fallo: {r.json().get('message', r.status_code)}")
    sys.exit(1)

auth = r.json()
token = auth["token"]
quien = auth["record"].get("name") or auth["record"]["email"]
print(f"[auth] conectado como {quien}")

cabeceras = {"Authorization": token}
recibidos = []
listo = threading.Event()


# 2) Escucha del canal SSE ---------------------------------------------------
def escuchar():
    """Mantiene abierta la conexion SSE y procesa los eventos."""
    with sesion.get(f"{BASE}/api/realtime", stream=True,
                    headers=cabeceras, timeout=60) as resp:
        evento, datos = None, None
        for linea in resp.iter_lines(decode_unicode=True):
            if linea is None:
                continue
            if linea.startswith("event:"):
                evento = linea[6:].strip()
            elif linea.startswith("data:"):
                datos = linea[5:].strip()
            elif linea == "":  # fin de bloque
                if evento == "PB_CONNECT":
                    client_id = json.loads(datos)["clientId"]
                    print(f"[sse]  conectado, clientId={client_id[:12]}...")
                    sesion.post(f"{BASE}/api/realtime",
                                json={"clientId": client_id,
                                      "subscriptions": ["grabaciones"]},
                                headers=cabeceras, timeout=10)
                    print("[sse]  suscrito a 'grabaciones'")
                    listo.set()
                elif evento == "grabaciones" and datos:
                    d = json.loads(datos)
                    rec = d.get("record", {})
                    print(f"  [EVENTO] {d.get('action', '?').upper():6} "
                          f"id={rec.get('id')} "
                          f"sesion={rec.get('sesion')!r} "
                          f"notas={rec.get('notas')!r}")
                    recibidos.append(d)
                evento, datos = None, None


threading.Thread(target=escuchar, daemon=True).start()
if not listo.wait(timeout=15):
    print("[sse]  no se pudo establecer la suscripcion")
    sys.exit(1)
time.sleep(1)

URL_REC = f"{BASE}/api/collections/grabaciones/records"

# 3) Alta --------------------------------------------------------------------
print("\n--- 1/3  se crea una grabacion desde otro cliente ---")
nuevo = sesion.post(URL_REC, headers=cabeceras,
                    data={"sesion": "demo-realtime", "secuencia": 1,
                          "duracion": 30, "espectro": "ir",
                          "notas": "registro temporal de la demo"},
                    timeout=10).json()
rec_id = nuevo["id"]
print(f"  [post]   creado id={rec_id}")
time.sleep(1.5)

# 4) Cambio ------------------------------------------------------------------
print("\n--- 2/3  se modifica el mismo registro ---")
sesion.patch(f"{URL_REC}/{rec_id}", headers=cabeceras,
             data={"notas": "metadatos corregidos"}, timeout=10)
print(f"  [patch]  actualizado id={rec_id}")
time.sleep(1.5)

# 5) Baja y limpieza ---------------------------------------------------------
print("\n--- 3/3  se elimina el registro temporal ---")
resp = sesion.delete(f"{URL_REC}/{rec_id}", headers=cabeceras, timeout=10)
if resp.status_code == 204:
    print(f"  [delete] eliminado id={rec_id}")
elif resp.status_code == 403:
    print("  [delete] HTTP 403 - la cuenta del dispositivo no puede borrar")
    print("           (deleteRule esta en null: solo superusuarios)")
    print(f"           El registro {rec_id} quedo en la base de datos.")
    print("           Para eliminarlo: python ndvicam_cli.py -> opcion 2 "
          "(administrador) -> opcion 4")
else:
    print(f"  [delete] HTTP {resp.status_code}")
time.sleep(1.5)

print(f"\nEventos recibidos en vivo: {len(recibidos)}")
for d in recibidos:
    print(f"  - {d.get('action')}")
