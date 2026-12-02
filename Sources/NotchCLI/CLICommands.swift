import Foundation
import NotchProtocol

/// Prints to stderr with the `notch:` prefix every message from this tool carries.
func warn(_ message: String) {
    FileHandle.standardError.write("notch: \(message)\n".data(using: .utf8)!)
}

func print(line: String) {
    FileHandle.standardOutput.write("\(line)\n".data(using: .utf8)!)
}

/// The command line tool, as one function so main.swift stays tiny and tests
/// could call it with arguments of their own.
enum NotchCLI {
    static func run(arguments: [String]) -> Int32 {
        do {
            return try dispatch(arguments)
        } catch let error as UsageError {
            warn(error.message)
            warn("try 'notch --help'")
            return ExitCode.usage
        } catch let error as ClientError {
            warn(error.message)
            return ExitCode.cannotConnect
        } catch {
            warn(error.localizedDescription)
            return ExitCode.appError
        }
    }

    private static func dispatch(_ arguments: [String]) throws -> Int32 {
        guard let name = arguments.first else {
            print(line: Usage.text)
            return ExitCode.usage
        }

        // `run` owns everything after `--`, so parse it before anything else
        // can object to the command's own options.
        if name == "run" {
            return try RunCommand.execute(try ParsedArguments(Array(arguments.dropFirst())))
        }

        let parsed = try ParsedArguments(arguments)
        if parsed.has("help") || name == "help" || name == "--help" {
            print(line: Usage.text)
            return ExitCode.ok
        }
        if parsed.has("version") || name == "--version" {
            print(line: "notch \(Usage.version) (protocol \(Response.currentVersion))")
            return ExitCode.ok
        }
        if !parsed.rest.isEmpty {
            throw UsageError("'--' is only used with 'notch run'")
        }

        let words = Array(parsed.positionals.dropFirst())
        let client = NotchClient()

        switch name {
        case "push":
            guard let title = words.first else { throw UsageError("push needs a title") }
            try parsed.rejectExtraPositionals(allowed: 2, command: "push")
            let id = parsed.options["id"] ?? ActivityLimits.randomID()
            try checkID(id)
            let request = Request(
                command: .push,
                id: id,
                title: title,
                subtitle: parsed.options["subtitle"],
                progress: try parsed.number("progress"),
                icon: parsed.options["icon"],
                source: parsed.options["source"]
            )
            let response = try expectOK(client.send(request))
            print(line: response.id ?? id)
            return ExitCode.ok

        case "update":
            guard let id = words.first else { throw UsageError("update needs an id") }
            try parsed.rejectExtraPositionals(allowed: 2, command: "update")
            try checkID(id)
            let request = Request(
                command: .update,
                id: id,
                title: parsed.options["title"],
                subtitle: parsed.options["subtitle"],
                progress: try parsed.number("progress"),
                icon: parsed.options["icon"],
                source: parsed.options["source"]
            )
            if request.title == nil && request.subtitle == nil && request.progress == nil
                && request.icon == nil && request.source == nil {
                throw UsageError("update needs at least one of --title, --subtitle, --progress, --icon")
            }
            try expectOK(client.send(request))
            return ExitCode.ok

        case "done", "fail":
            try parsed.rejectExtraPositionals(allowed: 2, command: name)
            if let id = parsed.options["id"] { try checkID(id) }
            let request = Request(
                command: name == "done" ? .done : .fail,
                id: parsed.options["id"],
                // The title is positional, but --title is accepted too so the
                // flag works the same way it does for push and update.
                title: words.first ?? parsed.options["title"],
                subtitle: parsed.options["subtitle"],
                source: parsed.options["source"],
                sound: parsed.has("sound") ? true : nil,
                timeout: try parsed.number("timeout")
            )
            try expectOK(client.send(request))
            return ExitCode.ok

        case "remove":
            guard let id = words.first else { throw UsageError("remove needs an id") }
            try parsed.rejectExtraPositionals(allowed: 2, command: "remove")
            try checkID(id)
            try expectOK(client.send(Request(command: .remove, id: id)))
            return ExitCode.ok

        case "clear":
            try parsed.rejectExtraPositionals(allowed: 1, command: "clear")
            try expectOK(client.send(Request(command: .clear)))
            return ExitCode.ok

        case "list":
            try parsed.rejectExtraPositionals(allowed: 1, command: "list")
            let response = try client.send(Request(command: .list))
            if parsed.has("json") {
                let data = try WireCoding.encoder().encode(response)
                print(line: String(decoding: data, as: UTF8.self))
                return response.ok ? ExitCode.ok : ExitCode.appError
            }
            try expectOK(response)
            print(line: Table.render(response.activities ?? []))
            return ExitCode.ok

        case "ping":
            try parsed.rejectExtraPositionals(allowed: 1, command: "ping")
            let response = try expectOK(client.send(Request(command: .ping)))
            print(line: "ok (protocol \(response.version))")
            return ExitCode.ok

        default:
            throw UsageError("unknown command '\(name)'")
        }
    }

    private static func checkID(_ id: String) throws {
        if let problem = ActivityLimits.idProblem(id) { throw UsageError(problem) }
    }

    /// Turns an `ok: false` answer into an error with exit code 1.
    @discardableResult
    static func expectOK(_ response: Response) throws -> Response {
        guard response.ok else { throw AppError(response.error ?? "the app returned an error") }
        return response
    }
}

/// The app said no. Printed as "notch: <message>", exit code 1.
struct AppError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// The `notch list` table: id, state, progress, title in aligned columns.
enum Table {
    static func render(_ activities: [Activity]) -> String {
        if activities.isEmpty { return "no activities" }

        let rows = activities.map { activity -> [String] in
            [
                activity.id,
                stateWord(activity.state),
                activity.progress.map { "\(Int($0.rounded()))%" } ?? "-",
                activity.title,
            ]
        }
        let header = ["ID", "STATE", "PROGRESS", "TITLE"]
        let all = [header] + rows
        // The last column is not padded, so long titles do not leave trailing spaces.
        var widths = [Int](repeating: 0, count: header.count - 1)
        for row in all {
            for column in widths.indices {
                widths[column] = max(widths[column], row[column].count)
            }
        }
        return all.map { row in
            var cells: [String] = []
            for column in widths.indices {
                cells.append(row[column].padding(toLength: widths[column], withPad: " ", startingAt: 0))
            }
            cells.append(row[header.count - 1])
            return cells.joined(separator: "  ")
        }.joined(separator: "\n")
    }

    static func stateWord(_ state: ActivityState) -> String {
        switch state {
        case .running: return "running"
        case .waiting: return "waiting"
        case .succeeded: return "done"
        case .failed: return "failed"
        }
    }
}
