#!/usr/bin/env python3
"""Ventana 3: muestra cada segundo como quedan las capturas guardadas en PocketBase."""
import json
import os
import time
import urllib.request

API = "http://127.0.0.1:8090/api/collections/capturas/records?sort=-created&perPage=2"
STORAGE = os.path.expanduser("~/pocketbase/pb_data/storage")
VERDE, AMARILLO, GRIS, NEGRITA, FIN = "\033[32m", "\033[33m", "\033[90m", "\033[1m", "\033[0m"


def tamano(ruta):
    b = os.path.getsize(ruta)
    return f"{b / 1024:.0f} KB" if b < 1024 * 1024 else f"{b / 1024 / 1024:.1f} MB"


ultimo_total = None
nuevo_hasta = 0
while True:
    lineas = [f"{NEGRITA}POCKETBASE · colección capturas{FIN}   {GRIS}{time.strftime('%H:%M:%S')}{FIN}"]
    try:
        d = json.load(urllib.request.urlopen(API, timeout=3))
        total = d["totalItems"]
        if ultimo_total is not None and total > ultimo_total:
            nuevo_hasta = time.time() + 8
        ultimo_total = total
        aviso = f"  {AMARILLO}<< NUEVO REGISTRO{FIN}" if time.time() < nuevo_hasta else ""
        lineas.append(f"Registros en la base: {NEGRITA}{total}{FIN}{aviso}")
        for i, r in enumerate(d["items"]):
            lineas.append("")
            color = AMARILLO if i == 0 and aviso else VERDE
            lineas.append(f"{color}registro {r['id']}{FIN}  {GRIS}{r['created'][:19]} UTC{FIN}")
            lineas.append(f"  sesion: {r.get('sesion') or '-'}   secuencia: {r.get('secuencia')}   dispositivo: {r.get('dispositivo') or '-'}")
            carpeta = os.path.join(STORAGE, r["collectionId"], r["id"])
            for campo in ("img_rgb", "img_ir"):
                archivo = r.get(campo)
                ruta = os.path.join(carpeta, archivo) if archivo else ""
                peso = tamano(ruta) if archivo and os.path.isfile(ruta) else "?"
                lineas.append(f"  {campo}: {archivo or '-'}  ({peso})")
            if i == 0:
                lineas.append(f"  {GRIS}archivo en disco: pb_data/storage/{r['collectionId']}/{r['id']}/{FIN}")
        if not d["items"]:
            lineas.append("")
            lineas.append(f"{GRIS}Todavía no hay capturas. Escribe 'capturar' en la ventana 1.{FIN}")
    except Exception as e:  # PocketBase apagado o reiniciando: se reintenta solo
        lineas.append(f"{AMARILLO}Sin respuesta de PocketBase ({e.__class__.__name__}), reintentando...{FIN}")
    print("\033[H\033[2J" + "\n".join(lineas), flush=True)
    time.sleep(1)
