import AppKit
import ImageIO
import Observation
import NotchyCore

/// What an agent's pet is drawn from.
enum PetArt: Equatable {
    /// A Codex pet: every pose drawn frame by frame.
    case sprites(PetSprites)
    /// Claude's pet: blocks, moved by Perch.
    case pixels(PixelPet)

    static func == (one: PetArt, other: PetArt) -> Bool {
        switch (one, other) {
        case let (.sprites(a), .sprites(b)): a === b
        case let (.pixels(a), .pixels(b)): a == b
        default: false
        }
    }
}

/// Each agent's pet, read once from the software it comes with on this Mac: Claude's from its editor
/// extension, Codex's from the Codex app (the one chosen there, or the user's own). Perch bundles
/// none of them, and an agent whose pet isn't here keeps its logo.
@MainActor
@Observable
final class PetLibrary {
    static let shared = PetLibrary()

    enum Entry: Equatable {
        case pet(PetArt)
        /// Looked for, and not on this Mac.
        case missing
    }

    private var entries: [String: Entry] = [:]
    /// What each entry was read from, so it's read again only when that changes.
    @ObservationIgnored private var sources: [String: String] = [:]
    @ObservationIgnored private var loading: Set<String> = []

    /// `nil` until it has been looked for.
    func entry(for agent: DetectedAgent) -> Entry? { entries[agent.id] }

    /// Reads the agent's pet if it hasn't been, or if another was chosen since.
    func load(_ agent: DetectedAgent) async {
        guard loading.insert(agent.id).inserted else { return }
        defer { loading.remove(agent.id) }
        let known = sources[agent.id]
        // Reading and decoding a sheet takes a moment, so it stays off the main thread.
        let found = await Task.detached(priority: .userInitiated) { Self.read(agent, unless: known) }.value
        guard let found else { return }
        sources[agent.id] = found.source
        entries[agent.id] = found.art.map(Entry.pet) ?? .missing
    }

    private struct Found: @unchecked Sendable { // Images that nothing changes once made.
        let source: String
        let art: PetArt?
    }

    /// `nil` when nothing has changed since `known`.
    private nonisolated static func read(_ agent: DetectedAgent, unless known: String?) -> Found? {
        switch agent.id {
        case "claude-code":
            let path = ClaudeExtension.newest("clawd.svg")
            let source = path ?? "none"
            guard source != known else { return nil }
            let svg = path.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
            return Found(source: source, art: svg.flatMap(PixelPet.init(svg:)).map(PetArt.pixels))
        case "codex":
            let config = agent.dataDirectory.flatMap { try? String(contentsOfFile: $0 + "/config.toml", encoding: .utf8) }
            let id = CodexPet.chosenID(config: config)
            let source = id + "|" + agent.apps.map(\.path).joined(separator: ",")
            guard source != known else { return nil }
            let sheet = CodexPet.sheet(id: id, dataDirectory: agent.dataDirectory, appPaths: agent.apps.map(\.path))
            return Found(source: source, art: sheet.flatMap(PetSprites.init(sheet:)).map(PetArt.sprites))
        default:
            return known == nil ? Found(source: "none", art: nil) : nil
        }
    }
}

/// A Codex pet's frames, cut from its sheet and scaled down: whole sheets decode to 14 MB, and the
/// notch draws them at about a tenth of that size.
final class PetSprites: @unchecked Sendable { // Only `sized` changes, and only on the main actor.
    typealias Frames = [PetSheet.Row: [CGImage]]

    private static let baseHeight = 104
    private let base: Frames
    @MainActor private var sized: [Int: Frames] = [:]

    init?(sheet data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              // Checked before decoding: nothing else is worth the memory.
              PetSheet.isSheet(width: width, height: height),
              let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        var base: Frames = [:]
        for row in PetSheet.Row.allCases {
            let frames = row.durations.indices.compactMap { column in
                sheet.cropping(to: PetSheet.rect(row: row, column: column)).flatMap { Self.scaled($0, height: Self.baseHeight) }
            }
            guard frames.count == row.durations.count else { return nil }
            base[row] = frames
        }
        self.base = base
    }

    /// The frames at exactly the pixels they'll be shown at, so they stay crisp when tiny.
    @MainActor func frames(height: Int) -> Frames {
        guard height < Self.baseHeight else { return base }
        if let frames = sized[height] { return frames }
        let frames = base.mapValues { $0.map { Self.scaled($0, height: height) ?? $0 } }
        sized[height] = frames
        return frames
    }

    private static func scaled(_ image: CGImage, height: Int) -> CGImage? {
        let width = Int((CGFloat(height) * PetSheet.cell.width / PetSheet.cell.height).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
