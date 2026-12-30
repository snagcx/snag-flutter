// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

// The native Snag iOS SDK. SNAG_IOS_PATH (an absolute path) builds against a local checkout instead.
let snagPath = Context.environment["SNAG_IOS_PATH"]
let snagDependency: Package.Dependency = snagPath.map { .package(name: "snag-ios", path: $0) }
    ?? .package(url: "https://github.com/snagcx/snag-ios", from: "0.2.5") // 0.2.5 adds the level calls

let package = Package(
    name: "snag_flutter",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "snag-flutter", targets: ["snag_flutter"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        snagDependency,
    ],
    targets: [
        .target(
            name: "snag_flutter",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "Snag", package: "snag-ios"),
            ],
            resources: [
                // If your plugin requires a privacy manifest, for example if it uses any required
                // reason APIs, update the PrivacyInfo.xcprivacy file to describe your plugin's
                // privacy impact, and then uncomment these lines. For more information, see
                // https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
                // .process("PrivacyInfo.xcprivacy"),

                // If you have other resources that need to be bundled with your plugin, refer to
                // the following instructions to add them:
                // https://developer.apple.com/documentation/xcode/bundling-resources-with-a-swift-package
            ]
        )
    ]
)
