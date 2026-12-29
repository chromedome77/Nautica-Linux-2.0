// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Counter",
    dependencies: [.package(name: "PacificApp", path: "../..")],
    targets: [.executableTarget(name: "Counter", dependencies: [.product(name: "PacificApp", package: "PacificApp")])]
)
