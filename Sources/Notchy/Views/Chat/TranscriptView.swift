import SwiftUI
import NotchyCore

/// The conversation, scrolled to the latest reply as it streams.
struct TranscriptView: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel
    let conversation: ChatController.Conversation
    @StateObject private var showsEarlier = ToggleState()

    /// The notch is a glance: it lays out the latest few turns, not a whole long session (which
    /// made every open and every streamed word slow). Earlier turns are one click away.
    private static let recentTurns = 6

    var body: some View {
        let turns = Self.turns(of: conversation, live: model.isOpen ? model.chat.currentOutsideSession?.turn : nil)
        let shown = showsEarlier.isOn ? turns[...] : turns.suffix(Self.recentTurns)
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    if shown.count < turns.count {
                        Button {
                            showsEarlier.isOn = true
                        } label: {
                            Label("Show \(turns.count - shown.count) earlier", systemImage: "arrow.up")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(theme.secondaryText)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(Capsule().fill(Color.white.opacity(0.07)))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                    ForEach(shown) { turn in
                        TurnView(turn: turn,
                                 isLast: turn.id == turns.last?.id,
                                 agentName: conversation.agentName,
                                 regenerate: { model.chat.regenerate() })
                    }
                }
                .padding(.vertical, 2)
                // Scroll target at the very end, without adding a gap of its own.
                .background(alignment: .bottom) { Color.clear.frame(height: 1).id(Self.bottom) }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    withAnimation(NotchMotion.resize) { model.transcriptHeight = height }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: Self.scrollKey(turns)) { proxy.scrollTo(Self.bottom, anchor: .bottom) }
            .onAppear { proxy.scrollTo(Self.bottom, anchor: .bottom) }
        }
        .environment(\.openURL, FileOpener.links(in: conversation.workingDirectory.path))
        // Fade content out under the header rather than cutting it off.
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05),
                                     .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom))
    }

    private static let bottom = "bottom"

    /// The conversation, with what its session is doing elsewhere right now: the same turn as the
    /// last one read from its log, further along, or a new one.
    private static func turns(of conversation: ChatController.Conversation, live: AgentTurn?) -> [AgentTurn] {
        guard let live else { return conversation.turns }
        guard let last = conversation.turns.last, !last.phase.isActive, isSame(last.prompt, live.prompt) else {
            return conversation.turns + [live]
        }
        return conversation.turns.dropLast() + [live]
    }

    /// Agents note long prompts cut short, on one line.
    private static func isSame(_ one: String, _ other: String) -> Bool {
        func start(_ text: String) -> String { String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(60)) }
        return start(one) == start(other)
    }

    /// Changes whenever the latest reply grows.
    private static func scrollKey(_ turns: [AgentTurn]) -> String {
        let last = turns.last
        return "\(turns.count)-\(last?.text.count ?? 0)-\(last?.steps.count ?? 0)-\(String(describing: last?.phase))"
    }
}

private struct TurnView: View {
    @Environment(\.notchTheme) private var theme
    let turn: AgentTurn
    let isLast: Bool
    let agentName: String
    let regenerate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // The user's message, on the right.
            VStack(alignment: .trailing, spacing: 6) {
                if !turn.attachments.isEmpty {
                    FlowLayout(alignment: .trailing) {
                        ForEach(turn.attachments, id: \.self) { path in
                            AttachmentTile(url: URL(fileURLWithPath: path), side: 40)
                        }
                    }
                }
                if !turn.prompt.isEmpty { PromptBubble(text: turn.prompt) }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 60)

            // The agent's answer.
            let parts = turn.parts
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    switch part {
                    case let .text(text):
                        MarkdownText(markdown: text, isStreaming: turn.phase == .streaming && index == parts.count - 1)
                    case let .steps(steps):
                        StepList(steps: steps)
                    case let .work(segments):
                        WorkSummary(segments: segments)
                    }
                }
                if turn.phase == .thinking, turn.currentStep == nil {
                    ThinkingLine(text: "Thinking…")
                }
                if !turn.phase.isActive, !turn.changes.isEmpty {
                    ChangedFiles(files: turn.changes)
                }
                switch turn.phase {
                case let .failed(message):
                    Label {
                        Text(message).textSelection(.enabled)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryText)
                case .stopped:
                    Text("Stopped").font(.system(size: 12)).foregroundStyle(theme.tertiaryText)
                default:
                    EmptyView()
                }
                if turn.phase == .done || (turn.phase == .stopped && !turn.text.isEmpty) {
                    HStack(spacing: 14) {
                        if !turn.text.isEmpty { CopyButton { turn.answer } }
                        if isLast { SmallActionButton(title: "Regenerate", systemImage: "arrow.clockwise", action: regenerate) }
                        Spacer()
                        Text(modelName(turn.model) ?? agentName)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.tertiaryText)
                    }
                }
            }
        }
    }
}

/// What the user asked, on the right. A long one shows its start.
private struct PromptBubble: View {
    @Environment(\.notchTheme) private var theme
    let text: String
    @StateObject private var expanded = ToggleState()

    private static let lines = 6

    var body: some View {
        let isLong = text.count > 420 || text.count(where: \.isNewline) >= Self.lines
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.system(size: 13))
                .lineSpacing(2.5)
                .lineLimit(isLong && !expanded.isOn ? Self.lines : nil)
                .textSelection(.enabled)
            if isLong {
                Button(expanded.isOn ? "Show less" : "Show more") { expanded.isOn.toggle() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(theme.raised))
    }
}

/// The activity indicator's pixel grid and shimmering label, small, for "Thinking…" in the chat.
struct ThinkingLine: View {
    @Environment(\.notchTheme) private var theme
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            PixelGrid(color: theme.activityColor(.thinking), size: 11)
            ShimmerLabel(text: text, color: theme.activityColor(.thinking), size: 12.5)
        }
    }
}

/// "claude-opus-5-5" → "Opus 5.5", "claude-sonnet-4-5-20250929" → "Sonnet 4.5".
func modelName(_ id: String?) -> String? {
    guard let id, !id.isEmpty else { return nil }
    guard id.hasPrefix("claude-") else { return id }
    let parts = id.dropFirst("claude-".count).split(separator: "-").map(String.init).filter { $0.count < 8 }
    guard let family = parts.first else { return id }
    let version: String = parts.dropFirst().joined(separator: ".")
    let name: String = family.prefix(1).uppercased() + family.dropFirst()
    return version.isEmpty ? name : name + " " + version
}
