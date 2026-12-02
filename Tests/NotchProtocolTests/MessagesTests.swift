import Foundation
import Testing
@testable import NotchProtocol

@Suite("Wire protocol")
struct MessagesTests {
    @Test("request round trips through one JSON line")
    func requestRoundTrip() throws {
        let request = Request(command: .push, id: "deploy", title: "Deploying", progress: 40, sound: true)
        let line = try WireCoding.encodeLine(request)
        #expect(line.last == 0x0A)
        let decoded = try WireCoding.decode(Request.self, from: line.dropLast())
        #expect(decoded == request)
    }

    @Test("unknown fields are ignored and missing optionals decode as nil")
    func lenientDecoding() throws {
        let json = #"{"command":"done","id":"x","future_field":1}"#.data(using: .utf8)!
        let decoded = try WireCoding.decode(Request.self, from: json)
        #expect(decoded.command == .done)
        #expect(decoded.id == "x")
        #expect(decoded.progress == nil)
    }

    @Test("url, duration and wait travel over the wire and the URL scheme")
    func newFields() throws {
        let request = Request(command: .push, id: "focus", title: "Focus", url: "https://example.com/run/1", duration: 1500)
        let line = try WireCoding.encodeLine(request)
        #expect(try WireCoding.decode(Request.self, from: line.dropLast()) == request)
        let link = try #require(request.schemeURL)
        #expect(link.absoluteString == "notch://push?id=focus&title=Focus&url=https://example.com/run/1&duration=1500")
        #expect(Request(url: link) == request)
        #expect(Request(url: URL(string: "notch://wait?id=agent&title=Needs%20you")!)?.command == .wait)
        #expect(Request(url: URL(string: "notch://push?title=x&duration=soon")!) == nil)
    }

    @Test("activity states: waiting is live, timers know their time left")
    func states() {
        let waiting = Activity(id: "a", title: "t", state: .waiting)
        #expect(waiting.isRunning && waiting.isWaiting && !waiting.isFinished)
        #expect(Activity(id: "a", title: "t", state: .failed).isFinished)
        let now = Date()
        let timer = Activity(id: "t", title: "Focus", endsAt: now.addingTimeInterval(90))
        #expect(timer.isTimer)
        #expect(timer.remaining(at: now) == 90)
        #expect(timer.remaining(at: now.addingTimeInterval(200)) == 0)
        #expect(Activity(id: "a", title: "t").remaining() == nil)
    }

    @Test("activity clamps progress into 0...100")
    func progressClamp() {
        #expect(Activity(id: "a", title: "t", progress: 140).progress == 100)
        #expect(Activity(id: "a", title: "t", progress: -5).progress == 0)
        #expect(Activity(id: "a", title: "t", progress: 55).fraction == 0.55)
    }

    @Test("response carries activities with ISO 8601 dates")
    func responseDates() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let activity = Activity(id: "a", title: "t", startedAt: date, updatedAt: date)
        let line = try WireCoding.encodeLine(Response.success(id: "a", activities: [activity]))
        let text = String(decoding: line, as: UTF8.self)
        #expect(text.contains("2023-11-14T22:13:20Z"))
        let decoded = try WireCoding.decode(Response.self, from: line)
        #expect(decoded.activities?.first?.startedAt == date)
    }

    @Test("socket path honours the environment override")
    func socketOverride() {
        setenv(SocketPath.environmentKey, "/tmp/test-notch.sock", 1)
        defer { unsetenv(SocketPath.environmentKey) }
        #expect(SocketPath.default == "/tmp/test-notch.sock")
    }
}
