// swift-tools-version: 5.9

import PackageDescription

// The SnagAds product of the native Snag iOS SDK, the same package snag_flutter uses. SNAG_IOS_PATH (an absolute
// path) builds against a local checkout instead.
let snagPath = Context.environment["SNAG_IOS_PATH"]
let snagDependency: Package.Dependency = snagPath.map { .package(name: "snag-ios", path: $0) }
    ?? .package(url: "https://github.com/snagcx/snag-ios", .upToNextMinor(from: "0.2.15"))

let package = Package(
    name: "snag_flutter_ads",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "snag-flutter-ads", targets: ["snag_flutter_ads"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        snagDependency,
    ],
    targets: [
        .target(
            name: "snag_flutter_ads",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "Snag", package: "snag-ios"),
                .product(name: "SnagAds", package: "snag-ios"),
            ]
        )
    ]
)
