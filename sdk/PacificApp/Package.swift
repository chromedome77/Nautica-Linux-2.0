// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PacificApp",
    products: [
        .library(name: "PacificApp", targets: ["PacificApp"]),
        .library(name: "PacificAppCore", targets: ["PacificAppCore"])
    ],
    targets: [
        .target(name: "PacificAppCore"),
        .target(name: "PacificApp", dependencies: ["PacificAppCore"]),
        .testTarget(name: "PacificAppTests", dependencies: ["PacificAppCore"])
    ]
)
