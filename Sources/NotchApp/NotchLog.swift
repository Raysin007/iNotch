import Foundation
import os

/// Logging for the app. Everything goes to the unified log under the
/// subsystem `com.notchapp`, and also to stderr when `NOTCH_DEBUG=1` is set,
/// which is the easy way to watch it during `swift run`:
///
///     NOTCH_DEBUG=1 swift run NotchApp
///
/// Or from another terminal, for the bundled app:
///
///     log stream --predicate 'subsystem == "com.notchapp"' --level debug
enum NotchLog {
    static let subsystem = "com.notchapp"

    nonisolated(unsafe) private static let debugToStderr =
        ProcessInfo.processInfo.environment["NOTCH_DEBUG"] == "1"

    static func logger(_ category: String) -> Logger {
        Logger(subsystem: subsystem, category: category)
    }

    static func debug(_ category: String, _ message: @autoclosure () -> String) {
        let text = message()
        logger(category).debug("\(text, privacy: .public)")
        if debugToStderr {
            FileHandle.standardError.write("[\(category)] \(text)\n".data(using: .utf8)!)
        }
    }

    static func error(_ category: String, _ message: @autoclosure () -> String) {
        let text = message()
        logger(category).error("\(text, privacy: .public)")
        if debugToStderr {
            FileHandle.standardError.write("[\(category)] ERROR \(text)\n".data(using: .utf8)!)
        }
    }
}
