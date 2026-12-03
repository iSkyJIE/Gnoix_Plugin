// swift-tools-version: 5.9
//  YTDLPCore only.
//
//  This package covers ONLY the pure-Swift core (Sources/YTDLPCore) and its
//  tests, so it can be built and tested on Linux / macOS without Xcode and
//  without the Gnoix host.
//
//  The full plugin target (Sources/YTDLPPlugin) imports GnoixPluginKit and
//  SwiftUI and is built with the Xcode project (YTDLPPlugin.xcodeproj),
//  linking GnoixPluginKit from a checked-out Gnoix repo (see README:
//  "Build the full plugin"). It is deliberately NOT a SwiftPM target:
//  GnoixPluginKit is supplied by the host app, not by a package, and the
//  host loads the plugin as a dynamic framework, not as a package product.
//
//  本包只包含纯 Swift 核心（Sources/YTDLPCore）及其测试，可在 Linux / macOS
//  上用 swift build / swift test 验证，无需 Xcode 与 Gnoix 宿主。
//  完整插件目标（Sources/YTDLPPlugin）依赖 GnoixPluginKit 与 SwiftUI，
//  用 Xcode 工程编译，GnoixPluginKit 从本地 Gnoix 仓库链接（见 README）。
import PackageDescription

let package = Package(
    name: "YTDLPCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(name: "YTDLPCore", targets: ["YTDLPCore"]),
    ],
    targets: [
        .target(
            name: "YTDLPCore",
            path: "Sources/YTDLPCore"
        ),
        .testTarget(
            name: "YTDLPCoreTests",
            dependencies: ["YTDLPCore"],
            path: "Tests/YTDLPCoreTests",
            resources: [
                .copy("Fixtures"),
            ]
        ),
    ]
)
