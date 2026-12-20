import Foundation

/// Finds the pet the user has in the Codex app: one that ships inside the app, or one of their own
/// in `~/.codex/pets`. Only ever read from where it is; Perch keeps no copy.
public enum CodexPet {
    public static let defaultID = "codex"

    /// The pet chosen in Codex, from its `config.toml`.
    public static func chosenID(config: String?) -> String {
        for rawLine in (config ?? "").split(whereSeparator: \.isNewline) {
            let parts = rawLine.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0] == "selected-avatar-id", let quote = parts[1].first, quote == "\"" || quote == "'",
                  let end = parts[1].dropFirst().firstIndex(of: quote) else { continue }
            let id = String(parts[1][parts[1].index(after: parts[1].startIndex)..<end])
            return id.isEmpty ? defaultID : id
        }
        return defaultID
    }

    /// The sprite sheet of pet `id`, or of Codex's own pet if that one can't be found.
    public static func sheet(id: String, dataDirectory: String?, appPaths: [String]) -> Data? {
        if id.hasPrefix("custom:"), let dataDirectory,
           let data = customSheet(name: String(id.dropFirst("custom:".count)), dataDirectory: dataDirectory) {
            return data
        }
        let archives = appPaths.compactMap { AsarArchive(path: $0 + "/Contents/Resources/app.asar") }
        for name in isPlainName(id) && id != defaultID ? [id, defaultID] : [defaultID] {
            for archive in archives {
                if let data = archive.file(prefix: name + "-spritesheet-", suffix: ".webp") { return data }
            }
        }
        return nil
    }

    private static func customSheet(name: String, dataDirectory: String) -> Data? {
        guard isPlainName(name) else { return nil }
        let folder = URL(fileURLWithPath: dataDirectory).appendingPathComponent("pets").appendingPathComponent(name)
        guard let manifest = try? Data(contentsOf: folder.appendingPathComponent("pet.json")),
              let pet = try? JSONSerialization.jsonObject(with: manifest) as? [String: Any] else { return nil }
        let file = pet["spritesheetPath"] as? String ?? "spritesheet.webp"
        guard isPlainName(file) else { return nil }
        return try? Data(contentsOf: folder.appendingPathComponent(file))
    }

    /// A single file or folder name, so that one read from a file can't lead anywhere else.
    static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\"") && !name.contains("\0")
    }
}

/// An Electron app's resource archive, read just enough to take one file out of it.
///
/// Its index is several megabytes of JSON, so the one entry wanted is searched for rather than
/// the whole thing parsed.
public struct AsarArchive {
    private let handle: FileHandle
    private let index: Data
    /// Where the files' contents start.
    private let base: UInt64

    private static let maximumIndex = 64 << 20
    private static let maximumFile = 32 << 20

    public init?(path: String) {
        guard let handle = FileHandle(forReadingAtPath: path),
              let head = try? handle.read(upToCount: 16), head.count == 16 else { return nil }
        func number(at offset: Int) -> Int {
            (0..<4).reduce(0) { $0 | Int(head[head.startIndex + offset + $1]) << (8 * $1) }
        }
        let length = number(at: 12)
        guard number(at: 0) == 4, length > 0, length < Self.maximumIndex,
              let index = try? handle.read(upToCount: length), index.count == length else { return nil }
        self.handle = handle
        self.index = index
        base = UInt64(8 + number(at: 4))
    }

    /// The first file whose name starts and ends like this (names carry a hash in the middle).
    public func file(prefix: String, suffix: String) -> Data? {
        let needle = Data("\"\(prefix)".utf8)
        var from = index.startIndex
        while let match = index.range(of: needle, in: from..<index.endIndex) {
            from = match.upperBound
            guard let nameEnd = index[match.upperBound...].firstIndex(of: UInt8(ascii: "\"")),
                  index[match.lowerBound..<nameEnd].elementsEqualSuffix(suffix),
                  let entry = object(after: nameEnd),
                  let size = entry["size"] as? Int, size > 0, size <= Self.maximumFile,
                  let offset = (entry["offset"] as? String).flatMap(UInt64.init) else { continue }
            let (position, overflow) = base.addingReportingOverflow(offset)
            guard !overflow, (try? handle.seek(toOffset: position)) != nil,
                  let data = try? handle.read(upToCount: size), data.count == size else { continue }
            return data
        }
        return nil
    }

    /// The JSON object that follows a name: `"name":{…}`.
    private func object(after nameEnd: Data.Index) -> [String: Any]? {
        guard let open = index[nameEnd...].firstIndex(of: UInt8(ascii: "{")), open - nameEnd <= 4 else { return nil }
        var depth = 0
        for position in open..<min(index.endIndex, open + 100_000) {
            if index[position] == UInt8(ascii: "{") { depth += 1 }
            if index[position] == UInt8(ascii: "}") { depth -= 1 }
            if depth == 0 {
                return try? JSONSerialization.jsonObject(with: Data(index[open...position])) as? [String: Any]
            }
        }
        return nil
    }
}

private extension Data {
    func elementsEqualSuffix(_ suffix: String) -> Bool { self.suffix(suffix.utf8.count).elementsEqual(suffix.utf8) }
}
