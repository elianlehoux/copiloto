// swift-tools-version:6.0
import PackageDescription

// El corazón de la app, sin interfaz. Compila en macOS y en Linux,
// así las pruebas corren en la integración continua sin una Mac.
let package = Package(
    name: "CopilotoKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "NavData", targets: ["NavData"]),
        .library(name: "NavIndex", targets: ["NavIndex"]),
        .library(name: "XPlaneBridge", targets: ["XPlaneBridge"]),
        .executable(name: "xpcheck", targets: ["xpcheck"]),
    ],
    targets: [
        // Lee los datos de X-Plane: puntos, aerovías, radioayudas, aeropuertos, procedimientos y ciclo AIRAC.
        .target(name: "NavData"),
        // SQLite del sistema para Linux (en macOS viene en el SDK).
        .systemLibrary(
            name: "CSQLite",
            path: "Sources/CSQLite",
            providers: [.apt(["libsqlite3-dev"])]
        ),
        // Índice en SQLite para buscar y dibujar el mapa rápido.
        .target(
            name: "NavIndex",
            dependencies: [
                "NavData",
                .target(name: "CSQLite", condition: .when(platforms: [.linux])),
            ]
        ),
        // Habla con X-Plane por su Web API local (puerto 8086).
        .target(name: "XPlaneBridge"),
        // Herramienta de línea de comandos para probar todo desde la Terminal.
        .executableTarget(name: "xpcheck", dependencies: ["NavData", "NavIndex", "XPlaneBridge"]),
        .testTarget(
            name: "NavDataTests",
            dependencies: ["NavData"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "NavIndexTests",
            dependencies: ["NavIndex", "NavData"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "XPlaneBridgeTests", dependencies: ["XPlaneBridge"]),
    ]
)
