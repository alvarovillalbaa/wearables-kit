// swift-tools-version: 6.0
import PackageDescription

// Expose the original modules at a single remote SwiftPM URL. Nested manifests
// remain usable for existing local consumers and keep their deployment targets.
let package = Package(
    name: "WearablesKit",
    platforms: [.macOS(.v14), .iOS(.v17), .watchOS(.v10), .visionOS("2.0")],
    products: [
        .library(name: "AgentHubCore", targets: ["AgentHubCore"]),
        .library(name: "AgentHubWidgetModel", targets: ["AgentHubWidgetModel"]),
        .library(name: "AgentHubUI", targets: ["AgentHubUI"]),
        .library(name: "BoardCore", targets: ["BoardCore"]),
    ],
    targets: [
        .target(name: "AgentHubCore", path: "packages/apple-core/Sources/AgentHubCore"),
        .target(name: "AgentHubWidgetModel", path: "packages/apple-core/Sources/AgentHubWidgetModel"),
        .target(name: "AgentHubUI", dependencies: ["AgentHubCore"], path: "packages/apple-core/Sources/AgentHubUI"),
        // The extracted visionOS module was written in Swift 5 mode.
        .target(name: "BoardCore", path: "packages/board-core/Sources/BoardCore",
                swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "AgentHubCoreTests", dependencies: ["AgentHubCore"],
                    path: "packages/apple-core/Tests/AgentHubCoreTests"),
        .testTarget(name: "AgentHubWidgetModelTests", dependencies: ["AgentHubWidgetModel"],
                    path: "packages/apple-core/Tests/AgentHubWidgetModelTests"),
        .testTarget(name: "BoardCoreTests", dependencies: ["BoardCore"],
                    path: "packages/board-core/Tests/BoardCoreTests",
                    swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
