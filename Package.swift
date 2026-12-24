// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Zaki",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "Zaki", path: "Sources/Zaki")]
)
