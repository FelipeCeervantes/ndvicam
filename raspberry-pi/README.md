# Raspberry Pi

| Archivo | Qué hace |
|---|---|
| `scripts/ndvicam_subir.py` | Captura el par RGB/IR (conmuta el filtro IR-Cut por GPIO17) y lo sube a PocketBase. Sin red, lo deja en `~/ndvicam_pendientes` y lo reintenta. |
| `scripts/rutina_camara.py` | El comando `camara -t now`: toma un par y responde en JSON. |
| `demo_ventanas/` | Al prender la Pi abre 3 ventanas acomodadas: comandos, almacenamiento y lo que llega a PocketBase. |
| `legacy/NDVIPhotos.py` | Primer prototipo: `picamera` + OpenCV, con PocketBase en la laptop. |

## Variables de entorno

| Variable | Para qué |
|---|---|
| `NDVICAM_SERVIDOR` | URL de PocketBase (por ejemplo `http://127.0.0.1:8090`) |
| `NDVICAM_USUARIO` | Correo de la cuenta del dispositivo |
| `NDVICAM_CLAVE` | Clave de la cuenta del dispositivo |

Las claves no van en el código. Pónganlas, por ejemplo, en el servicio de systemd (`Environment=`) o en `~/.profile`.

```bash
python3 scripts/ndvicam_subir.py --probar
python3 scripts/ndvicam_subir.py --sesion parcela-norte --parcela "Lote 3 Norte" --pares 5 --cada 10
python3 scripts/ndvicam_subir.py --pendientes
python3 scripts/ndvicam_subir.py --listar
python3 scripts/ndvicam_subir.py --sin-camara --pares 1     # probar sin cámara
```
