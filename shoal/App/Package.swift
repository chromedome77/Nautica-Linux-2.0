// swift-tools-version: 5.10
import PackageDescription
let package = Package(name:"Shoal",dependencies:[.package(name:"PacificApp",path:"../../sdk/PacificApp")],
    targets:[.executableTarget(name:"Shoal", dependencies:[.product(name:"PacificApp",package:"PacificApp")],path:".")])
