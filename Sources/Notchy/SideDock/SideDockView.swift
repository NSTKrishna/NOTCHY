import AppKit
import SwiftUI
import NotchyCore

/// Draws the side dock at the screen's edge in its (transparent) panel: closed, a small black tab with the
/// pet of the agent in use; open, everything around the chat.
struct SideDockRootView: View {
    let model: SideDockModel
    let openSettings: () -> Void

    private var radii: (corner: CGFloat, flare: CGFloat) {
        if model.isOpen { return (26, 18) }
        return model.isHovering || model.pull > 0 ? (15, 10) : (12, 8)
    }

    var body: some View {
        let size = model.shapeSize
        let side = model.geometry.side
        let edge: Alignment = side == .right ? .trailing : .leading
        let silhouette = SideDockSilhouette(size: size, side: side, corner: radii.corner, flare: radii.flare)
        let open = model.geometry.openSize
        let theme = NotchTheme.resolve(agentID: model.chat.agent?.id, settings: model.settings)

        ZStack(alignment: edge) {
            silhouette.fill(.black)

            // Built when it opens (its lists are lazy) and gone once closed, so nothing in it ticks
            // while the dock is put away. Laid out at the open size: the outline only reveals it.
            if model.isOpen {
                SideDockContent(model: model, openSettings: openSettings)
                    .frame(width: open.width, height: open.height)
                    .transition(.sideDockContent(from: side))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
        .clipShape(silhouette)
        // Over the clipped dock rather than in it: the pet can be at work for hours, and a mask as big as
        // the open dock would be composited with every frame of it.
        .overlay(alignment: edge) {
            SideDockTab(model: model)
                // The pet sits nearer the screen's edge, with room before the tab's rounded side.
                .padding(side == .right ? .leading : .trailing, 4)
                .frame(width: model.closedSize.width, height: model.closedSize.height)
                .opacity(model.isOpen ? 0 : 1)
                .animation(NotchMotion.content(opening: !model.isOpen), value: model.isOpen)
                .allowsHitTesting(false)
        }
        // A hairline, so the black tab can be seen over a black window.
        .overlay { silhouette.edge.stroke(Color.white.opacity(model.isOpen ? 0.1 : 0.16), lineWidth: 1) }
        .environment(\.colorScheme, .dark)
        .environment(\.notchTheme, theme)
        .tint(theme.accent)
        .animation(.easeInOut(duration: 0.3), value: model.chat.agent?.id)
    }
}

private extension AnyTransition {
    /// The dock's content follows the outline in from the edge, and fades first as it closes.
    @MainActor static func sideDockContent(from side: SideDockGeometry.Side) -> AnyTransition {
        let arrival: AnyTransition = NotchMotion.isReduced ? .opacity : .opacity.combined(with: .offset(x: side == .right ? 14 : -14))
        return .asymmetric(insertion: arrival.animation(NotchMotion.content(opening: true)),
                           removal: .opacity.animation(NotchMotion.content(opening: false)))
    }
}

// MARK: - Closed

/// The closed tab: the pet of the agent in use, up to whatever the agent is.
private struct SideDockTab: View {
    @Environment(\.notchTheme) private var theme
    let model: SideDockModel

    var body: some View {
        let showsActivity = model.settings.showActivityWhileClosed
        let agent = showsActivity ? model.chat.petAgent : model.chat.agent
        let mood = showsActivity ? agent.map { model.chat.petMood(for: $0.id) } ?? .idle : .idle
        ZStack {
            if let agent {
                AgentPet(agent: agent, mood: mood, size: 25, isAwake: !model.isOpen)
                    .id(agent.id)
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            } else {
                Image(nsImage: MenuBarIcon.image(working: false))
                    .renderingMode(.template)
                    .foregroundStyle(theme.primaryText)
            }
        }
        // Waiting for the user's approval: an amber light over its head.
        .overlay(alignment: .top) {
            if mood == .waiting {
                Circle().fill(theme.activityColor(.waiting)).frame(width: 6, height: 6).offset(y: -9)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: mood)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: agent?.id)
        .accessibilityElement()
        .accessibilityLabel(agent.map { "\($0.definition.name), open the side dock" } ?? "Open the side dock")
    }
}

// MARK: - Open

/// The open dock: the agent, its model and folder on top; chats and folders below.
private struct SideDockContent: View {
    @Environment(\.notchTheme) private var theme
    let model: SideDockModel
    let openSettings: () -> Void

    private var chat: ChatController { model.chat }
    /// Where a new chat works.
    private var folderName: String { ChatList.folderName(chat.projectFolder.path, home: NSHomeDirectory()) }

    var body: some View {
        VStack(spacing: 10) {
            header
            if let agent = chat.agent {
                modelField(agent)
                ZStack(alignment: .top) {
                    VStack(spacing: 8) {
                        SideDockTabs(model: model)
                        if case let .liveSession(id) = model.page {
                            LiveSessionPage(model: model, id: id)
                        } else {
                            DockSearchField(model: model, agent: agent)
                            NotchPageView(model: model, agent: agent)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                    pickerOverlay(agent)
                }
            } else {
                noAgent
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .foregroundStyle(theme.primaryText)
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let agent = chat.agent {
                AgentHeader(agent: agent, mood: chat.petMood(for: agent.id), activity: chat.activityLine(for: agent), canSwitch: chat.availableAgents.count > 1,
                            isOpen: model.picker == .agent) { model.togglePicker(.agent) }
            } else {
                Text("Perch").font(.system(size: 15, weight: .semibold, design: .serif))
            }
            Spacer(minLength: 4)
            let otherSide = model.geometry.side.other
            CircleIconButton(systemImage: otherSide == .left ? "sidebar.left" : "sidebar.right",
                             help: "Move to the \(otherSide.rawValue) side") { model.onSwitchSide?() }
            CircleIconButton(systemImage: "square.and.pencil", help: "New chat in \(folderName)") {
                chat.newConversation()
                model.openChat()
            }
            .disabled(chat.agent == nil)
            CircleIconButton(systemImage: "gearshape", help: "Settings") {
                model.onDismiss?()
                openSettings()
            }
        }
        .frame(height: 36)
    }

    private func modelField(_ agent: DetectedAgent) -> some View {
        SideDockField(systemImage: "cpu", title: chat.modelLabel(for: agent),
                      detail: chat.effort(for: agent).map { AgentModels.effortName($0) + " effort" },
                      isOpen: model.picker == .model) { model.togglePicker(.model) }
            .help("Model and effort, from your next message on")
            .accessibilityLabel("Model: \(chat.modelLabel(for: agent))")
    }

    /// The open picker, over the list (which dims, and closes it when clicked).
    @ViewBuilder
    private func pickerOverlay(_ agent: DetectedAgent) -> some View {
        if let picker = model.picker {
            let width = model.geometry.openSize.width - 28
            ZStack(alignment: .top) {
                Color.black.opacity(0.6)
                    .contentShape(Rectangle())
                    .onTapGesture { model.closePicker() }
                Group {
                    switch picker {
                    case .agent: AgentPickerCard(chat: chat, width: width, close: model.closePicker)
                    case .model: ModelPickerCard(chat: chat, agent: agent, width: width, close: model.closePicker)
                    }
                }
                .id(picker)
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.95, anchor: .top).combined(with: .opacity)
                        .animation(.spring(response: 0.3, dampingFraction: 0.84)),
                    removal: .opacity.animation(.easeOut(duration: 0.12))))
            }
            .transition(.opacity)
        }
    }

    private var noAgent: some View {
        VStack(spacing: 6) {
            Text(chat.hasLookedForAgents ? "No coding agent found" : "Looking for coding agents…").font(.system(size: 13, weight: .semibold))
            if chat.hasLookedForAgents {
                Text("Install Claude Code or Codex, or turn one back on in Settings.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            // An agent's app can be at work without the command-line tool the chat needs.
            WorkingNow(model: model).padding(.top, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The agent in use: its pet, name and what it's doing on this Mac. Opens the agent picker when
/// there's more than one.
private struct AgentHeader: View {
    @Environment(\.notchTheme) private var theme
    let agent: DetectedAgent
    let mood: PetMood
    let activity: String
    let canSwitch: Bool
    let isOpen: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                AgentPet(agent: agent, mood: mood, size: 34, greets: true)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(agent.definition.name).font(.system(size: 14, weight: .semibold))
                        if canSwitch {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(theme.secondaryText.opacity(hover.isHovering || isOpen ? 1 : 0.7))
                                .rotationEffect(.degrees(isOpen ? 180 : 0))
                        }
                    }
                    Text(activity)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)
                }
                .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSwitch)
        .onHover { hover.isHovering = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isOpen)
        .help(canSwitch ? "Switch agent" : agent.definition.name)
    }
}

/// A choice shown as a field (the model, the project folder): its value, and the card it opens.
private struct SideDockField: View {
    @Environment(\.notchTheme) private var theme
    let systemImage: String
    let title: String
    let detail: String?
    let isOpen: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isOpen ? theme.accent : theme.secondaryText)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(theme.secondaryText).lineLimit(1).fixedSize()
                }
                Spacer(minLength: 2)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isOpen ? theme.accent.opacity(0.2) : Color.white.opacity(hover.isHovering ? 0.12 : 0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hover.isHovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isOpen)
    }
}

/// Chats and Folders: what the dock lists.
private struct SideDockTabs: View {
    @Environment(\.notchTheme) private var theme
    let model: SideDockModel

    var body: some View {
        HStack(spacing: 2) {
            tab("Chats", help: "Chats  ⌥A", isSelected: model.page != .folders) { model.show(.chats) }
            tab("Folders", help: "Folders  ⌥B", isSelected: model.page == .folders) { model.show(.folders) }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.06)))
    }

    private func tab(_ title: String, help: String, isSelected: Bool,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isSelected ? theme.primaryText : theme.secondaryText)
                .frame(maxWidth: .infinity, minHeight: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.13) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
