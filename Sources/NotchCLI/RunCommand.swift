import Darwin
import Foundation
import NotchProtocol

/// `notch run [--title TEXT] [--id ID] [--sound] [--source NAME] -- <command> [args...]`
///
/// Posts a running activity, runs the command with the terminal passed
/// straight through, then posts done or fail from the exit status and exits
/// with the command's own code. If the app is not running, the command still
/// runs: a wrapper that refuses to run your build because a menu bar app is
/// closed would be worse than useless.
enum RunCommand {
    static func execute(_ parsed: ParsedArguments) throws -> Int32 {
        if parsed.has("help") {
            print(line: Usage.text)
            return ExitCode.ok
        }
        guard !parsed.rest.isEmpty else {
            throw UsageError("run needs a command after '--', for example: notch run -- make test")
        }
        try parsed.rejectExtraPositionals(allowed: 0, command: "run")
        if parsed.has("json") { throw UsageError("--json is only for 'notch list'") }

        let commandLine = parsed.rest.joined(separator: " ")
        let title = String((parsed.options["title"] ?? commandLine).prefix(ActivityLimits.maxTitleLength))
        let id = parsed.options["id"] ?? ActivityLimits.randomID()
        if let problem = ActivityLimits.idProblem(id) { throw UsageError(problem) }
        let source = parsed.options["source"] ?? "cli"
        let sound = parsed.has("sound") ? true : nil
        let url = parsed.options["url"]
        if let url, let problem = ActivityLimits.urlProblem(url) { throw UsageError(problem) }

        let client = NotchClient()
        var appReachable = true
        do {
            try NotchCLI.expectOK(client.send(Request(
                command: .push,
                id: id,
                title: title,
                icon: parsed.options["icon"],
                source: source,
                url: url
            )))
        } catch is ClientError {
            appReachable = false
            warn("cannot reach the Notch app, running the command anyway")
        }

        let started = Date()
        let status = runChild(parsed.rest)
        let elapsed = DurationText.short(Date().timeIntervalSince(started))

        let request: Request
        switch status {
        case .exited(let code):
            request = Request(
                command: code == 0 ? .done : .fail,
                id: id,
                subtitle: "exit \(code) in \(elapsed)",
                sound: sound
            )
        case .signalled(let signal):
            request = Request(
                command: .fail,
                id: id,
                subtitle: "\(signalName(signal)) after \(elapsed)",
                sound: sound
            )
        case .couldNotStart(let reason):
            warn("could not start \(parsed.rest[0]): \(reason)")
            request = Request(command: .fail, id: id, subtitle: "could not start", sound: sound)
        }

        if appReachable {
            do {
                try NotchCLI.expectOK(client.send(request))
            } catch let error as ClientError {
                warn(error.message)
            } catch let error as AppError {
                warn(error.message)
            }
        }
        return status.exitCode
    }

    enum Status {
        case exited(Int32)
        case signalled(Int32)
        case couldNotStart(String)

        /// What this tool exits with: the child's code, or the shell
        /// convention of 128 plus the signal number.
        var exitCode: Int32 {
            switch self {
            case .exited(let code): return code
            case .signalled(let signal): return 128 + signal
            case .couldNotStart: return 127
            }
        }
    }

    /// Runs the command with stdin, stdout and stderr inherited, forwards
    /// Ctrl-C and SIGTERM to it, and waits for it to finish.
    static func runChild(_ words: [String]) -> Status {
        let process = Process()
        // `env` looks the command up in PATH, the same way a shell would.
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = words
        process.standardInput = FileHandle.standardInput
        process.standardOutput = FileHandle.standardOutput
        process.standardError = FileHandle.standardError

        // Swift note: a DispatchSource for a signal runs a closure on a queue
        // whenever that signal arrives. The default handler must be turned
        // off first with `signal(_, SIG_IGN)` or it would end this process
        // before the closure could forward the signal to the child.
        let forwarded = [SIGINT, SIGTERM]
        let sources = forwarded.map { number -> DispatchSourceSignal in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler {
                if process.isRunning {
                    kill(process.processIdentifier, number)
                }
            }
            source.resume()
            return source
        }
        defer {
            for source in sources { source.cancel() }
            for number in forwarded { signal(number, SIG_DFL) }
        }

        do {
            try process.run()
        } catch {
            return .couldNotStart(error.localizedDescription)
        }
        process.waitUntilExit()

        if process.terminationReason == .uncaughtSignal {
            return .signalled(process.terminationStatus)
        }
        return .exited(process.terminationStatus)
    }

    static func signalName(_ signal: Int32) -> String {
        switch signal {
        case SIGINT: return "interrupted"
        case SIGTERM: return "terminated"
        case SIGKILL: return "killed"
        default: return "signal \(signal)"
        }
    }
}
