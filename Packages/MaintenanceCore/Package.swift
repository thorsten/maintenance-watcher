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
        .library(name: "GitLabAdapter", targets: ["GitLabAdapter"]),
        .library(name: "AzureDevOpsAdapter", targets: ["AzureDevOpsAdapter"]),
    ],
    targets: [
        // Foundation only. Must build and pass its tests on Linux.
        .target(name: "MaintenanceCore"),
        // Helpers the adapters share. Foundation only, `package` access, sends no request.
        .target(name: "AdapterSupport", dependencies: ["MaintenanceCore"]),
        .target(name: "GitHubAdapter", dependencies: ["MaintenanceCore", "AdapterSupport"]),
        .target(name: "GitLabAdapter", dependencies: ["MaintenanceCore", "AdapterSupport"]),
        .target(name: "AzureDevOpsAdapter", dependencies: ["MaintenanceCore", "AdapterSupport"]),
        .testTarget(
            name: "MaintenanceCoreTests",
            dependencies: ["MaintenanceCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "AdapterSupportTests", dependencies: ["AdapterSupport"]),
        .testTarget(
            name: "GitHubAdapterTests",
            dependencies: ["GitHubAdapter"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "GitLabAdapterTests",
            dependencies: ["GitLabAdapter"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "AzureDevOpsAdapterTests",
            dependencies: ["AzureDevOpsAdapter"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
