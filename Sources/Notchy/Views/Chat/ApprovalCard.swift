import SwiftUI
import NotchyCore

/// An agent asking permission, shown above the input: what it wants to do, why, and the
/// answers its provider supports. Nothing runs until the user chooses.
struct ApprovalCard: View {
    @Environment(\.notchTheme) private var theme
    let request: ApprovalRequest
    let position: Int
    let total: Int
    let chat: ChatController
    let settings: NotchSettings

    private static let amber = Color(red: 1.0, green: 0.76, blue: 0.28)

    private var symbol: String {
        switch request.kind {
        case .command: "terminal"
        case .fileChange: "doc.badge.ellipsis"
        case .tool: "wrench.and.screwdriver"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Self.amber)
                Text(request.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if total > 1 {
                    Text("\(position) of \(total)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.tertiaryText)
                }
            }

            if let detail = request.detail, !detail.isEmpty {
                ScrollView(.vertical, showsIndicators: false) {
                    Text(detail)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(theme.primaryText.opacity(0.85))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 64)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black.opacity(0.35)))
            }

            if let reason = request.reason, !reason.isEmpty {
                Text(reason)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                Text("\(request.provider.displayName) is waiting")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.tertiaryText)
                Spacer(minLength: 8)
                ApprovalButton(title: "Auto-approve", style: .quiet) {
                    // Allows this request and everything after it, until turned off.
                    settings.autoApprove = true
                }
                .help("Allow this and every later request without asking (turn off from the ⚡ button)")
                ApprovalButton(title: "Deny", style: .quiet) {
                    chat.decide(request, .deny(reason: "Denied in Perch."))
                }
                if request.allowsSessionApproval {
                    ApprovalButton(title: "Allow for Session", style: .quiet) {
                        chat.decide(request, .allowForSession)
                    }
                }
                ApprovalButton(title: "Allow", style: .primary) {
                    chat.decide(request, .allow)
                }
                .keyboardShortcut(.return, modifiers: .command)
                .help("Allow (⌘↩)")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Self.amber.opacity(0.35)))
        .animation(.smooth(duration: 0.2), value: request.id)
    }
}

/// A line for approvals or questions waiting in conversations other than the one on screen.
struct OtherSessionApprovals: View {
    @Environment(\.notchTheme) private var theme
    let text: String
    let show: () -> Void

    init(count: Int, show: @escaping () -> Void) {
        text = count == 1 ? "An approval is waiting in another session" : "\(count) approvals are waiting in other sessions"
        self.show = show
    }

    init(questions count: Int, show: @escaping () -> Void) {
        text = count == 1 ? "A question is waiting in another session" : "\(count) questions are waiting in other sessions"
        self.show = show
    }

    var body: some View {
        Button(action: show) {
            HStack(spacing: 8) {
                Circle().fill(Color(red: 1.0, green: 0.76, blue: 0.28)).frame(width: 7, height: 7)
                Text(text)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Text("Show").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.accent)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surface))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ApprovalButton: View {
    enum Style { case primary, quiet }
    @Environment(\.notchTheme) private var theme
    let title: String
    let style: Style
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(style == .primary ? theme.onAccent : theme.primaryText)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(Capsule().fill(style == .primary
                                           ? theme.accent.opacity(hover.isHovering ? 1 : 0.9)
                                           : Color.white.opacity(hover.isHovering ? 0.16 : 0.09)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
    }
}
