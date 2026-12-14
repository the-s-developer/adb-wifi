// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ADBWiFi",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "ADBWiFi", path: "Sources/ADBWiFi")
    ]
)
