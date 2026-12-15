// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "IndieFeedback",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "IndieFeedback",
            targets: ["IndieFeedback"]
        ),
    ],
    targets: [
        .target(
            name: "IndieFeedback",
            dependencies: [],
            path: "Sources/IndieFeedback"
        ),
        .testTarget(
            name: "IndieFeedbackTests",
            dependencies: ["IndieFeedback"],
            path: "Tests/IndieFeedbackTests"
        ),
    ]
)
