import Foundation

/// A model the user can pick for an agent, and the effort levels it supports.
public struct AgentModelOption: Identifiable, Hashable, Sendable {
    /// What is passed to the CLI (`--model opus`, `-m gpt-…`).
    public let id: String
    public let name: String
    public let efforts: [String]

    public init(id: String, name: String, efforts: [String]) {
        self.id = id
        self.name = name
        self.efforts = efforts
    }
}

/// The models on offer for one agent, and what it uses when the user hasn't picked.
public struct AgentModelMenu: Equatable, Sendable {
    public let options: [AgentModelOption]
    /// The agent's own default model id, if known (Codex reads it from its config).
    public let defaultModelID: String?
    public let defaultEffort: String?
    /// Effort levels offered when no particular model is picked.
    public let defaultEfforts: [String]

    public init(options: [AgentModelOption], defaultModelID: String?, defaultEffort: String?, defaultEfforts: [String]) {
        self.options = options
        self.defaultModelID = defaultModelID
        self.defaultEffort = defaultEffort
        self.defaultEfforts = defaultEfforts
    }

    public static let empty = AgentModelMenu(options: [], defaultModelID: nil, defaultEffort: nil, defaultEfforts: [])

    /// Effort levels for `modelID` (or for the default model when `nil`).
    public func efforts(for modelID: String?) -> [String] {
        let id = modelID ?? defaultModelID
        return options.first { $0.id == id }?.efforts ?? defaultEfforts
    }

    public func name(of modelID: String?) -> String? {
        guard let modelID else { return nil }
        return options.first { $0.id == modelID }?.name ?? modelID
    }
}

public enum AgentModels {
    /// Claude Code takes aliases that always mean the latest model of each family.
    public static let claudeEfforts = ["low", "medium", "high", "xhigh", "max"]

    public static func claudeMenu() -> AgentModelMenu {
        AgentModelMenu(
            options: [
                AgentModelOption(id: "fable", name: "Fable", efforts: claudeEfforts),
                AgentModelOption(id: "opus", name: "Opus", efforts: claudeEfforts),
                AgentModelOption(id: "sonnet", name: "Sonnet", efforts: claudeEfforts),
                AgentModelOption(id: "haiku", name: "Haiku", efforts: claudeEfforts),
            ],
            defaultModelID: nil,
            defaultEffort: nil,
            defaultEfforts: claudeEfforts
        )
    }

    /// Codex lists the models the account can use in `~/.codex/models_cache.json`, and its
    /// default model and effort in `~/.codex/config.toml`.
    public static func codexMenu(modelsCache: Data?, config: String?) -> AgentModelMenu {
        var options: [AgentModelOption] = []
        if let modelsCache,
           let root = try? JSONSerialization.jsonObject(with: modelsCache) as? [String: Any],
           let models = root["models"] as? [[String: Any]] {
            for model in models where (model["visibility"] as? String ?? "list") == "list" {
                guard let slug = model["slug"] as? String else { continue }
                let efforts = (model["supported_reasoning_levels"] as? [[String: Any]] ?? [])
                    .compactMap { $0["effort"] as? String }
                options.append(AgentModelOption(id: slug, name: model["display_name"] as? String ?? slug, efforts: efforts))
            }
        }
        let settings = topLevelTOMLStrings(config ?? "")
        let defaultModel = settings["model"]
        let defaultEfforts = options.first { $0.id == defaultModel }?.efforts ?? ["low", "medium", "high"]
        return AgentModelMenu(options: options, defaultModelID: defaultModel,
                              defaultEffort: settings["model_reasoning_effort"], defaultEfforts: defaultEfforts)
    }

    /// "xhigh" → "Extra high".
    public static func effortName(_ effort: String) -> String {
        switch effort {
        case "xhigh": return "Extra high"
        default: return effort.prefix(1).uppercased() + effort.dropFirst()
        }
    }

    /// `key = "value"` pairs before the first `[table]`: enough for Codex's model settings.
    static func topLevelTOMLStrings(_ toml: String) -> [String: String] {
        var values: [String: String] = [:]
        for rawLine in toml.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { break }
            guard !line.hasPrefix("#"), let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces)
            var value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if let hash = value.range(of: " #") { value = String(value[..<hash.lowerBound]).trimmingCharacters(in: .whitespaces) }
            guard value.count >= 2, value.first == "\"" || value.first == "'", value.last == value.first else { continue }
            values[key] = String(value.dropFirst().dropLast())
        }
        return values
    }
}
