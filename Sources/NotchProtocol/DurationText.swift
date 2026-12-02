import Foundation

/// Short human durations, the same in the app's banner and the CLI's
/// "exit 0 in 1m 12s" subtitle.
///
///     0.8s    under ten seconds, one decimal
///     12s     under a minute
///     1m 12s  under an hour
///     1h 03m  an hour or more
public enum DurationText {
    public static func short(_ seconds: TimeInterval) -> String {
        let total = max(0, seconds)
        if total < 10 {
            return String(format: "%.1fs", total)
        }
        let whole = Int(total.rounded())
        if whole < 60 {
            return "\(whole)s"
        }
        if whole < 3600 {
            return "\(whole / 60)m \(whole % 60)s"
        }
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        return String(format: "%dh %02dm", hours, minutes)
    }
}
