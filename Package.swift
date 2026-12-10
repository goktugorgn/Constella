// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Constella",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Constella", targets: ["ConstellaApp"])],
    targets: [
        .target(name: "ConstellaSystem", linkerSettings: [.linkedFramework("NetFS")]),
        .target(name: "ConstellaCore", dependencies: ["ConstellaSystem"]),
        .executableTarget(name: "ConstellaApp", dependencies: ["ConstellaCore"], resources: [.copy("Resources")]),
        .testTarget(name: "ConstellaTests", dependencies: ["ConstellaCore", "ConstellaApp"])
    ]
)
