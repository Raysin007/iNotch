import Foundation
import Testing
import NotchInstall

@Suite("git push hook logic")
struct GitPushTests {
    @Test("refs: branches and tags are kept with their full names, deletions are dropped")
    func refs() {
        let input = """
        refs/heads/main 1111111111111111111111111111111111111111 refs/heads/main 0000000000000000000000000000000000000000
        refs/tags/v1 2222222222222222222222222222222222222222 refs/tags/v1 0000000000000000000000000000000000000000
        (delete) 0000000000000000000000000000000000000000 refs/heads/old 3333333333333333333333333333333333333333
        """
        let refs = GitPush.parseRefs(input)
        #expect(refs.map(\.shortName) == ["main", "v1"])
        #expect(refs.map(\.isBranch) == [true, false])
    }

    @Test("dry runs are spotted in git's own command line")
    func dryRun() {
        #expect(GitPush.isDryRun(["git", "push", "--dry-run"]))
        #expect(GitPush.isDryRun(["/usr/bin/git", "push", "-n", "origin", "main"]))
        #expect(GitPush.isDryRun(["git", "push", "-nf"]))
        #expect(!GitPush.isDryRun(["git", "push", "-u", "origin", "feature-n"]))
        #expect(!GitPush.isDryRun(["git", "push", "--no-verify"]))
        #expect(!GitPush.isDryRun(["git", "-c", "x=y", "fetch", "-n"]))
    }
}

@Suite("GitHub Actions")
struct GitHubActionsTests {
    typealias Run = GitHubActions.Run
    typealias Job = GitHubActions.Job

    @Test("GitHub remote URLs in every common form; other hosts are not GitHub")
    func repository() {
        for url in [
            "https://github.com/Raysin007/iNotch.git",
            "https://github.com/Raysin007/iNotch",
            "git@github.com:Raysin007/iNotch.git",
            "ssh://git@github.com/Raysin007/iNotch.git",
            "https://user@github.com/Raysin007/iNotch/",
        ] {
            #expect(GitHubActions.repository(fromRemoteURL: url) == "Raysin007/iNotch", "\(url)")
        }
        #expect(GitHubActions.repository(fromRemoteURL: "git@gitlab.com:a/b.git") == nil)
        #expect(GitHubActions.repository(fromRemoteURL: "https://github.com/onlyowner") == nil)
        #expect(GitHubActions.repository(fromRemoteURL: "/tmp/repo.git") == nil)
    }

    @Test("summaries: running with job progress, passed, failed with the failing job")
    func summaries() {
        let running = Run(databaseId: 1, workflowName: "CI", status: "in_progress", url: "https://x/1", jobs: [
            Job(name: "build", status: "completed", conclusion: "success"),
            Job(name: "test", status: "in_progress"),
        ])
        let update = GitHubActions.summarize([running], branch: "main")
        #expect(update == .init(outcome: .running, title: "CI running", subtitle: "main, 1 of 2 jobs", progress: 50, url: "https://x/1"))

        let passed = Run(databaseId: 1, workflowName: "CI", status: "completed", conclusion: "success", url: "https://x/1")
        let lint = Run(databaseId: 2, workflowName: "Lint", status: "completed", conclusion: "skipped", url: "https://x/2")
        #expect(GitHubActions.summarize([passed], branch: "main").title == "CI passed")
        #expect(GitHubActions.summarize([passed, lint], branch: "main").title == "All 2 workflows passed")

        let failed = Run(databaseId: 2, workflowName: "Lint", status: "completed", conclusion: "failure", url: "https://x/2", jobs: [
            Job(name: "swiftlint", status: "completed", conclusion: "failure"),
        ])
        let failure = GitHubActions.summarize([running, failed], branch: "main")
        #expect(failure == .init(outcome: .failed, title: "Lint failed", subtitle: "main, swiftlint", progress: nil, url: "https://x/2"))
    }

    /// A fake gh: answers `run list` with nothing for the first call, then
    /// one run, and `run view` with a different state each time.
    final class FakeGH {
        var listCalls = 0
        var views: [String]
        var calls: [[String]] = []

        init(views: [String]) { self.views = views }

        func run(_ arguments: [String]) -> Data? {
            calls.append(arguments)
            if arguments.starts(with: ["run", "list"]) {
                listCalls += 1
                return Data((listCalls == 1 ? "[]" : #"[{"databaseId":42,"workflowName":"CI","status":"queued","conclusion":"","url":"https://github.com/o/r/actions/runs/42"}]"#).utf8)
            }
            return Data((views.count > 1 ? views.removeFirst() : views[0]).utf8)
        }
    }

    @Test("follow: waits for the run to appear, reports each change once, ends with the result")
    func follow() {
        let queued = #"{"databaseId":42,"workflowName":"CI","status":"queued","conclusion":"","url":"https://github.com/o/r/actions/runs/42","jobs":[]}"#
        let half = #"{"databaseId":42,"workflowName":"CI","status":"in_progress","conclusion":"","url":"https://github.com/o/r/actions/runs/42","jobs":[{"name":"build","status":"completed","conclusion":"success"},{"name":"test","status":"in_progress","conclusion":""}]}"#
        let done = #"{"databaseId":42,"workflowName":"CI","status":"completed","conclusion":"success","url":"https://github.com/o/r/actions/runs/42","jobs":[{"name":"build","status":"completed","conclusion":"success"},{"name":"test","status":"completed","conclusion":"success"}]}"#
        let gh = FakeGH(views: [queued, half, half, done])
        var clock = Date(timeIntervalSince1970: 0)
        var posted: [GitHubActions.Update] = []

        let last = GitHubActions.follow(
            repository: "o/r", commits: ["abc"], branch: "main",
            runner: gh.run, sleep: { clock += $0 }, now: { clock },
            post: { posted.append($0) }
        )
        #expect(last?.outcome == .passed)
        #expect(posted.map(\.title) == ["CI running", "CI running", "CI passed"])
        #expect(posted[1].progress == 50)
        #expect(gh.calls[0] == ["run", "list", "--repo", "o/r", "--commit", "abc", "--limit", "20", "--json", "databaseId,workflowName,status,conclusion,url"])
    }

    @Test("follow: no runs within the wait, or gh failing, means nothing to follow")
    func nothingToFollow() {
        var clock = Date(timeIntervalSince1970: 0)
        let none = GitHubActions.follow(
            repository: "o/r", commits: ["abc"], branch: "main",
            runner: { _ in Data("[]".utf8) }, sleep: { clock += $0 }, now: { clock }, post: { _ in }
        )
        #expect(none == nil)
        let broken = GitHubActions.follow(
            repository: "o/r", commits: ["abc"], branch: "main",
            runner: { _ in nil }, sleep: { clock += $0 }, now: { clock }, post: { _ in }
        )
        #expect(broken == nil)
    }
}
