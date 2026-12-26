// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Edgewise",
    platforms: [.macOS(.v13)],
    targets: [
        // Pure gesture logic. No macOS APIs, so it is fully unit tested.
        .target(name: "EdgeCore"),
        // Thin C wrapper around Apple's private MultitouchSupport framework.
        .target(name: "CMultitouch"),
        .executableTarget(name: "Edgewise", dependencies: ["EdgeCore", "CMultitouch"]),
        .testTarget(name: "EdgeCoreTests", dependencies: ["EdgeCore"]),
    ]
)
