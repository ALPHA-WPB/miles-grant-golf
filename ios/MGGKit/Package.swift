// swift-tools-version: 6.0
// Code shared by the iPhone and Apple Watch apps: course data, GPS math, the Worker API client.
import PackageDescription

let package = Package(
    name: "MGGKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "MGGKit", targets: ["MGGKit"])],
    targets: [
        .target(name: "MGGKit", resources: [.process("Resources")]),
        .testTarget(name: "MGGKitTests", dependencies: ["MGGKit"], resources: [.copy("Traces")]),
    ]
)
