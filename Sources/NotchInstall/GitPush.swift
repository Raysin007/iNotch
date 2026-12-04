import Foundation

/// The parts of the git push hook that are plain logic, here so tests can
/// reach them (the CLI is an executable, which tests cannot import).
public enum GitPush {
    public struct Ref: Equatable {
        /// The full remote ref, for example refs/heads/main or refs/tags/v1.
        public var remoteRef: String
        public var sha: String

        public init(remoteRef: String, sha: String) {
            self.remoteRef = remoteRef
            self.sha = sha
        }

        public var isBranch: Bool { remoteRef.hasPrefix("refs/heads/") }
        /// "main" for a branch, "v1" for a tag.
        public var shortName: String {
            for prefix in ["refs/heads/", "refs/tags/"] where remoteRef.hasPrefix(prefix) {
                return String(remoteRef.dropFirst(prefix.count))
            }
            return remoteRef
        }
    }

    /// git calls the hook as `pre-push <remote name> <remote url>` and lists
    /// the refs on stdin, one per line:
    ///   <local ref> <local sha> <remote ref> <remote sha>
    public static func parseRefs(_ input: String) -> [Ref] {
        input.split(whereSeparator: \.isNewline).compactMap { line -> Ref? in
            let parts = line.split(separator: " ")
            guard parts.count == 4 else { return nil }
            // A sha of all zeros means the ref is being deleted.
            guard parts[1].contains(where: { $0 != "0" }) else { return nil }
            return Ref(remoteRef: String(parts[2]), sha: String(parts[1]))
        }
    }

    /// True for `git push --dry-run` or `-n`, which run the hook but move
    /// nothing, so there is no result to announce.
    public static func isDryRun(_ words: [String]) -> Bool {
        guard let push = words.firstIndex(of: "push") else { return false }
        return words[words.index(after: push)...].contains { word in
            word == "--dry-run" || (word.hasPrefix("-") && !word.hasPrefix("--") && word.contains("n"))
        }
    }
}
