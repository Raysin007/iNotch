import Foundation
import Testing
@testable import NotchProtocol

@Suite("Request from URL")
struct RequestURLTests {
    @Test("a full push URL fills every field")
    func fullPush() throws {
        let url = URL(string: "notch://push?id=deploy&title=Deploying%20site&subtitle=staging&progress=40&icon=hammer&source=ci")!
        let request = try #require(Request(url: url))
        #expect(request.command == .push)
        #expect(request.id == "deploy")
        #expect(request.title == "Deploying site")
        #expect(request.subtitle == "staging")
        #expect(request.progress == 40)
        #expect(request.icon == "hammer")
        #expect(request.source == "ci")
        #expect(request.sound == nil)
        #expect(request.timeout == nil)
    }

    @Test("done with sound and timeout")
    func doneWithFlags() throws {
        let request = try #require(Request(url: URL(string: "notch://done?id=deploy&sound=1&timeout=30")!))
        #expect(request.command == .done)
        #expect(request.sound == true)
        #expect(request.timeout == 30)
    }

    @Test("boolean spellings")
    func flags() throws {
        for (text, expected) in [("true", true), ("yes", true), ("on", true), ("0", false), ("false", false), ("no", false), ("off", false)] {
            let request = try #require(Request(url: URL(string: "notch://fail?sound=\(text)")!))
            #expect(request.sound == expected, "sound=\(text)")
        }
        // A bare flag counts as true.
        let bare = try #require(Request(url: URL(string: "notch://done?sound")!))
        #expect(bare.sound == true)
    }

    @Test("commands with no fields, in both URL shapes")
    func bareCommands() throws {
        #expect(Request(url: URL(string: "notch://list")!)?.command == .list)
        #expect(Request(url: URL(string: "notch://ping")!)?.command == .ping)
        #expect(Request(url: URL(string: "notch://clear")!)?.command == .clear)
        #expect(Request(url: URL(string: "notch:///clear")!)?.command == .clear)
        #expect(Request(url: URL(string: "NOTCH://Push?title=x")!)?.command == .push)
    }

    @Test("unknown fields are ignored")
    func unknownField() throws {
        let request = try #require(Request(url: URL(string: "notch://push?title=x&colour=red")!))
        #expect(request.title == "x")
    }

    @Test("bad input returns nil")
    func badInput() {
        #expect(Request(url: URL(string: "https://example.com/push?title=x")!) == nil)
        #expect(Request(url: URL(string: "notch://dance?title=x")!) == nil)
        #expect(Request(url: URL(string: "notch://")!) == nil)
        #expect(Request(url: URL(string: "notch://push?progress=lots")!) == nil)
        #expect(Request(url: URL(string: "notch://done?sound=maybe")!) == nil)
        #expect(Request(url: URL(string: "notch://done?timeout=soon")!) == nil)
    }

    @Test("a request turns back into the same URL")
    func roundTrip() throws {
        let original = Request(command: .push, id: "deploy", title: "Deploying site", progress: 40, sound: true)
        let url = try #require(original.schemeURL)
        #expect(url.absoluteString == "notch://push?id=deploy&title=Deploying%20site&progress=40&sound=1")
        #expect(Request(url: url) == original)
    }
}

@Suite("Activity limits")
struct ActivityLimitsTests {
    @Test("valid ids")
    func validIDs() {
        for id in ["deploy", "a", "build-42", "my.job_1", String(repeating: "x", count: 64)] {
            #expect(ActivityLimits.isValidID(id), Comment(rawValue: id))
            #expect(ActivityLimits.idProblem(id) == nil, Comment(rawValue: id))
        }
    }

    @Test("invalid ids")
    func invalidIDs() {
        for id in ["", "has space", "slash/no", "emoji\u{1F600}", String(repeating: "x", count: 65), "semi;colon"] {
            #expect(!ActivityLimits.isValidID(id), Comment(rawValue: id))
            #expect(ActivityLimits.idProblem(id) != nil, Comment(rawValue: id))
        }
    }

    @Test("random ids are eight lowercase hex characters and differ")
    func randomIDs() {
        let ids = (0..<50).map { _ in ActivityLimits.randomID() }
        for id in ids {
            #expect(id.count == 8)
            #expect(id.allSatisfy { "0123456789abcdef".contains($0) }, Comment(rawValue: id))
            #expect(ActivityLimits.isValidID(id))
        }
        #expect(Set(ids).count > 45)
    }

    @Test("titles")
    func titles() {
        #expect(ActivityLimits.titleProblem("Deploying") == nil)
        #expect(ActivityLimits.titleProblem("") != nil)
        #expect(ActivityLimits.titleProblem("   ") != nil)
        #expect(ActivityLimits.titleProblem(String(repeating: "t", count: 200)) == nil)
        #expect(ActivityLimits.titleProblem(String(repeating: "t", count: 201)) != nil)
    }
}

@Suite("Activity links")
struct ActivityLinkTests {
    @Test("links that open")
    func accepted() {
        #expect(ActivityLimits.url(from: "https://github.com/x/y/actions/runs/1")?.host == "github.com")
        #expect(ActivityLimits.url(from: "vscode://file/tmp/a.swift")?.scheme == "vscode")
        #expect(ActivityLimits.url(from: "/tmp/build.log")?.isFileURL == true)
        #expect(ActivityLimits.url(from: "~/Downloads")?.path.hasSuffix("/Downloads") == true)
        #expect(ActivityLimits.url(from: " https://example.com ") != nil)
    }

    @Test("links that are refused", arguments: ["", "example.com", "build.log", "https://", "not a url", String(repeating: "a", count: 3000)])
    func refused(text: String) {
        #expect(ActivityLimits.url(from: text) == nil)
        #expect(ActivityLimits.urlProblem(text) != nil)
    }

    @Test("timer lengths")
    func durations() {
        #expect(ActivityLimits.durationProblem(1500) == nil)
        #expect(ActivityLimits.durationProblem(0) != nil)
        #expect(ActivityLimits.durationProblem(.infinity) != nil)
        #expect(ActivityLimits.durationProblem(25 * 3600) != nil)
    }
}

@Suite("Duration text")
struct DurationTextTests {
    @Test("formats")
    func formats() {
        #expect(DurationText.short(0.8) == "0.8s")
        #expect(DurationText.short(0) == "0.0s")
        #expect(DurationText.short(12) == "12s")
        #expect(DurationText.short(59.4) == "59s")
        #expect(DurationText.short(72) == "1m 12s")
        #expect(DurationText.short(3780) == "1h 03m")
        #expect(DurationText.short(-5) == "0.0s")
    }

    @Test("clock style countdown")
    func clock() {
        #expect(DurationText.clock(1500) == "25:00")
        #expect(DurationText.clock(9) == "0:09")
        #expect(DurationText.clock(8.2) == "0:09")
        #expect(DurationText.clock(3900) == "1:05:00")
        #expect(DurationText.clock(-1) == "0:00")
    }

    @Test("parsing timer lengths", arguments: [
        ("25", 1500.0),
        ("90s", 90.0),
        ("1h30m", 5400.0),
        ("1h", 3600.0),
        ("2m 30s", 150.0),
        ("1:30", 90.0),
        ("1:30:00", 5400.0),
        ("0.5h", 1800.0),
    ])
    func parse(text: String, seconds: Double) {
        #expect(DurationText.parse(text) == seconds)
    }

    @Test("rejecting bad timer lengths", arguments: ["", "0", "abc", "5x", "1:2:3:4", "-5", "h", "1::30"])
    func parseRejects(text: String) {
        #expect(DurationText.parse(text) == nil)
    }
}
