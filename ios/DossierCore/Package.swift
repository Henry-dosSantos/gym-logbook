// swift-tools-version:5.9
import PackageDescription

// DossierCore: the pure logic of Dossier, ported from the web app's src/core (parse, history, suggest, fix,
// settings, stats, onerm, chart, dossier-mark). No UIKit, no storage.
// DossierLink: what the iPhone app and the Apple Watch app say to each other, and the sets the watch keeps until the
// iPhone has them. The only part the watch app compiles.
// DossierStore: saving and loading the log text as a file, byte for byte. Foundation only.
let package = Package(
    name: "DossierCore",
    platforms: [.iOS(.v17), .macOS(.v14), .watchOS(.v10)],
    products: [
        .library(name: "DossierCore", targets: ["DossierCore"]),
        .library(name: "DossierLink", targets: ["DossierLink"]),
        .library(name: "DossierStore", targets: ["DossierStore"]),
    ],
    targets: [
        .target(name: "DossierCore"),
        .target(name: "DossierLink"),
        .target(name: "DossierStore"),
        .testTarget(name: "DossierCoreTests", dependencies: ["DossierCore"]),
        .testTarget(name: "DossierLinkTests", dependencies: ["DossierLink", "DossierCore"]),
        .testTarget(name: "DossierStoreTests", dependencies: ["DossierStore"]),
    ]
)
