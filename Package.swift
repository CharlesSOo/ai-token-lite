// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ai-token-lite",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "TokenStatusBar",
            path: "Sources"
        )
    ]
)
