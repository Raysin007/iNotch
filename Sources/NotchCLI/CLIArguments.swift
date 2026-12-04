import Foundation

/// How the command exits. Scripts can test these numbers.
enum ExitCode {
    static let ok: Int32 = 0
    /// The app answered with an error.
    static let appError: Int32 = 1
    /// The arguments did not make sense.
    static let usage: Int32 = 2
    /// The app is not running or not reachable at the socket.
    static let cannotConnect: Int32 = 3
}

/// A bad command line. The message is printed to stderr and the tool exits 2.
///
/// Swift note: a type adopting `Error` can be thrown and caught. Here it is a
/// struct with one field, so `throw UsageError("...")` reads like a sentence.
struct UsageError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// Hand rolled argument parsing, no dependencies.
///
/// Splits `["push", "Deploying", "--progress", "40", "--sound"]` into the
/// positional words (`["push", "Deploying"]`), the options that take a value
/// (`progress: "40"`) and the flags that do not (`sound`). Everything after a
/// bare `--` is kept untouched in `rest`, which `run` uses for the command to
/// execute.
struct ParsedArguments {
    var positionals: [String] = []
    var options: [String: String] = [:]
    var flags: Set<String> = []
    var rest: [String] = []

    /// Options that expect a value after them.
    static let valueOptions: Set<String> = [
        "id", "title", "subtitle", "progress", "icon", "source", "timeout", "url",
        // notch hook git-*
        "git-pid", "remote",
    ]
    /// Options that stand alone.
    static let flagOptions: Set<String> = ["sound", "json", "help", "version", "force", "global", "ci"]

    init(_ arguments: [String]) throws {
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            index += 1

            if argument == "--" {
                rest = Array(arguments[index...])
                return
            }
            if argument == "-h" {
                flags.insert("help")
                continue
            }
            guard argument.hasPrefix("--"), argument.count > 2 else {
                positionals.append(argument)
                continue
            }

            // `--progress=40` and `--progress 40` both work.
            var name = String(argument.dropFirst(2))
            var inlineValue: String?
            if let equals = name.firstIndex(of: "=") {
                inlineValue = String(name[name.index(after: equals)...])
                name = String(name[..<equals])
            }

            if ParsedArguments.flagOptions.contains(name) {
                if inlineValue != nil { throw UsageError("--\(name) does not take a value") }
                flags.insert(name)
            } else if ParsedArguments.valueOptions.contains(name) {
                if let inlineValue {
                    options[name] = inlineValue
                } else if index < arguments.count {
                    options[name] = arguments[index]
                    index += 1
                } else {
                    throw UsageError("--\(name) needs a value")
                }
            } else {
                throw UsageError("unknown option --\(name)")
            }
        }
    }

    func has(_ flag: String) -> Bool { flags.contains(flag) }

    /// The option as a number, or a usage error naming it.
    func number(_ name: String) throws -> Double? {
        guard let text = options[name] else { return nil }
        guard let value = Double(text), value.isFinite else {
            throw UsageError("--\(name) must be a number, got '\(text)'")
        }
        return value
    }

    /// Complains when a positional word was given that the command does not take.
    func rejectExtraPositionals(allowed: Int, command: String) throws {
        if positionals.count > allowed {
            throw UsageError("too many arguments for \(command): \(positionals[allowed...].joined(separator: " "))")
        }
    }
}
