// swift-tools-version: 5.10
import PackageDescription

// Only the two library targets used by Keywase are included. The upstream CLI
// and its unrelated remote dependencies are intentionally excluded so Xcode
// can build the editor without resolving a remote package graph.
let package = Package(
    name: "KeywaseWhisperKit",
    platforms: [.macOS(.v13)],
    products: [.library(name: "WhisperKit", targets: ["WhisperKit"])],
    targets: [
        .target(name: "ArgmaxCore", swiftSettings: [
            .enableExperimentalFeature("StrictConcurrency")
        ]),
        .target(name: "WhisperKit", dependencies: ["ArgmaxCore"], swiftSettings: [
            .enableExperimentalFeature("StrictConcurrency")
        ])
    ],
    swiftLanguageVersions: [.v5]
)
