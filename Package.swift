// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "EdgeTouch",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "EdgeTouch", targets: ["EdgeTouch"])
    ],
    targets: [
        .target(
            name: "CPrivateFrameworks",
            path: "Sources/CPrivateFrameworks",
            publicHeadersPath: "include",
            cSettings: [
                .define("NS_BLOCK_ASSERTIONS", .when(configuration: .release))
            ],
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedFramework("CoreGraphics")
            ]
        ),
        .executableTarget(
            name: "EdgeTouch",
            dependencies: ["CPrivateFrameworks"],
            path: "Sources/EdgeTouch",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("ApplicationServices")
            ]
        ),
        .testTarget(
            name: "EdgeTouchTests",
            dependencies: ["EdgeTouch"],
            path: "Tests/EdgeTouchTests"
        )
    ]
)
