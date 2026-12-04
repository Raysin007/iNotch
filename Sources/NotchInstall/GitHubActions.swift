import Foundation

/// Follows the GitHub Actions runs a push started, using the user's own `gh`
/// command (https://cli.github.com) and its sign in. Nothing goes through
/// iNotch's servers; there are none.
///
/// Used by the git push waiter (`notch hook git-wait --ci`). It lives in
/// this library rather than the CLI so tests can drive it with a fake `gh`.
///
/// The JSON fields are the ones `gh run list --json` and `gh run view --json`
/// document: https://cli.github.com/manual/gh_run_list and
/// https://cli.github.com/manual/gh_run_view
public enum GitHubActions {
    // MARK: - Data from gh

    public struct Run: Decodable, Equatable {
        public var databaseId: Int
        public var workflowName: String
        public var status: String
        public var conclusion: String?
        public var url: String
        public var jobs: [Job]?

        public init(databaseId: Int, workflowName: String, status: String, conclusion: String? = nil, url: String, jobs: [Job]? = nil) {
            self.databaseId = databaseId
            self.workflowName = workflowName
            self.status = status
            self.conclusion = conclusion
            self.url = url
            self.jobs = jobs
        }

        var isComplete: Bool { status == "completed" }
        var failed: Bool { isComplete && GitHubActions.failingConclusions.contains(conclusion ?? "") }
    }

    public struct Job: Decodable, Equatable {
        public var name: String
        public var status: String
        public var conclusion: String?

        public init(name: String, status: String, conclusion: String? = nil) {
            self.name = name
            self.status = status
            self.conclusion = conclusion
        }
    }

    /// Conclusions that count as a failed check. success, skipped and
    /// neutral count as passed.
    static let failingConclusions: Set<String> = ["failure", "timed_out", "cancelled", "startup_failure", "action_required"]

    // MARK: - What the notch shows

    public enum Outcome: Equatable {
        case running
        case passed
        case failed
    }

    public struct Update: Equatable {
        public var outcome: Outcome
        public var title: String
        public var subtitle: String?
        public var progress: Double?
        public var url: String?

        public init(outcome: Outcome, title: String, subtitle: String? = nil, progress: Double? = nil, url: String? = nil) {
            self.outcome = outcome
            self.title = title
            self.subtitle = subtitle
            self.progress = progress
            self.url = url
        }
    }

    /// Turns the runs of one push into one line for the notch.
    public static func summarize(_ runs: [Run], branch: String) -> Update {
        let jobs = runs.flatMap { $0.jobs ?? [] }
        let doneJobs = jobs.filter { $0.status == "completed" }.count
        let progress = jobs.isEmpty ? nil : Double(doneJobs) / Double(jobs.count) * 100
        let name = runs.count == 1 ? runs[0].workflowName : "\(runs.count) workflows"

        if let failing = runs.first(where: \.failed) {
            let job = (failing.jobs ?? []).first { failingConclusions.contains($0.conclusion ?? "") }
            return Update(
                outcome: .failed,
                title: "\(failing.workflowName) failed",
                subtitle: [branch, job?.name].compactMap { $0 }.joined(separator: ", "),
                progress: nil,
                url: failing.url
            )
        }
        if runs.allSatisfy(\.isComplete) {
            return Update(
                outcome: .passed,
                title: runs.count == 1 ? "\(name) passed" : "All \(name) passed",
                subtitle: branch,
                progress: nil,
                url: runs.count == 1 ? runs[0].url : nil
            )
        }
        let running = runs.first { !$0.isComplete }
        let detail = jobs.isEmpty ? branch : "\(branch), \(doneJobs) of \(jobs.count) jobs"
        return Update(outcome: .running, title: "\(name) running", subtitle: detail, progress: progress, url: running?.url)
    }

    // MARK: - Repository

    /// "owner/name" for a GitHub remote URL, nil for anything else.
    /// Handles https://github.com/o/n(.git), git@github.com:o/n(.git) and
    /// ssh://git@github.com/o/n(.git).
    public static func repository(fromRemoteURL remote: String) -> String? {
        var text = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://", "ssh://", "git://"] where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
        }
        if let at = text.firstIndex(of: "@"), text[..<at].allSatisfy({ $0 != "/" }) {
            text = String(text[text.index(after: at)...])
        }
        let separators = CharacterSet(charactersIn: ":/")
        guard let hostEnd = text.rangeOfCharacter(from: separators) else { return nil }
        let host = text[..<hostEnd.lowerBound].lowercased()
        guard host == "github.com" || host == "www.github.com" else { return nil }
        var path = String(text[hostEnd.upperBound...])
        if path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix(".git") { path.removeLast(4) }
        let parts = path.split(separator: "/")
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return "\(parts[0])/\(parts[1])"
    }

    // MARK: - Following

    /// Runs `gh` with arguments and returns its standard output, or nil when
    /// it fails. The real one is `GitHubCLI.run`.
    public typealias Runner = ([String]) -> Data?

    public struct Timing {
        /// How long to wait for GitHub to start a run after the push.
        public var waitForRuns: TimeInterval = 90
        public var pollWhileWaiting: TimeInterval = 5
        public var pollWhileRunning: TimeInterval = 10
        /// Stop following a run that takes longer than this.
        public var giveUpAfter: TimeInterval = 2 * 60 * 60

        public init() {}
    }

    /// Waits for the runs of `commits` to appear, then reports each change
    /// until they finish. Calls `post` with every new state and returns the
    /// last one, or nil when the push started no runs (or gh is unusable).
    @discardableResult
    public static func follow(
        repository: String,
        commits: [String],
        branch: String,
        runner: Runner,
        timing: Timing = Timing(),
        sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
        now: () -> Date = Date.init,
        post: (Update) -> Void
    ) -> Update? {
        // 1. Find the runs. GitHub creates them a few seconds after the push.
        let start = now()
        var ids: [Int] = []
        while ids.isEmpty {
            ids = runIDs(repository: repository, commits: commits, runner: runner)
            if ids.isEmpty {
                guard now().timeIntervalSince(start) < timing.waitForRuns else { return nil }
                sleep(timing.pollWhileWaiting)
            }
        }

        // 2. Follow them until every one has finished.
        var last: Update?
        while true {
            let runs = ids.compactMap { view(run: $0, repository: repository, runner: runner) }
            if !runs.isEmpty {
                let update = summarize(runs, branch: branch)
                if update != last {
                    post(update)
                    last = update
                }
                if update.outcome != .running { return update }
            }
            if now().timeIntervalSince(start) > timing.giveUpAfter { return last }
            sleep(timing.pollWhileRunning)
        }
    }

    static func runIDs(repository: String, commits: [String], runner: Runner) -> [Int] {
        var ids: [Int] = []
        for commit in commits {
            guard let data = runner(["run", "list", "--repo", repository, "--commit", commit, "--limit", "20", "--json", "databaseId,workflowName,status,conclusion,url"]),
                  let runs = try? JSONDecoder().decode([Run].self, from: data)
            else { continue }
            ids += runs.map(\.databaseId).filter { !ids.contains($0) }
        }
        return ids
    }

    static func view(run id: Int, repository: String, runner: Runner) -> Run? {
        guard let data = runner(["run", "view", String(id), "--repo", repository, "--json", "databaseId,workflowName,status,conclusion,url,jobs"]) else { return nil }
        return try? JSONDecoder().decode(Run.self, from: data)
    }
}

/// Finds and runs the user's `gh`.
public enum GitHubCLI {
    /// gh on PATH, else where Homebrew puts it. git hooks often run with a
    /// short PATH, so the usual folders are checked too.
    public static func find(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        let path = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let folders = path + CommandLocator.usualFolders
        return folders.map { "\($0)/gh" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs gh and returns standard output when it exits with 0. Gives up
    /// after `timeout` seconds so a hung network call cannot stall the waiter.
    public static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = 30) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["GH_PROMPT_DISABLED"] = "1"
        environment["NO_COLOR"] = "1"
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        // Read on another thread so a large answer cannot fill the pipe
        // and block gh while we wait for it to exit.
        var data = Data()
        let reader = Thread { data = output.fileHandleForReading.readDataToEndOfFile() }
        reader.start()
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            return nil
        }
        while !reader.isFinished { Thread.sleep(forTimeInterval: 0.01) }
        return process.terminationStatus == 0 ? data : nil
    }
}
