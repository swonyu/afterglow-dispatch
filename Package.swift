// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "EchoCourierCore", products: [.library(name: "EchoCore", targets: ["EchoCore"])], targets: [.target(name: "EchoCore"), .testTarget(name: "EchoCoreTests", dependencies: ["EchoCore"])])
