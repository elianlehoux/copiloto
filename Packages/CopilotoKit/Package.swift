// swift-tools-version:6.0
import PackageDescription

// El corazón de la app, sin interfaz. Compila en macOS y en Linux,
// así las pruebas corren en la integración continua sin una Mac.
let package = Package(
    name: "CopilotoKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "NavData", targets: ["NavData"]),
        .library(name: "XPlaneBridge", targets: ["XPlaneBridge"]),
        .executable(name: "xpcheck", targets: ["xpcheck"]),
    ],
    targets: [
        // Lee los datos de navegación de X-Plane: puntos, aerovías, procedimientos y ciclo AIRAC.
        .target(name: "NavData"),
        // Habla con X-Plane por su Web API local (puerto 8086).
        .target(name: "XPlaneBridge"),
        // Herramienta de línea de comandos para las pruebas de la fase 0.
        .executableTarget(name: "xpcheck", dependencies: ["NavData", "XPlaneBridge"]),
        .testTarget(
            name: "NavDataTests",
            dependencies: ["NavData"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "XPlaneBridgeTests", dependencies: ["XPlaneBridge"]),
    ]
)
