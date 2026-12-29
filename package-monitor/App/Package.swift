// swift-tools-version: 5.10
import PackageDescription
let package = Package(name:"Package Monitor",
    dependencies:[.package(name:"PacificApp",path:"../../sdk/PacificApp")],
    targets:[.executableTarget(name:"PackageMonitor", dependencies:[.product(name:"PacificApp",package:"PacificApp")],path:".")])
