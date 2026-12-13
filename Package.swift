// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Notchy",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Notchy", targets: ["Notchy"]),
    ],
    targets: [
        // Pure, AppKit-free logic (geometry, hover rules) so it can be unit-tested.
        .target(name: "NotchyCore"),
        // The menu-bar-less app: notch panel, hover tracking, SwiftUI views.
        .executableTarget(name: "Notchy", dependencies: ["NotchyCore"]),
        .testTarget(name: "NotchyCoreTests", dependencies: ["NotchyCore"]),
    ]
)
