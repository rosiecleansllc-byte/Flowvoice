// swift-tools-version:5.9
import PackageDescription

// FlowVoiceCore is deliberately Foundation-only so it builds on Linux CI and
// both Apple platforms. Platform-specific app code (AppKit / AVFoundation /
// ApplicationServices / UIKit) lives under apps/ and is wired into Xcode
// targets that depend on this package — it is not part of the SwiftPM build.
let package = Package(
    name: "FlowVoice",
    platforms: [
        .macOS(.v13),
        .iOS(.v16)
    ],
    products: [
        .library(name: "FlowVoiceCore", targets: ["FlowVoiceCore"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "FlowVoiceCore",
            dependencies: [],
            path: "Sources/FlowVoiceCore"
        ),
        .testTarget(
            name: "FlowVoiceCoreTests",
            dependencies: ["FlowVoiceCore"],
            path: "Tests/FlowVoiceCoreTests"
        )
    ]
)
