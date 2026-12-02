import Foundation

/// Finds a video call link in free text. Pure functions only, so the tests can
/// feed it strings without touching EventKit.
///
/// Swift note: an `enum` with no cases is a common way to group static
/// functions under one name. Nothing can ever create a value of it.
enum MeetingLinkDetector {
    /// One pattern for https links on the hosts we know how to join. Zoom is
    /// narrowed to the `/j/` and `/my/` paths so a link to zoom.us itself does
    /// not count as a meeting. Subdomains are allowed for every host because
    /// Zoom and Webex use per company ones (acme.zoom.us, acme.webex.com).
    ///
    /// Swift note: `#"..."#` is a raw string. Backslashes inside it are kept
    /// as written, which keeps a regular expression readable.
    private static let pattern = #"https://(?:[A-Za-z0-9-]+\.)*(?:zoom\.us/(?:j|my)/|meet\.google\.com/|teams\.microsoft\.com/|teams\.live\.com/|webex\.com/|whereby\.com/|around\.co/|meet\.jit\.si/|facetime\.apple\.com/)[^\s<>"'\)\]]*"#

    /// Swift note: `try!` crashes if the call throws. It is fine here because
    /// the pattern is a constant that the tests exercise.
    private static let regex = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])

    /// Characters a sentence may leave stuck to the end of a pasted link.
    private static let trailingPunctuation = CharacterSet(charactersIn: ".,;:!?")

    /// The first meeting link in `text`, or nil when there is none.
    static func firstLink(in text: String?) -> URL? {
        guard let text, !text.isEmpty else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              let matchRange = Range(match.range, in: text)
        else { return nil }

        let raw = String(text[matchRange])
        let trimmed = raw.trimmingCharacters(in: trailingPunctuation)
        return URL(string: trimmed)
    }

    /// Checks a URL the calendar already stores as a link. Only meeting hosts
    /// count, so a link to a ticket page or a web site is ignored.
    static func meetingLink(from url: URL?) -> URL? {
        guard let url else { return nil }
        return firstLink(in: url.absoluteString)
    }

    /// The join link for an event, looking in the places people put it: the
    /// event's own URL field first, then the location, then the notes.
    static func joinURL(url: URL?, location: String?, notes: String?) -> URL? {
        if let link = meetingLink(from: url) { return link }
        if let link = firstLink(in: location) { return link }
        return firstLink(in: notes)
    }
}
