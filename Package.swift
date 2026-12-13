// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Headroom",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Usage"),
        .executableTarget(name: "Headroom", dependencies: ["Usage"]),
        .executableTarget(name: "Capture", dependencies: ["Usage"])
    ]
)
