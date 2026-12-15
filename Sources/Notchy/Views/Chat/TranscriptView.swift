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
        let turns = conversation.turns
        let shown = showsEarlier.isOn ? turns[...] : turns.suffix(Self.recentTurns)
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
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
                                 isLast: turn.id == conversation.turns.last?.id,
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
            .onChange(of: scrollKey) { proxy.scrollTo(Self.bottom, anchor: .bottom) }
            .onAppear { proxy.scrollTo(Self.bottom, anchor: .bottom) }
        }
        // Fade content out under the header rather than cutting it off.
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05),
                                     .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom))
    }

    private static let bottom = "bottom"

    /// Changes whenever the latest reply grows.
    private var scrollKey: String {
        let last = conversation.turns.last
        return "\(conversation.turns.count)-\(last?.text.count ?? 0)-\(last?.steps.count ?? 0)-\(String(describing: last?.phase))"
    }
}

private struct TurnView: View {
    @Environment(\.notchTheme) private var theme
    let turn: AgentTurn
    let isLast: Bool
    let agentName: String
    let regenerate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The user's message, on the right.
            VStack(alignment: .trailing, spacing: 6) {
                if !turn.attachments.isEmpty {
                    FlowLayout(alignment: .trailing) {
                        ForEach(turn.attachments, id: \.self) { path in
                            AttachmentTile(url: URL(fileURLWithPath: path), side: 40)
                        }
                    }
                }
                Text(turn.prompt)
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(theme.raised))
                    .overlay(GrainOverlay(opacity: 0.05).clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous)))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 60)

            // The agent's answer.
            VStack(alignment: .leading, spacing: 8) {
                if !turn.steps.isEmpty {
                    StepsView(turn: turn)
                }
                if turn.phase == .thinking, turn.currentStep == nil {
                    ThinkingLine(text: "Thinking…")
                }
                if !turn.text.isEmpty {
                    MarkdownText(markdown: turn.text, isStreaming: turn.phase == .streaming)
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
                        if !turn.text.isEmpty { CopyButton { turn.text } }
                        if isLast { SmallActionButton(title: "Regenerate", systemImage: "arrow.clockwise", action: regenerate) }
                        Spacer()
                        Text(modelName(turn.model) ?? agentName)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.tertiaryText)
                    }
                    .padding(.top, 2)
                }
            }
        }
    }
}

/// While working: each step with its state. Afterwards: folded under "Thought process".
private struct StepsView: View {
    @Environment(\.notchTheme) private var theme
    let turn: AgentTurn
    @StateObject private var expanded = ToggleState()

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if turn.phase.isActive {
                ForEach(turn.steps) { StepRow(step: $0) }
            } else {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) { expanded.isOn.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(expanded.isOn ? 90 : 0))
                        Text("Thought process")
                        Text("· \(turn.steps.count) step\(turn.steps.count == 1 ? "" : "s")")
                            .foregroundStyle(theme.tertiaryText)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryText)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if expanded.isOn {
                    ForEach(turn.steps) { StepRow(step: $0) }
                        .padding(.leading, 14)
                }
            }
        }
    }
}

struct StepRow: View {
    @Environment(\.notchTheme) private var theme
    let step: AgentStep

    var body: some View {
        HStack(spacing: 6) {
            Group {
                switch step.state {
                case .running: ProgressView().controlSize(.mini).scaleEffect(0.8)
                case .done: Image(systemName: "checkmark").foregroundStyle(theme.accent)
                case .failed: Image(systemName: "xmark").foregroundStyle(.orange)
                }
            }
            .font(.system(size: 9, weight: .bold))
            .frame(width: 12, height: 12)
            Text(step.title)
                .lineLimit(1)
                .truncationMode(.middle)
                .modifier(Shimmer(active: step.state == .running))
        }
        .font(.system(size: 12))
        .foregroundStyle(theme.secondaryText)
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

/// A light band sweeping across text, to show it's live.
struct Shimmer: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.overlay {
                TimelineView(.animation(minimumInterval: 1 / 24)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                    LinearGradient(stops: [.init(color: .clear, location: 0),
                                           .init(color: .white.opacity(0.75), location: 0.5),
                                           .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: 60)
                        .offset(x: -60 + (t * 260))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .mask(content)
                .allowsHitTesting(false)
            }
        } else {
            content
        }
    }
}

// MARK: - Markdown

/// An agent's reply: block structure from `MarkdownBlock`, inline styling from AttributedString.
struct MarkdownText: View {
    @Environment(\.notchTheme) private var theme
    let markdown: String
    let isStreaming: Bool

    /// Finished replies parsed once: their text no longer changes, but their view is redrawn
    /// whenever anything around it does.
    @MainActor private static var parsed: [String: [MarkdownBlock]] = [:]

    @MainActor private static func blocks(_ markdown: String, isStreaming: Bool) -> [MarkdownBlock] {
        if isStreaming { return MarkdownBlock.parse(markdown) }
        if let blocks = parsed[markdown] { return blocks }
        let blocks = MarkdownBlock.parse(markdown)
        if parsed.count > 120 { parsed.removeAll(keepingCapacity: true) }
        parsed[markdown] = blocks
        return blocks
    }

    var body: some View {
        let blocks = Self.blocks(markdown, isStreaming: isStreaming)
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                blockView(block, isLast: index == blocks.count - 1)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock, isLast: Bool) -> some View {
        let cursor = isStreaming && isLast
        switch block {
        case let .paragraph(text):
            inline(text, cursor: cursor).font(.system(size: 13, design: theme.proseDesign)).lineSpacing(2)
        case let .heading(level, text):
            inline(text, cursor: cursor)
                .font(.system(size: level <= 2 ? 15 : 13, weight: .semibold, design: theme.proseDesign))
                .padding(.top, 2)
        case let .listItem(marker, text, indent):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(marker).foregroundStyle(theme.secondaryText)
                inline(text, cursor: cursor).lineSpacing(2)
            }
            .font(.system(size: 13, design: theme.proseDesign))
            .padding(.leading, CGFloat(indent) * 14 + 2)
        case let .quote(text):
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1).fill(.white.opacity(0.25)).frame(width: 2)
                inline(text, cursor: cursor).font(.system(size: 13)).foregroundStyle(theme.secondaryText)
            }
            .fixedSize(horizontal: false, vertical: true)
        case let .code(language, code, _):
            CodeBlock(language: language, code: code, cursor: cursor)
        case .rule:
            Rectangle().fill(theme.hairline).frame(height: 1)
        }
    }

    private func inline(_ text: String, cursor: Bool) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                              failurePolicy: .returnPartiallyParsedIfPossible)
        let styled = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        let body = Text(styled)
        return cursor ? Text("\(body)\(Text(" ▍").foregroundStyle(theme.accent))") : body
    }
}

private struct CodeBlock: View {
    @Environment(\.notchTheme) private var theme
    let language: String?
    let code: String
    let cursor: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language ?? "code")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
                Spacer()
                CopyButton { code }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 6)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code + (cursor ? " ▍" : ""))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(theme.primaryText)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.hairline))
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
