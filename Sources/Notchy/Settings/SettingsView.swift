import SwiftUI
import NotchyCore

/// The pages of Settings, grouped into sections in the sidebar.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, appearance, motion, shortcuts, agents, about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .motion: "Motion"
        case .shortcuts: "Shortcuts"
        case .agents: "Coding Agents"
        case .about: "About"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .motion: "wind"
        case .shortcuts: "command"
        case .agents: "sparkles"
        case .about: "info.circle"
        }
    }

    /// Words a search can match, beyond the title.
    var keywords: [String] {
        switch self {
        case .general: ["launch", "login", "haptic", "vibration", "strength", "hover", "click", "sensitivity", "display", "screen"]
        case .appearance: ["theme", "colour", "color", "accent", "font", "serif", "claude", "codex", "preset"]
        case .motion: ["animation", "spring", "swell", "activity", "indicator", "reduce"]
        case .shortcuts: ["keyboard", "option", "history", "folders", "hotkey"]
        case .agents: ["claude", "codex", "gemini", "cursor", "cli", "scan"]
        case .about: ["version", "reset", "quit", "github"]
        }
    }

    var badge: String? { self == .appearance ? "New" : nil }

    /// Sidebar sections, in order. `nil` is the unlabelled top section.
    static let sections: [(title: String?, pages: [SettingsPage])] = [
        (nil, [.general]),
        ("Notch", [.appearance, .motion, .shortcuts]),
        ("Agents", [.agents]),
        ("NOTCHY", [.about]),
    ]
}

/// Which page is showing and what the search field holds. A `@StateObject` rather than `@State`:
/// from the macOS 27 SDK `@State` is a macro whose plugin ships only with Xcode.
final class SettingsNavigation: ObservableObject {
    @Published var page: SettingsPage
    @Published var search = ""

    init(page: SettingsPage = .general) {
        self.page = page
    }
}

struct SettingsView: View {
    let store: AgentStore
    let settings: NotchSettings
    @StateObject private var navigation: SettingsNavigation

    init(store: AgentStore, settings: NotchSettings, initialPage: SettingsPage = .general) {
        self.store = store
        self.settings = settings
        _navigation = StateObject(wrappedValue: SettingsNavigation(page: initialPage))
    }

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(navigation: navigation)
                .frame(width: 232)
            SettingsDetail(page: navigation.page, store: store, settings: settings)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 720, minHeight: 560)
        // Dark glass: a deep tint over the frosted window, whatever the wallpaper behind.
        .background(LinearGradient(colors: [Color(white: 0.09).opacity(0.86), Color(white: 0.06).opacity(0.9)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Sidebar

private struct SettingsSidebar: View {
    @ObservedObject var navigation: SettingsNavigation

    private var sections: [(title: String?, pages: [SettingsPage])] {
        let query = navigation.search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return SettingsPage.sections }
        return SettingsPage.sections.compactMap { section in
            let pages = section.pages.filter { page in
                page.title.lowercased().contains(query) || page.keywords.contains { $0.contains(query) }
            }
            return pages.isEmpty ? nil : (section.title, pages)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(SettingsStyle.secondary)
                TextField("Search", text: $navigation.search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .onSubmit {
                        if let first = sections.first?.pages.first { navigation.page = first }
                    }
            }
            .padding(.horizontal, 11)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.08)))
            .padding(.horizontal, 14)
            .padding(.top, 52) // Clear of the window's traffic lights.
            .padding(.bottom, 12)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                        if let title = section.title {
                            Text(title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(SettingsStyle.tertiary)
                                .padding(.leading, 12)
                                .padding(.top, 14)
                                .padding(.bottom, 4)
                        }
                        ForEach(section.pages) { page in
                            SidebarRow(page: page, isSelected: navigation.page == page) {
                                navigation.page = page
                            }
                        }
                    }
                    if sections.isEmpty {
                        Text("No settings match “\(navigation.search)”")
                            .font(.system(size: 12))
                            .foregroundStyle(SettingsStyle.secondary)
                            .padding(12)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 16)
            }
        }
        .background(Color.black.opacity(0.22))
        .overlay(alignment: .trailing) { Rectangle().fill(.white.opacity(0.06)).frame(width: 1) }
    }
}

private struct SidebarRow: View {
    let page: SettingsPage
    let isSelected: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                SettingsIconTile(systemImage: page.systemImage)
                Text(page.title).font(.system(size: 13.5, weight: .medium))
                if let badge = page.badge { SettingsBadge(text: badge) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(.white.opacity(isSelected ? 0.11 : (hover.isHovering ? 0.05 : 0))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
    }
}

// MARK: - Detail

private struct SettingsDetail: View {
    let page: SettingsPage
    let store: AgentStore
    let settings: NotchSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: page.systemImage).font(.system(size: 20, weight: .semibold))
                Text(page.title).font(.system(size: 22, weight: .bold))
            }
            .padding(.horizontal, 28)
            .padding(.top, 48)
            .padding(.bottom, 16)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 10) {
                    switch page {
                    case .general: GeneralPage(settings: settings)
                    case .appearance: AppearancePage(settings: settings)
                    case .motion: MotionPage(settings: settings)
                    case .shortcuts: ShortcutsPage(settings: settings)
                    case .agents: AgentsPage(store: store, settings: settings)
                    case .about: AboutPage(settings: settings)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
            }
            .id(page) // Each page starts at the top.
        }
    }
}
