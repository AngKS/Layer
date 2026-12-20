// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "LayerMCP",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "LayerMCPCore", targets: ["LayerMCPCore"]),
        .executable(name: "LayerMCP", targets: ["LayerMCP"]),
    ],
    targets: [
        .target(name: "LayerMCPCore"),
        .executableTarget(name: "LayerMCP", dependencies: ["LayerMCPCore"]),
        .testTarget(name: "LayerMCPTests", dependencies: ["LayerMCPCore"]),
    ],
    swiftLanguageModes: [.v6]
)
