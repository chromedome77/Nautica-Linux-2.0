// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "PacificBench",
    dependencies: [.package(name: "PacificApp", path: "../../sdk/PacificApp")],
    targets: [.executableTarget(name: "PacificBench",
        dependencies: [.product(name: "PacificApp", package: "PacificApp")],
        path: ".", exclude: ["AppIcon.appiconset", "Info.plist"])])
