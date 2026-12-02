// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NotchApp",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        // The menu bar app that draws over the notch.
        .executable(name: "NotchApp", targets: ["NotchApp"]),
        // The command line tool that posts live activities to the app.
        .executable(name: "notch", targets: ["NotchCLI"]),
    ],
    targets: [
        // Types shared by the app and the CLI: the activity model and the
        // wire protocol spoken over the local socket.
        .target(
            name: "NotchProtocol",
            path: "Sources/NotchProtocol"
        ),
        .executableTarget(
            name: "NotchApp",
            dependencies: ["NotchProtocol"],
            path: "Sources/NotchApp"
        ),
        .executableTarget(
            name: "NotchCLI",
            dependencies: ["NotchProtocol"],
            path: "Sources/NotchCLI"
        ),
        .testTarget(
            name: "NotchAppTests",
            dependencies: ["NotchApp", "NotchProtocol"],
            path: "Tests/NotchAppTests"
        ),
        .testTarget(
            name: "NotchProtocolTests",
            dependencies: ["NotchProtocol"],
            path: "Tests/NotchProtocolTests"
        ),
    ]
)
