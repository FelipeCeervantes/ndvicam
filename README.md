<div align="center">

# 🌱 NDVICam — Raspberry Pi

**Cámara multiespectral (RGB + infrarrojo) con Raspberry Pi para estimar la salud de los cultivos, con servidor PocketBase en la propia placa y apps de administración para iPhone y Android.**

[![Revisión](https://github.com/FelipeCeervantes/ndvicam/actions/workflows/revision.yml/badge.svg)](../../actions/workflows/revision.yml)
![Raspberry Pi](https://img.shields.io/badge/Raspberry%20Pi-OV5647%20IR--Cut-C51A4A?logo=raspberrypi&logoColor=white)
![PocketBase](https://img.shields.io/badge/PocketBase-0.x-B8DBE4)
![Python](https://img.shields.io/badge/Python-3.7%2B-3776AB?logo=python&logoColor=white)
![iOS](https://img.shields.io/badge/iOS-SwiftUI-0A84FF?logo=swift&logoColor=white)
![Android](https://img.shields.io/badge/Android-Delphi%20FMX-EE1F35)
[![Licencia: MIT](https://img.shields.io/badge/licencia-MIT-yellow.svg)](LICENSE)

<img src="docs/capturas/00_arquitectura.png" alt="Arquitectura: la Pi captura, guarda y sirve las fotos; la PC sólo la controla" width="760">

</div>

> Copia pública del proyecto para portafolio (TecNM campus Tlajomulco). El repositorio de desarrollo es privado.


---

## Contenido

- [Qué hace](#qué-hace)
- [Arquitectura](#arquitectura)
- [Estructura del repositorio](#estructura-del-repositorio)
- [Puesta en marcha](#puesta-en-marcha)
- [API](#api)
- [Documentación](#documentación)
- [Licencia](#licencia)

## Qué hace

- **Toma pares de fotos RGB e infrarrojo** con una cámara OV5647 con filtro IR-Cut, conmutando el filtro por GPIO17.
- **Guarda y sirve todo desde la Pi** con PocketBase: colección `capturas`, galería pública y panel de administración web.
- **No pierde fotos sin red:** si no alcanza el servidor, el par queda en una cola local y se reintenta después.
- **Se administra desde el celular:** app de iPhone (SwiftUI) y de Android (Delphi FMX) para ver las fotos, mandar comandos a la Pi, revisar el almacenamiento, cambiar el Wi-Fi y ajustar la cámara.
- **Análisis de vegetación** en la app de iPhone: índice por foto, estadísticas y referencias de planta sana y con estrés.

<p align="center">
  <img src="docs/capturas/09_foto_rgb.jpg" alt="Foto RGB" width="300">
  <img src="docs/capturas/10_foto_ir.jpg" alt="Foto infrarroja" width="300">
  <br><sub>Un par de la cámara: RGB (izquierda) e infrarrojo (derecha).</sub>
</p>

## Arquitectura

```mermaid
flowchart LR
    subgraph Pi["Raspberry Pi"]
        CAM["Cámara OV5647<br/>filtro IR-Cut (GPIO17)"]
        SUB["ndvicam_subir.py<br/>captura el par RGB/IR"]
        COLA[("Cola local<br/>~/ndvicam_pendientes")]
        PB["PocketBase :8090<br/>capturas · galería · /api/ndvicam/*"]
        CAM --> SUB
        SUB -- "sube el par" --> PB
        SUB -. "sin red" .-> COLA
        COLA -. "reintenta" .-> SUB
    end
    IOS["App iPhone<br/>NDVICamMonitor"] -- HTTP --> PB
    AND["App Android<br/>NDVICamAdmin"] -- HTTP --> PB
    WEB["Navegador<br/>galería y panel admin"] -- HTTP --> PB
```

PocketBase corre **en la Pi** porque el router de la escuela no deja que la Pi abra conexiones hacia la PC.
Para acceder desde fuera de la red se puede usar un túnel de Cloudflare.

## Estructura del repositorio

```
.
├── raspberry-pi/
│   ├── scripts/              # ndvicam_subir.py (captura y subida) y rutina_camara.py (comando "camara -t now")
│   ├── demo_ventanas/        # Las 3 ventanas que se abren al prender la Pi
│   └── legacy/               # NDVIPhotos.py: primer prototipo con OpenCV
├── server/pocketbase/
│   ├── pb_hooks/             # Rutas /api/ndvicam/* (comandos, ajustes, Wi-Fi, sistema, captura)
│   ├── pb_migrations/        # Colecciones capturas, programas y la cuenta del dispositivo
│   └── pb_public/            # Galería pública (index.html) y panel de administración (admin.html)
├── apps/
│   ├── ios/                  # NDVICamMonitor (SwiftUI, se compila con xtool desde Windows)
│   ├── android-delphi/       # NDVICamAdmin (RAD Studio 12, FireMonkey)
│   └── desktop-delphi/       # NDVICamMonitor de escritorio (FireMonkey)
├── tools/                    # CLI de consola, demo realtime (SSE) y colección de Postman
└── docs/
    ├── pdf/                  # Documentación general, manual de usuario, cambios en las apps, guía de xtool
    └── capturas/             # Imágenes de la documentación
```

## Puesta en marcha

### 1. Raspberry Pi

Probado con Raspberry Pi OS Buster/Bullseye (pila legacy de cámara, `raspistill`) y Python 3.7+.

```bash
sudo apt install python3-requests python3-gpiozero
cp -r raspberry-pi/scripts ~/Desktop/NDVIPhotos/

# La cuenta del dispositivo en PocketBase (no se escribe en el código)
export NDVICAM_SERVIDOR=http://127.0.0.1:8090
export NDVICAM_USUARIO=<correo de la cuenta del dispositivo>
export NDVICAM_CLAVE=<clave de la cuenta del dispositivo>

python3 ~/Desktop/NDVIPhotos/ndvicam_subir.py --probar                 # ¿alcanza el servidor?
python3 ~/Desktop/NDVIPhotos/ndvicam_subir.py --sesion prueba --pares 3 --cada 5
python3 ~/Desktop/NDVIPhotos/ndvicam_subir.py --pendientes             # reintenta lo que quedó sin red
```

### 2. PocketBase (en la Pi)

1. Descarguen [PocketBase](https://pocketbase.io/docs/) para ARM y pónganlo en `server/pocketbase/`.
2. Definan la clave de la cuenta del dispositivo, que crea la migración:
   ```bash
   export NDVICAM_CLAVE_DISPOSITIVO=<una clave larga>
   ```
3. `./pocketbase serve --http=0.0.0.0:8090` (o como servicio de systemd).
4. Creen su superusuario con `./pocketbase superuser upsert <correo> <clave>`.

Galería: `http://<ip-de-la-pi>:8090` · Panel: `http://<ip-de-la-pi>:8090/admin.html`

### 3. Apps

- **iPhone:** [`apps/ios`](apps/ios) — sin Mac, con WSL + Swift + [xtool](https://github.com/xtool-org/xtool) (guía en [`docs/pdf`](docs/pdf/Guia_iPhone_desde_Windows_xtool.pdf)).
- **Android:** abran `apps/android-delphi/NDVICamAdmin.dproj` en RAD Studio 12, elijan *Android 64-bit* y compilen. El APK listo está en [Releases](../../releases).

## API

Además de la API normal de PocketBase (`/api/collections/capturas/...`), los hooks agregan:

| Método | Ruta | Qué hace |
|---|---|---|
| `POST` | `/api/ndvicam/capturar` | Toma un par RGB/IR ahora |
| `POST` | `/api/ndvicam/comando` | Ejecuta un comando permitido en la Pi |
| `GET` | `/api/ndvicam/ayuda` | Lista de comandos |
| `GET` | `/api/ndvicam/log` | Últimas líneas del registro de capturas |
| `GET` / `DELETE` | `/api/ndvicam/almacen[/{carpeta}]` | Ver / borrar carpetas de fotos en la Pi |
| `GET` | `/api/ndvicam/ajustes` | Estado de la Pi (IP, Wi-Fi, temperatura, SD, memoria…) |
| `POST` | `/api/ndvicam/ajustes/camara` · `/nombre` · `/zona` | Ajustes de cámara, nombre y zona horaria |
| `GET` | `/api/ndvicam/wifi/escanear` | Redes Wi-Fi cercanas |
| `POST` / `DELETE` | `/api/ndvicam/wifi[/{id}]` | Agregar / borrar una red guardada |
| `POST` | `/api/ndvicam/sistema` | `accion`: `reiniciar`, `apagar` o `reiniciar_pocketbase` |

Todas piden sesión de superusuario. En [`tools/`](tools) hay una colección de Postman (la clave va en la variable `{{clave}}`).

## Documentación

| Documento | Contenido |
|---|---|
| [Documentación general](docs/pdf/Documentacion_general.pdf) | Diagnóstico de la Pi, red, PocketBase, galería, script de captura, pruebas y app de administración |
| [Manual de usuario](docs/pdf/Manual_de_usuario.pdf) | Uso de las apps y de la Pi |
| [Cambios en las apps](docs/pdf/Cambios_en_las_apps.pdf) | Pantallas, comandos, instalación, seguridad y pruebas |
| [Guía iPhone sin Mac](docs/pdf/Guia_iPhone_desde_Windows_xtool.pdf) | Compilar e instalar la app de iPhone desde Windows |
| [Guion de presentación](docs/pdf/Guion_presentacion.pdf) | Guion de la demostración |
| [Cambios](CHANGELOG.md) | Historial de versiones |

## Licencia

[MIT](LICENSE) © 2026 Equipo NDVICam
