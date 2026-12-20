import Foundation

/// What an agent changed in one file, as lines added and removed.
public struct FileEdit: Equatable, Sendable, Identifiable {
    public struct Line: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case same, added, removed
            /// Lines left out between two changes.
            case gap
        }
        public let kind: Kind
        public let text: String

        public init(_ kind: Kind, _ text: String) {
            self.kind = kind
            self.text = text
        }
    }

    public let path: String
    public let added: Int
    public let removed: Int
    /// The first lines of the change; `added` and `removed` count all of it.
    public let lines: [Line]
    public let isCut: Bool

    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }

    /// Kept per edit: a whole new file can run to thousands of lines, and turns hold many edits.
    static let lineLimit = 80

    init(path: String, lines: [Line]) {
        self.path = path
        added = lines.count { $0.kind == .added }
        removed = lines.count { $0.kind == .removed }
        self.lines = lines.prefix(Self.lineLimit).map { $0.text.count > 400 ? Line($0.kind, String($0.text.prefix(400)) + "…") : $0 }
        isCut = lines.count > Self.lineLimit
    }

    private init(path: String, added: Int, removed: Int, lines: [Line], isCut: Bool) {
        (self.path, self.added, self.removed, self.lines, self.isCut) = (path, added, removed, lines, isCut)
    }

    /// One piece of text replaced by another, or a file written whole (`old` empty).
    public init(path: String, old: String, new: String) {
        self.init(path: path, lines: Self.difference(Self.split(old), Self.split(new)))
    }

    /// From a unified diff, or a patch in the same `+`/`-`/space form.
    public init(path: String, diff: String) {
        var lines: [Line] = []
        for line in Self.split(diff) {
            if line.hasPrefix("@@") {
                if !lines.isEmpty { lines.append(Line(.gap, "")) }
            } else if line.hasPrefix("+++ ") || line.hasPrefix("--- ") || line.hasPrefix("diff ") || line.hasPrefix("index ")
                        || line.hasPrefix("\\") {
                continue
            } else if line.hasPrefix("+") {
                lines.append(Line(.added, String(line.dropFirst())))
            } else if line.hasPrefix("-") {
                lines.append(Line(.removed, String(line.dropFirst())))
            } else {
                lines.append(Line(.same, String(line.dropFirst())))
            }
        }
        self.init(path: path, lines: lines)
    }

    /// Codex's `apply_patch` input: several files in one, each under a `*** Update File:` line.
    public static func patch(_ text: String) -> [FileEdit] {
        var edits: [FileEdit] = [], path: String?, body: [String] = []
        func finish() {
            if let path { edits.append(FileEdit(path: path, diff: body.joined(separator: "\n"))) }
            body = []
        }
        for line in split(text) {
            if line.hasPrefix("*** ") {
                for marker in ["*** Update File: ", "*** Add File: ", "*** Delete File: "] where line.hasPrefix(marker) {
                    finish()
                    path = String(line.dropFirst(marker.count))
                }
            } else if path != nil {
                body.append(line)
            }
        }
        finish()
        return edits
    }

    /// Edits to the same file, put together in the order they were made.
    public static func merged(_ edits: [FileEdit]) -> [FileEdit] {
        var order: [String] = [], files: [String: FileEdit] = [:]
        for edit in edits {
            guard let earlier = files[edit.path] else {
                order.append(edit.path)
                files[edit.path] = edit
                continue
            }
            let lines = earlier.lines + [Line(.gap, "")] + edit.lines
            files[edit.path] = FileEdit(path: edit.path, added: earlier.added + edit.added, removed: earlier.removed + edit.removed,
                                        lines: Array(lines.prefix(lineLimit)),
                                        isCut: earlier.isCut || edit.isCut || lines.count > lineLimit)
        }
        return order.compactMap { files[$0] }
    }

    // MARK: - Lines

    private static func split(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    /// What changed, with up to two unchanged lines around it.
    static func difference(_ old: [String], _ new: [String]) -> [Line] {
        var start = 0
        while start < min(old.count, new.count), old[start] == new[start] { start += 1 }
        var oldEnd = old.count, newEnd = new.count
        while oldEnd > start, newEnd > start, old[oldEnd - 1] == new[newEnd - 1] { oldEnd -= 1; newEnd -= 1 }

        let before = old[max(0, start - 2)..<start].map { Line(.same, $0) }
        let after = old[oldEnd..<min(old.count, oldEnd + 2)].map { Line(.same, $0) }
        return before + middle(Array(old[start..<oldEnd]), Array(new[start..<newEnd])) + after
    }

    private static func middle(_ old: [String], _ new: [String]) -> [Line] {
        // Very large changes are shown as taken out and put in, rather than matched line by line.
        guard !old.isEmpty, !new.isEmpty, old.count * new.count <= 60_000 else {
            return old.map { Line(.removed, $0) } + new.map { Line(.added, $0) }
        }
        // How many lines the rest of both have in common, from each pair of positions on.
        var common = Array(repeating: Array(repeating: 0, count: new.count + 1), count: old.count + 1)
        for i in old.indices.reversed() {
            for j in new.indices.reversed() {
                common[i][j] = old[i] == new[j] ? common[i + 1][j + 1] + 1 : max(common[i + 1][j], common[i][j + 1])
            }
        }
        var lines: [Line] = [], i = 0, j = 0
        while i < old.count || j < new.count {
            if i < old.count, j < new.count, old[i] == new[j] {
                lines.append(Line(.same, old[i])); i += 1; j += 1
            } else if i < old.count, j == new.count || common[i + 1][j] >= common[i][j + 1] {
                lines.append(Line(.removed, old[i])); i += 1
            } else {
                lines.append(Line(.added, new[j])); j += 1
            }
        }
        return lines
    }
}
