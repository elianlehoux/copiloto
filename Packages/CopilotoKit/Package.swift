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
        .library(name: "RouteEngine", targets: ["RouteEngine"]),
        .library(name: "PlanEngine", targets: ["PlanEngine"]),
        .library(name: "Weather", targets: ["Weather"]),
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
        // Arma rutas por aerovías entre dos aeropuertos, con salidas y llegadas publicadas.
        .target(name: "RouteEngine", dependencies: ["NavData", "NavIndex"]),
        // El plan completo: aviones, nivel de crucero, perfil vertical, combustible, pesos y alternativo.
        .target(name: "PlanEngine", dependencies: ["NavData", "NavIndex", "RouteEngine"]),
        // Clima: METAR de aviationweather.gov (gratis), con caché.
        .target(name: "Weather"),
        // Habla con X-Plane por su Web API local (puerto 8086).
        .target(name: "XPlaneBridge"),
        // Herramienta de línea de comandos para probar todo desde la Terminal.
        .executableTarget(name: "xpcheck", dependencies: ["NavData", "NavIndex", "RouteEngine", "PlanEngine", "Weather", "XPlaneBridge"]),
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
        .testTarget(
            name: "RouteEngineTests",
            dependencies: ["RouteEngine", "NavIndex", "NavData"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "PlanEngineTests", dependencies: ["PlanEngine", "RouteEngine", "NavData"]),
        .testTarget(name: "WeatherTests", dependencies: ["Weather"]),
        .testTarget(name: "XPlaneBridgeTests", dependencies: ["XPlaneBridge"]),
    ]
)
