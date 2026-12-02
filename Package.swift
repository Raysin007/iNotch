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
        // Everything the app does, as a library so tests can import it.
        .target(
            name: "NotchCore",
            dependencies: ["NotchProtocol"],
            path: "Sources/NotchCore"
        ),
        // The thin executable: one file that starts NSApplication.
        .executableTarget(
            name: "NotchApp",
            dependencies: ["NotchCore"],
            path: "Sources/NotchApp"
        ),
        .executableTarget(
            name: "NotchCLI",
            dependencies: ["NotchProtocol"],
            path: "Sources/NotchCLI"
        ),
        .testTarget(
            name: "NotchAppTests",
            dependencies: ["NotchCore", "NotchProtocol"],
            path: "Tests/NotchAppTests"
        ),
        .testTarget(
            name: "NotchProtocolTests",
            dependencies: ["NotchProtocol"],
            path: "Tests/NotchProtocolTests"
        ),
    ]
)
