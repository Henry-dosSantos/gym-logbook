// swift-tools-version:5.9
import PackageDescription

// The app's model (AppModel and what it needs, no views) built on Linux, where the app itself can't be compiled. See
// README.md. `Combine` and `SwiftUI` here are small stand-ins for the little the model uses of them.
let package = Package(
    name: "ModelCheck",
    dependencies: [.package(path: "../../ios/DossierCore")],
    targets: [
        .target(name: "Combine"),
        .target(name: "ActivityKit"),
        .target(name: "SwiftUI", dependencies: ["Combine"]),
        .target(name: "Model", dependencies: [
            "ActivityKit", "Combine", "SwiftUI",
            .product(name: "DossierCore", package: "DossierCore"),
            .product(name: "DossierLink", package: "DossierCore"),
            .product(name: "DossierStore", package: "DossierCore"),
        ]),
        .executableTarget(name: "Check", dependencies: [
            "Model",
            .product(name: "DossierCore", package: "DossierCore"),
            .product(name: "DossierLink", package: "DossierCore"),
            .product(name: "DossierStore", package: "DossierCore"),
        ]),
        .executableTarget(name: "Bench", dependencies: ["Model", .product(name: "DossierCore", package: "DossierCore")]),
    ]
)
