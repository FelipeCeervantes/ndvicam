# NDVICamMonitor (iPhone)

App en **SwiftUI** para administrar la cámara: fotos RGB/IR, comandos de la Pi, almacenamiento, colección de PocketBase,
ajustes (cámara, Wi-Fi, nombre, zona horaria), análisis del índice de vegetación y estadísticas.

Se compila **sin Mac**, desde Windows con WSL + Swift + [xtool](https://github.com/xtool-org/xtool):

```bash
xtool dev build
xtool dev run      # con el iPhone conectado
```

Guía paso a paso: [`docs/pdf/Guia_iPhone_desde_Windows_xtool.pdf`](../../docs/pdf/Guia_iPhone_desde_Windows_xtool.pdf).
`bundleID` está como `com.example.NDVICamMonitor` en `xtool.yml`: cámbienlo por uno propio.
