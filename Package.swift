// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "iOSCleanNetwork",
    platforms: [
        .iOS(.v15),
        .macOS(.v12)
    ],
    products: [
        .library(
            name: "iOSCleanNetwork",
            targets: ["iOSCleanNetwork"]
        ),
        .library(
            name: "iOSCleanNetworkTesting",
            targets: ["iOSCleanNetworkTesting"]
        )
    ],
    targets: [
        .target(
            name: "iOSCleanNetwork"
        ),
        .target(
            name: "iOSCleanNetworkTesting",
            dependencies: ["iOSCleanNetwork"],
            linkerSettings: [
                .linkedFramework("Testing", .when(platforms: [.iOS]))
            ]
        ),
        .testTarget(
            name: "iOSCleanNetworkTests",
            dependencies: ["iOSCleanNetwork", "iOSCleanNetworkTesting"],
            resources: [.process("Fixtures")]
        )
    ]
)
