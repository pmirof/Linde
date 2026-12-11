// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Linde",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Linde", targets: ["Linde"])],
    targets: [.executableTarget(name: "Linde")]
)
