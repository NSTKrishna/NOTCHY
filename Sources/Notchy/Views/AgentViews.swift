import AppKit
import SwiftUI
import NotchyCore

/// The agent's logo, for agents without a pet (see `AgentPet`): taken from its own software on this
/// Mac (see `AgentLogos`), otherwise its app icon, otherwise a simple tile. Perch bundles no brand
/// artwork.
struct AgentIcon: View {
    let agent: DetectedAgent
    var size: CGFloat = 28

    var body: some View {
        if let logo = AgentLogos.logo(for: agent) {
            Image(nsImage: logo.image)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                // Logos drawn edge to edge get rounded corners; app icons bring their own.
                .clipShape(RoundedRectangle(cornerRadius: logo.isFullBleed ? size * 0.24 : 0, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Color(white: 0.22))
                .overlay {
                    Image(systemName: "terminal")
                        .font(.system(size: size * 0.46, weight: .medium))
                        .foregroundStyle(Color(white: 0.85))
                }
                .frame(width: size * 0.86, height: size * 0.86)
                .frame(width: size, height: size)
        }
    }
}

/// Finds each agent's logo in software the user already has installed.
@MainActor
enum AgentLogos {
    struct Logo {
        let image: NSImage
        /// Square artwork with no margin of its own, which looks best with rounded corners.
        let isFullBleed: Bool
    }

    private static var cache: [String: Logo?] = [:]

    static func logo(for agent: DetectedAgent) -> Logo? {
        let key = agent.id + "|" + agent.apps.map(\.path).joined(separator: ",")
        if let cached = cache[key] { return cached }
        let logo = find(for: agent)
        cache[key] = logo
        return logo
    }

    private static func find(for agent: DetectedAgent) -> Logo? {
        let fileManager = FileManager.default
        switch agent.id {
        case "codex":
            // The Codex app ships a dark Codex mark, which suits the black notch.
            for app in agent.apps {
                let path = app.path + "/Contents/Resources/icon-codex-dark-color.png"
                if fileManager.fileExists(atPath: path), let image = NSImage(contentsOfFile: path) {
                    return Logo(image: image, isFullBleed: false)
                }
            }
        case "claude-code":
            if let app = agent.apps.first {
                return Logo(image: AppIconCache.icon(forApp: app.path), isFullBleed: false)
            }
            // The Claude Code editor extension carries the Claude logo.
            if let path = ClaudeExtension.newest("claude-logo.png"), let image = NSImage(contentsOfFile: path) {
                return Logo(image: image, isFullBleed: true)
            }
        default:
            break
        }
        if let app = agent.apps.first {
            return Logo(image: AppIconCache.icon(forApp: app.path), isFullBleed: false)
        }
        return nil
    }
}

/// Files that come with the Claude Code editor extension, from the newest one installed.
enum ClaudeExtension {
    static func newest(_ resource: String) -> String? {
        let home = NSHomeDirectory()
        let roots = [".vscode", ".vscode-insiders", ".cursor", ".windsurf", ".antigravity"]
            .map { "\(home)/\($0)/extensions" }
        let fileManager = FileManager.default
        var candidates: [(path: String, modified: Date)] = []
        for root in roots {
            for folder in (try? fileManager.contentsOfDirectory(atPath: root)) ?? []
            where folder.hasPrefix("anthropic.claude-code-") {
                let path = "\(root)/\(folder)/resources/\(resource)"
                guard let attributes = try? fileManager.attributesOfItem(atPath: path) else { continue }
                candidates.append((path, attributes[.modificationDate] as? Date ?? .distantPast))
            }
        }
        return candidates.max { $0.modified < $1.modified }?.path
    }
}

/// App icons are looked up once: the notch redraws every couple of seconds while open.
@MainActor
enum AppIconCache {
    private static var icons: [String: NSImage] = [:]

    static func icon(forApp path: String) -> NSImage {
        if let icon = icons[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icons[path] = icon
        return icon
    }
}

/// "Running · 2 sessions", "Open", "Not running".
func activitySummary(_ activity: AgentStore.Activity) -> String {
    let sessions = activity.sessions.count
    switch (sessions, activity.openApps.isEmpty) {
    case (0, true): return "Not running"
    case (0, false): return "App open"
    case (1, _): return "1 session"
    default: return "\(sessions) sessions"
    }
}

/// Where sessions are running, if anywhere other than a terminal: "in VS Code".
func sessionHosts(_ activity: AgentStore.Activity) -> String? {
    let hosts = Set(activity.sessions.map { $0.host ?? "Terminal" })
    guard !hosts.isEmpty else { return nil }
    return "in " + hosts.sorted().joined(separator: ", ")
}
