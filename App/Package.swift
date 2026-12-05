// swift-tools-version:6.0
import PackageDescription

// La app de Mac. Se compila con `swift build` (alcanza con las Command Line Tools,
// no hace falta Xcode) y `scripts/armar-app.sh` la empaqueta como Copiloto.app.
let package = Package(
    name: "Copiloto",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Copiloto", targets: ["Copiloto"]),
    ],
    dependencies: [
        .package(path: "../Packages/CopilotoKit"),
    ],
    targets: [
        .executableTarget(
            name: "Copiloto",
            dependencies: [
                .product(name: "NavData", package: "CopilotoKit"),
                .product(name: "NavIndex", package: "CopilotoKit"),
                .product(name: "RouteEngine", package: "CopilotoKit"),
                .product(name: "PlanEngine", package: "CopilotoKit"),
                .product(name: "Weather", package: "CopilotoKit"),
                .product(name: "XPlaneBridge", package: "CopilotoKit"),
            ]
        ),
    ]
)
