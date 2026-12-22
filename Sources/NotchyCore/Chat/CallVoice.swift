import Foundation

/// One of the voices Kokoro can speak a call with, as its file is named: `af_heart` is Heart,
/// an American woman.
public struct CallVoice: Hashable, Identifiable, Sendable {
    public let id: String

    public init(id: String) {
        self.id = id
    }

    /// The one that comes with the model.
    public static let standard = CallVoice(id: "af_heart")

    /// The accents the English model speaks. A voice of another language would read English wrongly.
    private static let accents: [Character: String] = ["a": "American", "b": "British"]
    private static let genders: [Character: String] = ["f": "woman", "m": "man"]

    /// Whether the name is one of an English voice: accent, gender, an underscore, then who.
    public var isEnglish: Bool {
        let parts = id.split(separator: "_", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 2, !parts[1].isEmpty,
              parts[1].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return false }
        return Self.accents[parts[0].first!] != nil && Self.genders[parts[0].last!] != nil
    }

    /// "Heart".
    public var who: String {
        isEnglish ? id.dropFirst(3).replacingOccurrences(of: "_", with: " ").capitalized : id
    }

    /// "Heart, American woman".
    public var name: String {
        guard isEnglish else { return id }
        return "\(who), \(Self.accents[id.first!]!) \(Self.genders[id.dropFirst().first!]!)"
    }

    /// What the voice says when it is picked, so it is heard before a call uses it.
    public var sample: String { "Hi, I'm \(who). This is how I sound on a call." }

    /// The voices in the model's folder: those ready to use (`<voice>.bin`) and those fetched but
    /// not yet converted (`voices/<voice>.json`). The standard one is first, the rest by name.
    public static func installed(in folder: URL) -> [CallVoice] {
        let files = FileManager.default
        func names(in folder: URL, ending: String) -> [String] {
            ((try? files.contentsOfDirectory(atPath: folder.path)) ?? [])
                .filter { $0.hasSuffix(ending) }.map { String($0.dropLast(ending.count)) }
        }
        let found = Set(names(in: folder, ending: ".bin") + names(in: folder.appendingPathComponent("voices"), ending: ".json"))
            .map(CallVoice.init).filter(\.isEnglish)
        return found.sorted { ($0 != standard ? 1 : 0, $0.name) < ($1 != standard ? 1 : 0, $1.name) }
    }

    /// The voice to speak with when `id` was chosen: that one if it is there, else the standard one.
    public static func chosen(_ id: String?, from voices: [CallVoice]) -> CallVoice {
        voices.first { $0.id == id } ?? standard
    }
}
