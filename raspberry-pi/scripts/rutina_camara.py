#!/usr/bin/env python3
import sys
import os
import json
import time
import subprocess
import re
from datetime import datetime


CARPETA_FOTOS = os.path.expanduser("~/Desktop/NDVIPhotos")

def responder_json(status, mensaje, datos=None):
    respuesta = {
        "status": status,
        "message": mensaje,
        "timestamp": datetime.now().isoformat(),
        "data": datos if datos else {}
    }
    print(json.dumps(respuesta,indent=4, ensure_ascii=False))
    sys.exit(0 if status == "success" else 1)

def tomar_foto():
    # Toma el par RGB/IR y lo sube a PocketBase con el mismo script que "capturar".
    sesion = "camara-" + datetime.now().strftime("%Y%m%d-%H%M")
    proceso = subprocess.run([sys.executable, os.path.join(CARPETA_FOTOS, "ndvicam_subir.py"), "--sesion", sesion],
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
    salida = proceso.stdout
    subido = re.search(r"subido id=(\w+)\s+(\S+)\s+copia en la Pi: (\S+)", salida)
    if subido:
        responder_json("success", "Fotografia tomada y subida a PocketBase", {
            "record_id": subido.group(1),
            "sesion": sesion,
            "url_rgb": subido.group(2),
            "folder": subido.group(3)
        })
    cola = re.search(r"\[cola\] guardado en (\S+)", salida)
    if cola:
        responder_json("error", "Fotografia tomada pero sin conexion con PocketBase; quedo en cola", {
            "folder": cola.group(1),
            "reintentar": "python3 ndvicam_subir.py --pendientes"
        })
    responder_json("error", "No se pudo tomar la fotografia", {
        "detalle_error": salida.strip()[-500:]
    })

def programar_foto(fecha_hora_str):
    try:
        target_time = datetime.strptime(fecha_hora_str, "%d/%m/%Y %H:%M")
        now = datetime.now()
        diferencia = (target_time - now).total_seconds()

        if diferencia <= 0:
            tomar_foto()
            return
        time.sleep(diferencia)
        tomar_foto()
    except ValueError:
        responder_json("error", "Formato de fehca u hora no valido. Usa el formato: DD/MM/YYYY HH:MM")

def main():
    args = sys.argv[1:]

    if len(args) == 0:
        responder_json("error", "Sintacis incorrecta. Uso: camara -t now o camara - 'DD/MM/YYYY HH:MM'")
    
    
    if args[0] == "-t":
        if len(args) < 2:
            responder_json("error", "Debe de indicar 'now' o una fecha/hora valida.")
        opcion = args [1].lower()
    
        if opcion == "now":
            tomar_foto()
        else:
            fecha_str = " ".join(args[1:])
            programar_foto(fecha_str)
    else:
        responder_json("error", f"Opcion no reconocida: {args[0]}")
if __name__ == "__main__":
    main()
