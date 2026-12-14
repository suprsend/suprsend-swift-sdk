// swift-tools-version: 5.6

import PackageDescription

let package = Package(
    name: "SuprSend",
    platforms: [
        .iOS(.v15),
        .macOS(.v12)
    ],
    products: [
        .library(
            name: "SuprSend",
            targets: ["SuprSend"]
        ),
        // Same SDK under the module name CocoaPods uses (`import SuprSendSwift`).
        .library(
            name: "SuprSendSwift",
            targets: ["SuprSendSwift"]
        )
    ],
    targets: [
        .target(
            name: "SuprSend"
        ),
        .target(
            name: "SuprSendSwift",
            dependencies: ["SuprSend"]
        ),
        .testTarget(
            name: "SuprSendTests",
            dependencies: ["SuprSend"]
        ),
    ]
)
