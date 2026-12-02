import Foundation

/// Limits and helpers for activity ids and text, shared by the app and the
/// CLI so both sides reject the same input.
public enum ActivityLimits {
    public static let maxIDLength = 64
    public static let maxTitleLength = 200
    public static let maxSubtitleLength = 200

    /// Characters an id may contain: letters, digits, dot, underscore, dash.
    /// Kept small so ids are safe in URLs, shell scripts and log lines.
    public static let idCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")

    public static func isValidID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= maxIDLength else { return false }
        // Swift note: `unicodeScalars` walks the string as raw code points,
        // which is what CharacterSet knows how to test.
        return id.unicodeScalars.allSatisfy { idCharacters.contains($0) }
    }

    /// Eight lowercase hex characters, like "3f9a0c21". Short enough to type,
    /// random enough that two scripts running at once will not collide.
    public static func randomID() -> String {
        String(format: "%08x", UInt32.random(in: UInt32.min...UInt32.max))
    }

    /// Explains why an id is rejected, or nil when it is fine.
    public static func idProblem(_ id: String) -> String? {
        if id.isEmpty { return "id must not be empty" }
        if id.count > maxIDLength { return "id must be at most \(maxIDLength) characters" }
        if !isValidID(id) { return "id may only contain letters, digits, '.', '_' and '-'" }
        return nil
    }

    /// Explains why a title is rejected, or nil when it is fine.
    public static func titleProblem(_ title: String) -> String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "title must not be empty" }
        if title.count > maxTitleLength { return "title must be at most \(maxTitleLength) characters" }
        return nil
    }
}
