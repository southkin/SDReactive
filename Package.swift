// swift-tools-version: 6.1
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "SDReactive",
    platforms: [
      .iOS(.v18),
      .macOS(.v15),
      .tvOS(.v18),
      .watchOS(.v11)
    ],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "SDReactive",
            targets: ["SDReactive"]),
    ],
    dependencies: [
        .package(url: "https://github.com/southkin/CanSubscribe.git", from: "2.0.0")
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "SDReactive",
            dependencies: [
                .product(name: "CanSubscribe", package: "CanSubscribe"),
            ]
        ),
        .testTarget(
            name: "SDReactiveTests",
            dependencies: ["SDReactive"]
        ),
    ]
)
