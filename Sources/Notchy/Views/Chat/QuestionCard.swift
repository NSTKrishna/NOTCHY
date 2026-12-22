import SwiftUI
import NotchyCore

/// An agent's question, shown above the input: what it asks, the answers it suggests, and a way
/// to skip. Anything typed (or said) into the input below is sent as the answer instead.
struct QuestionCard: View {
    @Environment(\.notchTheme) private var theme
    let question: UserQuestion
    let chat: ChatController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "questionmark.bubble")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accent)
                ScrollView(.vertical, showsIndicators: false) {
                    Text(question.question)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 84)
                .fixedSize(horizontal: false, vertical: true)
            }

            if !question.options.isEmpty {
                VStack(spacing: 5) {
                    ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
                        QuestionOption(number: index + 1, title: option) { chat.answer(question, option) }
                    }
                }
            }

            HStack(spacing: 8) {
                Text(question.options.isEmpty ? "Type your answer below" : "Pick one, or type your own answer below")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.tertiaryText)
                Spacer(minLength: 8)
                ApprovalButton(title: "Skip", style: .quiet) { chat.skip(question) }
                    .help("Don't answer: the agent carries on with its best judgement")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(theme.accent.opacity(0.35)))
        .animation(.smooth(duration: 0.2), value: question.id)
    }
}

/// One suggested answer: a full-width row, so a long one still reads.
private struct QuestionOption: View {
    @Environment(\.notchTheme) private var theme
    let number: Int
    let title: String
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(number)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(hover.isHovering ? 0.16 : 0.08)))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
    }
}
