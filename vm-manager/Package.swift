// swift-tools-version: 5.10
import PackageDescription

let package = Package(name: "Nautica VM Manager",
    dependencies: [.package(name: "PacificApp", path: "../sdk/PacificApp")],
    targets: [.executableTarget(name: "NauticaVMManager",
        dependencies: [.product(name: "PacificApp", package: "PacificApp")],
        path: ".", exclude: ["core", "build", "register", "Images", "Tests", "Credits", "Icon.svg", "README.md", "Info.plist"])])
