// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ResolveTouch",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ResolveTouch", targets: ["ResolveTouchApp"])
    ],
    targets: [
        .target(
            name: "ResolveTouchCore",
            path: "Sources/ResolveTouchCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "ResolveTouchApp",
            dependencies: ["ResolveTouchCore"],
            path: "Sources/ResolveTouchApp",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "ResolveTouchCoreTests",
            dependencies: ["ResolveTouchCore"],
            path: "Tests/ResolveTouchCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
