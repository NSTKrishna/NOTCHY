// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Notchy",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Notchy", targets: ["Notchy"]),
    ],
    dependencies: [
        // The neural voice for calls (Kokoro, through Core ML, on this Mac). Only its
        // text-to-speech part, and pinned: it is the one thing in Perch that isn't Perch's own.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: ["TTS"]),
    ],
    targets: [
        // Pure, AppKit-free logic (geometry, hover rules) so it can be unit-tested.
        .target(name: "NotchyCore"),
        // The menu-bar-less app: notch panel, hover tracking, SwiftUI views.
        .executableTarget(name: "Notchy", dependencies: ["NotchyCore", .product(name: "FluidAudio", package: "FluidAudio")]),
        .testTarget(name: "NotchyCoreTests", dependencies: ["NotchyCore"]),
    ]
)
