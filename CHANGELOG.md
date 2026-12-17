# Cambios

Formato basado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/).

## [2.1.0] - 2026-11-25

### Agregado
- App iOS: pestañas de análisis del índice de vegetación y estadísticas, con imágenes de referencia (planta sana y con estrés).

## [2.0.0] - 2026-10-23

### Agregado
- PocketBase corriendo **en la Raspberry Pi**, con galería pública y panel de administración web.
- Rutas `/api/ndvicam/*`: comandos de la Pi, ajustes (cámara, nombre, zona horaria), Wi-Fi, sistema, almacén y captura.
- `ndvicam_subir.py`: captura del par RGB/IR conmutando el filtro IR-Cut y cola local si no hay red.
- Comando `camara -t now` (`rutina_camara.py`) con respuesta en JSON.
- Apps de administración: iPhone (SwiftUI, compilada desde Windows con xtool) y Android (Delphi FMX).
- Las 3 ventanas de demostración al prender la Pi.

### Cambiado
- La PC ya no guarda las fotos: sólo controla la Pi (el router no deja que la Pi abra conexiones hacia la PC).

## [1.0.0] - 2026-09-09

### Agregado
- Primer prototipo: captura con `picamera`, índice con OpenCV (`NDVIPhotos.py`) y PocketBase en la laptop.
- Gestor de grabaciones por consola y demo de tiempo real (SSE).
