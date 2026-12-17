import cv2
import numpy as np
import os
import time
from datetime import datetime

import requests  # sudo apt install python3-requests

# Intentar importar controlador de cámara
try:
    from picamera2 import Picamera2
    USAR_PICAMERA2 = True
except ImportError:
    import picamera
    USAR_PICAMERA2 = False

# --- PocketBase ---
SERVIDOR = "http://192.168.1.100:8090"  # IP de la laptop en la red de la Raspberry
USUARIO = "raspberry@ndvicam.local"
CLAVE = os.environ.get("NDVICAM_CLAVE", "")  # clave de la cuenta del dispositivo


def tomar_foto_raw(ruta):
    """Captura la imagen original desde el sensor CSI."""
    if USAR_PICAMERA2:
        picam2 = Picamera2()
        config = picam2.create_preview_configuration(main={"size": (1920, 1080)})
        picam2.configure(config)
        picam2.start()
        time.sleep(2)
        picam2.capture_file(ruta)
        picam2.stop()
        picam2.close()
    else:
        with picamera.PiCamera() as camera:
            camera.resolution = (1920, 1080)
            camera.start_preview()
            time.sleep(2)
            camera.capture(ruta)


def generar_ndvi(ruta_origen, ruta_destino):
    """Calcula el índice NDVI: (NIR - Red) / (NIR + Red)"""
    img = cv2.imread(ruta_origen)
    if img is None:
        raise ValueError("No se pudo cargar la imagen capturada.")

    # Convertir canales a tipo flotante para evitar desbordamientos
    b, g, r = cv2.split(img.astype(float))

    # En cámaras con filtro NoIR, el canal azul/rojo se usa para NIR
    bottom = (r + b)
    bottom[bottom == 0] = 0.01  # Evitar división entre cero

    ndvi = (r - b) / bottom

    # Normalizar NDVI a escala de grises de 0 a 255
    ndvi_normalizado = cv2.normalize(ndvi, None, 0, 255, cv2.NORM_MINMAX, cv2.CV_8U)

    # Aplicar mapa de color para resaltar la vegetación
    ndvi_colormapped = cv2.applyColorMap(ndvi_normalizado, cv2.COLORMAP_JET)

    cv2.imwrite(ruta_destino, ndvi_colormapped)


def subir_a_pocketbase(ruta_raw, ruta_ndvi, sesion):
    """Sube el par (foto original, NDVI procesado) a la coleccion 'capturas'."""
    r = requests.post(
        f"{SERVIDOR}/api/collections/users/auth-with-password",
        json={"identity": USUARIO, "password": CLAVE}, timeout=10)
    r.raise_for_status()
    token = r.json()["token"]

    with open(ruta_raw, "rb") as f_rgb, open(ruta_ndvi, "rb") as f_ndvi:
        resp = requests.post(
            f"{SERVIDOR}/api/collections/capturas/records",
            headers={"Authorization": token},
            data={
                "sesion": sesion,
                # img_ir aqui NO es una foto infrarroja real: es el NDVI
                # calculado por canal R/B de una sola toma (ver generar_ndvi).
                "notas": "img_ir = salida NDVI coloreada, no captura infrarroja real",
            },
            files={
                "img_rgb": (os.path.basename(ruta_raw), f_rgb, "image/jpeg"),
                "img_ir": (os.path.basename(ruta_ndvi), f_ndvi, "image/jpeg"),
            },
            timeout=60)
    resp.raise_for_status()
    print(f"[OK] Subido a PocketBase: id={resp.json()['id']}")


def main():
    carpeta = os.path.expanduser("~/Desktop/NDVIPhotos")
    if not os.path.exists(carpeta):
        os.makedirs(carpeta)

    timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    ruta_raw = os.path.join(carpeta, f"RAW_{timestamp}.jpg")
    ruta_ndvi = os.path.join(carpeta, f"NDVI_{timestamp}.jpg")

    try:
        print("[1/3] Capturando imagen...")
        tomar_foto_raw(ruta_raw)

        print("[2/3] Procesando índice NDVI...")
        generar_ndvi(ruta_raw, ruta_ndvi)
        print(f"[ÉXITO] NDVI guardado en: {ruta_ndvi}")

        print("[3/3] Subiendo a PocketBase...")
        subir_a_pocketbase(ruta_raw, ruta_ndvi, sesion=timestamp)
    except requests.exceptions.RequestException as e:
        print(f"[ERROR] No se pudo subir a PocketBase: {e}")
        print(f"        Las imagenes quedaron guardadas localmente en {carpeta}")
    except Exception as e:
        print(f"[ERROR] Falló la ejecución: {e}")


if __name__ == "__main__":
    main()
