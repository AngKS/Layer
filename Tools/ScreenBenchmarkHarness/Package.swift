// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "ScreenBenchmarkHarness",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(url: "https://github.com/a2ui-project/a2ui", revision: "07735d6a654ae3ba25951a8753ddd57b344b1169"),
        .package(url: "https://github.com/ajevans99/swift-json-schema", .upToNextMinor(from: "0.13.1")),
    ],
    targets: [
        .executableTarget(
            name: "ScreenBenchmarkHarness",
            dependencies: [
                .product(name: "A2UISwiftCore", package: "a2ui"),
                .product(name: "BasicCatalog", package: "a2ui"),
                .product(name: "JSONSchema", package: "swift-json-schema"),
                .product(name: "OrderedJSON", package: "swift-json-schema"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
