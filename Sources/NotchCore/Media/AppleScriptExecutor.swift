import AppKit
import Foundation

/// Runs AppleScript source and hands back plain values. The provider talks to
/// this protocol so tests can swap in a fake that never sends Apple events.
@MainActor
protocol AppleEventExecutor: AnyObject {
    /// Runs a script that returns a list (or one value) and flattens it.
    func run(_ source: String) throws -> [ScriptValue]
    /// Runs a script that returns raw bytes, for artwork. Nil when there are none.
    func runForData(_ source: String) throws -> Data?
}

/// The real executor: compiles each script once with NSAppleScript and reuses it.
///
/// NSAppleScript is not thread safe, so this class is `@MainActor` and every
/// call blocks the main thread for the round trip to the other app. That is
/// normally a few milliseconds.
///
/// The first event sent to an app triggers the Automation permission prompt.
/// During `swift run` it is attributed to the terminal (research note 4); for
/// the bundled app it names Notch and needs NSAppleEventsUsageDescription.
@MainActor
final class NSAppleScriptExecutor: AppleEventExecutor {
    private var compiled: [String: NSAppleScript] = [:]

    func run(_ source: String) throws -> [ScriptValue] {
        try execute(source).scriptValues
    }

    func runForData(_ source: String) throws -> Data? {
        let descriptor = try execute(source)
        if descriptor.isMissingValue { return nil }
        let data = descriptor.data
        return data.isEmpty ? nil : data
    }

    private func execute(_ source: String) throws -> NSAppleEventDescriptor {
        let script = try compiledScript(for: source)
        // Swift note: `var error: NSDictionary?` plus `&error` is how Objective-C
        // style "out parameters" look in Swift. The call fills the variable.
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            throw Self.error(from: error)
        }
        return result
    }

    private func compiledScript(for source: String) throws -> NSAppleScript {
        if let script = compiled[source] { return script }
        guard let script = NSAppleScript(source: source) else {
            throw NowPlayingError.script(code: 0, message: "Could not create the script")
        }
        var error: NSDictionary?
        guard script.compileAndReturnError(&error) else {
            throw Self.error(from: error ?? [:])
        }
        compiled[source] = script
        return script
    }

    private static func error(from info: NSDictionary) -> NowPlayingError {
        let code = (info[NSAppleScript.errorNumber] as? Int) ?? 0
        let message = (info[NSAppleScript.errorMessage] as? String) ?? "Unknown AppleScript error"
        return NowPlayingError(appleScriptErrorNumber: code, message: message)
    }
}

extension NSAppleEventDescriptor {
    /// Four character codes the way Apple events spell their types.
    private static func code(_ text: String) -> DescType {
        text.utf8.reduce(0) { ($0 << 8) | DescType($1) }
    }

    private static let listType = code("list")
    private static let typeType = code("type")
    private static let nullType = code("null")
    private static let missingValueCode = code("msng")
    private static let numberTypes: Set<DescType> = [
        code("doub"), code("sing"), code("shor"), code("long"), code("comp"), code("magn"), code("ushr"),
    ]

    /// AppleScript's `missing value`, which arrives as a type code descriptor.
    var isMissingValue: Bool {
        if descriptorType == Self.nullType { return true }
        return descriptorType == Self.typeType && typeCodeValue == Self.missingValueCode
    }

    /// The items of a list descriptor, or this descriptor alone as one item.
    var scriptValues: [ScriptValue] {
        guard descriptorType == Self.listType else { return [scriptValue] }
        // Apple event lists count from 1, not 0.
        return (0..<numberOfItems).compactMap { atIndex($0 + 1) }.map(\.scriptValue)
    }

    var scriptValue: ScriptValue {
        if isMissingValue { return .missing }
        if Self.numberTypes.contains(descriptorType) { return .number(doubleValue) }
        if let text = stringValue { return .string(text) }
        return .missing
    }
}
