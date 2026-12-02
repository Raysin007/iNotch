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

    /// Clock style for a countdown: "25:00", "0:09", "1:05:00".
    public static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(max(0, seconds).rounded(.up))
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        let secs = whole % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// Reads what a person types for a timer length and returns seconds, or
    /// nil when it makes no sense. A bare number means minutes.
    ///
    ///     25        25 minutes
    ///     90s       90 seconds
    ///     1h30m     an hour and a half
    ///     1:30      one minute thirty seconds
    ///     1:30:00   an hour and a half
    public static func parse(_ text: String) -> TimeInterval? {
        // Spaces inside are dropped, so "2m 30s" reads the same as "2m30s".
        let trimmed = text.replacingOccurrences(of: " ", with: "").lowercased()
        guard !trimmed.isEmpty else { return nil }

        if trimmed.contains(":") {
            let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false).map { Double($0) }
            guard parts.allSatisfy({ $0 != nil && $0! >= 0 }), (2...3).contains(parts.count) else { return nil }
            let numbers = parts.map { $0! }
            let total = numbers.count == 2
                ? numbers[0] * 60 + numbers[1]
                : numbers[0] * 3600 + numbers[1] * 60 + numbers[2]
            return total > 0 ? total : nil
        }

        if let minutes = Double(trimmed) {
            return minutes > 0 && minutes.isFinite ? minutes * 60 : nil
        }

        // Units: any mix of h, m, s, each with a number in front, like "1h30m".
        var total: TimeInterval = 0
        var number = ""
        var sawUnit = false
        for character in trimmed {
            if character.isNumber || character == "." {
                number.append(character)
                continue
            }
            guard let value = Double(number), value >= 0 else { return nil }
            switch character {
            case "h": total += value * 3600
            case "m": total += value * 60
            case "s": total += value
            default: return nil
            }
            number = ""
            sawUnit = true
        }
        guard number.isEmpty, sawUnit, total > 0, total.isFinite else { return nil }
        return total
    }
}
