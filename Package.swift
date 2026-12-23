// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Sadhane",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "Sadhane", targets: ["Sadhane"])],
    targets: [
        .executableTarget(name: "Sadhane", exclude: ["App.png", "Design planner.png"])
    ]
)
