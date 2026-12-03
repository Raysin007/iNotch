// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NotchApp",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        // The menu bar apps that draws over the notch.
        .executable(name: "NotchApp", targets: ["NotchApp"]),
        // The command line tool that posts live activities to the app.
        .executable(name: "notch", targets: ["NotchCLI"]),
    ],
    dependencies: [
        // Terminal emulator for the notch terminal. MIT licence:
        // https://github.com/migueldeicaza/SwiftTerm/blob/main/LICENSE
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.99.5"),
    ],
    targets: [
        // Types shared by the app and the CLI: the activity model and the
        // wire protocol spoken over the local socket.
        .target(
            name: "NotchProtocol",
            path: "Sources/NotchProtocol"
        ),
        // The hook installers (shell, Claude Code, git), shared by the app's
        // settings window and the CLI so both write the same files.
        .target(
            name: "NotchInstall",
            path: "Sources/NotchInstall"
        ),
        // Everything the app does, as a library so tests can import it.
        .target(
            name: "NotchCore",
            dependencies: [
                "NotchProtocol",
                "NotchInstall",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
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
            dependencies: ["NotchProtocol", "NotchInstall"],
            path: "Sources/NotchCLI"
        ),
        .testTarget(
            name: "NotchAppTests",
            dependencies: ["NotchCore", "NotchProtocol", "NotchInstall"],
            path: "Tests/NotchAppTests"
        ),
        .testTarget(
            name: "NotchProtocolTests",
            dependencies: ["NotchProtocol"],
            path: "Tests/NotchProtocolTests"
        ),
    ]
)
