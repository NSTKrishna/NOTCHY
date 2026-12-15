import AppKit
import SwiftUI
import NotchyCore

// MARK: - Header chips

/// A rounded chip in the notch's header ("Opus 5.5 · High ⌄", "📁 NOTCHY ⌄"). Same height and
/// centre line as the round buttons on the right, so the header reads as one row.
struct HeaderChip: View {
    @Environment(\.notchTheme) private var theme
    var systemImage: String?
    let title: String
    var detail: String?
    let isOpen: Bool
    var maxTitleWidth: CGFloat = 120
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                }
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.primaryText.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: maxTitleWidth, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                if let detail {
                    Text(detail)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                        .fixedSize()
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(isOpen ? theme.accent.opacity(0.22)
                                       : Color.white.opacity(hover.isHovering ? 0.12 : 0.07)))
            .overlay(Capsule().strokeBorder(isOpen ? theme.accent.opacity(0.5) : Color.white.opacity(0.06)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hover.isHovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isOpen)
    }
}

// MARK: - Picker card

/// The card a header chip opens: dark, themed, anchored under the header inside the notch.
struct PickerCard<Content: View>: View {
    @Environment(\.notchTheme) private var theme
    let width: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            content()
        }
        .padding(6)
        .frame(width: width, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surface))
        .overlay(GrainOverlay(opacity: 0.05).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
    }
}

struct PickerSectionTitle: View {
    @Environment(\.notchTheme) private var theme
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(theme.tertiaryText)
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }
}

/// One choice in a picker card: an optional icon, a title with a dimmer line under it, and a check
/// when it's the current choice.
struct PickerRow: View {
    @Environment(\.notchTheme) private var theme
    var systemImage: String?
    /// Drawn in place of `systemImage`, such as an agent's logo.
    var leading: AnyView?
    let title: String
    var subtitle: String?
    /// A dot before the subtitle, such as green for "running".
    var subtitleDot: Color?
    /// A keyboard shortcut shown on the right, such as "⌥A".
    var shortcut: String?
    var isSelected = false
    var accent = false
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let leading {
                    leading.frame(width: 22, height: 22)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(accent || isSelected ? theme.accent : theme.secondaryText)
                        .frame(width: 16)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(accent ? theme.accent : theme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let subtitle {
                        HStack(spacing: 5) {
                            if let subtitleDot {
                                Circle().fill(subtitleDot).frame(width: 6, height: 6)
                            }
                            Text(subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(theme.tertiaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                Spacer(minLength: 8)
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 6)
                        .frame(height: 19)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.07)))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
                }
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.accent)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, subtitle == nil ? 7 : 6)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hover.isHovering ? theme.accent.opacity(0.14) : (isSelected ? Color.white.opacity(0.05) : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
    }
}

// MARK: - More

/// The ⋯ menu: pages, the project folder, Settings and Quit, as a card like the other pickers.
struct MoreMenuCard: View {
    let model: NotchViewModel
    let openSettings: () -> Void

    private var chat: ChatController { model.chat }

    var body: some View {
        let hasAgent = chat.agent != nil
        PickerCard(width: 250) {
            PickerRow(systemImage: "clock.arrow.circlepath", title: "History", shortcut: "⌥A",
                      isSelected: { if case .history = model.page { true } else { false } }()) {
                model.toggle(.history(folder: nil))
            }
            .disabled(!hasAgent)
            .opacity(hasAgent ? 1 : 0.4)
            PickerRow(systemImage: "folder", title: "Folders", shortcut: "⌥B", isSelected: model.page == .folders) {
                model.toggle(.folders)
            }
            .disabled(!hasAgent)
            .opacity(hasAgent ? 1 : 0.4)
            PickerRow(systemImage: "dot.radiowaves.left.and.right", title: "Live Sessions", shortcut: "⌥L",
                      isSelected: model.page.isLive) {
                model.toggle(.live)
            }
            PickerRow(systemImage: model.settings.autoApprove ? "bolt.shield.fill" : "bolt.shield",
                      title: "Auto-approve",
                      subtitle: model.settings.autoApprove ? "On: agents run tools without asking" : "Off: agents ask first",
                      isSelected: model.settings.autoApprove) {
                model.settings.autoApprove.toggle()
            }
            MenuDivider()
            PickerRow(systemImage: "folder.badge.plus", title: "Choose Project Folder…",
                      subtitle: ExecutableSearchPath.abbreviatingHome(chat.projectFolder.path, home: NSHomeDirectory())) {
                model.closeDropdown()
                chat.chooseProjectFolder()
            }
            PickerRow(systemImage: "gearshape", title: "Settings…") {
                model.closeDropdown()
                openSettings()
            }
            MenuDivider()
            PickerRow(systemImage: "power", title: "Quit NOTCHY") { NSApp.terminate(nil) }
        }
    }
}

private struct MenuDivider: View {
    var body: some View {
        Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 4)
    }
}

// MARK: - Agent

/// Which agent the notch talks to: "Automatic" follows the one in use; picking one sticks.
struct AgentPickerCard: View {
    @Environment(\.notchTheme) private var theme
    let chat: ChatController
    let close: () -> Void

    var body: some View {
        let following = chat.pickedAgentID == nil
        PickerCard(width: 286) {
            PickerSectionTitle(title: "Agent")
            PickerRow(leading: AnyView(AutomaticBadge()),
                      title: "Automatic",
                      subtitle: following
                        ? "Following \(chat.agent?.definition.name ?? "the agent you use")"
                        : "Follows the agent you're using",
                      isSelected: following) {
                chat.switchAgent(to: nil)
                close()
            }
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 4)
            ForEach(chat.availableAgents) { option in
                let running = chat.isRunning(option)
                PickerRow(leading: AnyView(AgentIcon(agent: option, size: 22)),
                          title: option.definition.name,
                          subtitle: chat.activityLine(for: option),
                          subtitleDot: running ? Color.green : Color.white.opacity(0.25),
                          isSelected: chat.pickedAgentID == option.id) {
                    chat.switchAgent(to: option)
                    close()
                }
            }
        }
    }
}

/// The "Automatic" choice's mark, the same size as an agent's logo.
private struct AutomaticBadge: View {
    @Environment(\.notchTheme) private var theme

    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(theme.accent.opacity(0.2))
            .overlay(Image(systemName: "sparkles")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.accent))
    }
}

// MARK: - Model

/// Model and effort for the agent in use. Choosing a model closes the card; effort can be tuned
/// in place.
struct ModelPickerCard: View {
    @Environment(\.notchTheme) private var theme
    let chat: ChatController
    let agent: DetectedAgent
    let close: () -> Void

    var body: some View {
        let menu = chat.modelMenu(for: agent)
        let chosen = chat.model(for: agent)
        PickerCard(width: 288) {
            PickerSectionTitle(title: "Model")
            PickerRow(title: "Default",
                      subtitle: menu.name(of: menu.defaultModelID).map { "\(agent.definition.name)'s default · \($0)" }
                        ?? "\(agent.definition.name)'s own choice",
                      isSelected: chosen == nil) {
                chat.setModel(nil, for: agent)
                close()
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(menu.options) { option in
                        PickerRow(title: option.name, isSelected: chosen == option.id) {
                            chat.setModel(option.id, for: agent)
                            close()
                        }
                    }
                }
            }
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)

            let efforts = menu.efforts(for: chosen)
            if !efforts.isEmpty {
                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 4)
                PickerSectionTitle(title: "Effort")
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    EffortPill(title: "Auto", isSelected: chat.effort(for: agent) == nil) { chat.setEffort(nil, for: agent) }
                    ForEach(efforts, id: \.self) { effort in
                        EffortPill(title: AgentModels.effortName(effort), isSelected: chat.effort(for: agent) == effort) {
                            chat.setEffort(effort, for: agent)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
        }
    }
}

private struct EffortPill: View {
    @Environment(\.notchTheme) private var theme
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isSelected ? theme.onAccent : theme.primaryText.opacity(0.85))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(isSelected ? theme.accent : Color.white.opacity(hover.isHovering ? 0.14 : 0.08)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isSelected)
    }
}

// MARK: - Folder

/// The folder the agent works in: the current one, recent ones, and a way to choose another.
struct FolderPickerCard: View {
    @Environment(\.notchTheme) private var theme
    let chat: ChatController
    let close: () -> Void

    private var folders: [URL] {
        var seen = Set<String>()
        return ([chat.projectFolder] + chat.recentFolders).filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    var body: some View {
        PickerCard(width: 330) {
            PickerSectionTitle(title: "Project folder")
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(folders, id: \.self) { folder in
                        let isCurrent = folder.standardizedFileURL == chat.projectFolder.standardizedFileURL
                        PickerRow(systemImage: isCurrent ? "folder.fill" : "folder",
                                  title: folder.lastPathComponent,
                                  subtitle: ExecutableSearchPath.abbreviatingHome(folder.deletingLastPathComponent().path,
                                                                                  home: NSHomeDirectory()),
                                  isSelected: isCurrent) {
                            if !isCurrent { chat.setProjectFolder(folder) }
                            close()
                        }
                    }
                }
            }
            .frame(maxHeight: 220)
            .fixedSize(horizontal: false, vertical: true)

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 4)
            PickerRow(systemImage: "plus.circle", title: "Choose Folder…", accent: true) {
                close()
                chat.chooseProjectFolder()
            }
            PickerRow(systemImage: "arrow.up.forward.app", title: "Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([chat.projectFolder])
                close()
            }
        }
    }
}
