// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Checklist",
    dependencies: [.package(name: "PacificApp", path: "../..")],
    targets: [.executableTarget(name: "Checklist", dependencies: [.product(name: "PacificApp", package: "PacificApp")])]
)
