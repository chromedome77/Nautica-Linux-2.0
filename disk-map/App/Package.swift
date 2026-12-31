// swift-tools-version: 5.10
import PackageDescription
let package = Package(name:"Disk Map",
    dependencies:[.package(name:"PacificApp",path:"../../sdk/PacificApp")],
    targets:[.executableTarget(name:"DiskMap", dependencies:[.product(name:"PacificApp",package:"PacificApp")],path:".")])
