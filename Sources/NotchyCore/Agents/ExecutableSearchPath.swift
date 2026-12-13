/// Builds the list of directories to look for agent CLIs in.
///
/// An app opened from Finder or at login gets a minimal PATH (`/usr/bin:/bin:/usr/sbin:/sbin`),
/// which misses nearly every place coding agents are installed. So the search combines the PATH
/// of the user's login shell, the app's own PATH, and the usual install locations.
public enum ExecutableSearchPath {
    /// Where agent installers and package managers commonly put executables, `~`-relative.
    public static let wellKnownDirectories = [
        "~/.local/bin",            // Claude Code native installer, pipx, uv tools, npm prefix
        "~/.claude/local",         // Claude Code's older local install
        "/opt/homebrew/bin",       // Homebrew on Apple silicon
        "/usr/local/bin",          // Homebrew on Intel, manual installs
        "~/.npm-global/bin",
        "~/.bun/bin",
        "~/.volta/bin",
        "~/.deno/bin",
        "~/.cargo/bin",
        "~/.opencode/bin",
        "~/Library/pnpm",
        "~/.yarn/bin",
        "~/go/bin",
        "/usr/bin",
        "/bin",
    ]

    /// - Parameters:
    ///   - loginShellPath: `$PATH` as the user's login shell sets it, if it could be read.
    ///   - processPath: this process's own `$PATH`.
    ///   - nvmNodeVersions: folder names under `~/.nvm/versions/node` (e.g. `v22.18.0`).
    /// - Returns: absolute directories, without duplicates, in priority order.
    public static func build(
        loginShellPath: String?,
        processPath: String?,
        home: String,
        nvmNodeVersions: [String]
    ) -> [String] {
        var directories: [String] = []
        directories += split(loginShellPath)
        directories += split(processPath)
        directories += wellKnownDirectories
        // Newest Node first, so a global npm install under the current version wins.
        directories += nvmNodeVersions
            .sorted { compareVersions($0, $1) == .orderedDescending }
            .map { "~/.nvm/versions/node/\($0)/bin" }

        var seen = Set<String>()
        return directories
            .map { expandingTilde($0, home: home) }
            .map { $0.count > 1 && $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
            .filter { $0.hasPrefix("/") && seen.insert($0).inserted }
    }

    public static func expandingTilde(_ path: String, home: String) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home + path.dropFirst(1) }
        return path
    }

    /// Replaces the home directory with `~`, for display.
    public static func abbreviatingHome(_ path: String, home: String) -> String {
        guard !home.isEmpty, path == home || path.hasPrefix(home + "/") else { return path }
        return "~" + path.dropFirst(home.count)
    }

    private static func split(_ path: String?) -> [String] {
        (path ?? "").split(separator: ":").map(String.init).filter { !$0.isEmpty }
    }

    /// Compares `v22.18.0`-style versions numerically, so `v9` sorts below `v22`.
    static func compareVersions(_ lhs: String, _ rhs: String) -> Ordering {
        let parts = { (s: String) in
            s.drop(while: { !$0.isNumber }).split(separator: ".").map { Int($0) ?? 0 }
        }
        let (a, b) = (parts(lhs), parts(rhs))
        for i in 0..<max(a.count, b.count) {
            let (x, y) = (i < a.count ? a[i] : 0, i < b.count ? b[i] : 0)
            if x != y { return x < y ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    enum Ordering { case orderedAscending, orderedSame, orderedDescending }
}
