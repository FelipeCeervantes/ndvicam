// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NDVICamMonitor",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // Un proyecto xtool tiene exactamente un producto library: la app.
        .library(name: "NDVICamMonitor", targets: ["NDVICamMonitor"]),
    ],
    targets: [
        // Referencias: fotos de un cultivo sano y uno con estrés para comparar en Estadísticas.
        .target(name: "NDVICamMonitor", resources: [.copy("Referencias")]),
    ],
    swiftLanguageModes: [.v5]
)
