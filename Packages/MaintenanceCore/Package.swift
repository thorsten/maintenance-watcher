// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MaintenanceCore",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .library(name: "MaintenanceCore", targets: ["MaintenanceCore"]),
        .library(name: "GitHubAdapter", targets: ["GitHubAdapter"]),
    ],
    targets: [
        // Foundation only. Must build and pass its tests on Linux.
        .target(name: "MaintenanceCore"),
        .target(name: "GitHubAdapter", dependencies: ["MaintenanceCore"]),
        .testTarget(
            name: "MaintenanceCoreTests",
            dependencies: ["MaintenanceCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "GitHubAdapterTests",
            dependencies: ["GitHubAdapter"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
