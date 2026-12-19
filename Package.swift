// swift-tools-version: 5.9
import PackageDescription

let package = Package(name: "Wire", platforms: [.macOS(.v13), .iOS(.v16)], targets: [
    .target(name: "Wire"),
    .testTarget(name: "WireTests", dependencies: ["Wire"])
])
