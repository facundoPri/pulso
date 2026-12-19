// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "Pulso",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "Pulso", targets: ["Bar"]), .executable(name: "pulso-cli", targets: ["CLI"])],
    targets: [
        .target(name: "Panel", linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation"), .linkedFramework("CoreGraphics")]),
        .target(name: "Perfil"),
        .executableTarget(name: "Bar", dependencies: ["Panel", "Perfil"]),
        .executableTarget(name: "CLI", dependencies: ["Panel", "Perfil"]),
        .testTarget(name: "PerfilTests", dependencies: ["Perfil"])
    ]
)
