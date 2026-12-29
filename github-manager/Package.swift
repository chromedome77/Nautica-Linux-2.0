// swift-tools-version: 5.10
import PackageDescription

let package = Package(name: "GitHub Manager",
    dependencies: [.package(name: "PacificApp", path: "../sdk/PacificApp")],
    targets: [.executableTarget(name: "GitHubManager",
        dependencies: [.product(name: "PacificApp", package: "PacificApp")],
        path: ".", exclude: ["Tests", "README.md", "Info.plist"])])
