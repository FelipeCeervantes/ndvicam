# PocketBase

Corre en la Raspberry Pi (`./pocketbase serve --http=0.0.0.0:8090`).

- `pb_migrations/`: colecciones `capturas` y `programas`, y la cuenta del dispositivo. Su clave se toma de la
  variable de entorno `NDVICAM_CLAVE_DISPOSITIVO` al aplicar la migración.
- `pb_hooks/`: rutas `/api/ndvicam/*`. Todas piden sesión de superusuario. Los comandos que se pueden ejecutar
  están en una lista cerrada (`ndvicam_comandos.js`); `sudo`, `cloudflared` y la creación de superusuarios quedan fuera a propósito.
- `pb_public/`: galería pública (`index.html`) y panel de administración (`admin.html`).

El ejecutable y `pb_data/` (base de datos y fotos) no se suben al repositorio.
