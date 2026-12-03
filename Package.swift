// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AVTester",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "AVTester", path: "Sources")]
)
