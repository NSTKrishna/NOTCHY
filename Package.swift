// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NotchyProbe",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "NotchyProbe", targets: ["NotchyProbe"]),
        .executable(name: "notchy-probe", targets: ["notchy-probe"]),
    ],
    targets: [
        .target(name: "NotchyProbe"),
        .executableTarget(name: "notchy-probe", dependencies: ["NotchyProbe"]),
        .testTarget(name: "NotchyProbeTests", dependencies: ["NotchyProbe"]),
    ]
)
