import AppKit
import SwiftUI
import NotchyCore

/// The closed notch while an agent works, here or anywhere on this Mac: compact, at the notch's
/// own height. The agent's pet sits on the left of the camera housing, acting out what it's
/// doing; on the right, a loader and one word for what it's doing ("Thinking", "Running", "Needs you"), then "Done" for a moment.
struct NotchPreviewView: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel

    private var chat: ChatController { model.chat }

    var body: some View {
        if let preview = chat.closedPreview {
            let activity = NotchActivity.from(preview.turn)
            // Colours follow the working agent's theme, whichever agent the notch talks to.
            let agentTheme = NotchTheme.resolve(agentID: preview.agent?.id ?? chat.agent?.id, settings: model.settings)
            let color = agentTheme.activityColor(activity.kind)
            HStack(spacing: 0) {
                HStack(spacing: 5) {
                    if let agent = preview.agent ?? chat.agent {
                        AgentPet(agent: agent, mood: PetMood(activity.kind), size: 24, isAwake: !model.isOpen)
                            .id(agent.id)
                            .transition(.opacity.combined(with: .scale(scale: 0.7)))
                    }
                    // Several sessions at work, here and elsewhere: how many.
                    if chat.workingCount > 1 {
                        Text("\(chat.workingCount)")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(theme.primaryText)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 14, minHeight: 14)
                            .background(Capsule().fill(.white.opacity(0.16)))
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Color.clear.frame(width: model.geometry.closedSize.width) // Camera housing.

                CompactStatus(activity: activity, color: color, isWorking: preview.turn.phase.isActive)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, NotchViewModel.Layout.compactWingPadding)
            .frame(height: model.geometry.closedSize.height)
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: chat.workingCount)
        }
    }
}

/// The right wing: a loader while the agent works (a mark once it's done) and one word. A new
/// state cross-fades in place. The open notch's header shows the same one.
struct CompactStatus: View {
    let activity: NotchActivity
    let color: Color
    let isWorking: Bool

    var body: some View {
        HStack(spacing: 6) {
            Group {
                if isWorking {
                    ActivitySpinner(color: color, size: NotchViewModel.Layout.compactSpinner)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(color)
                        .frame(width: NotchViewModel.Layout.compactSpinner, height: NotchViewModel.Layout.compactSpinner)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            Text(activity.state)
                .font(.system(size: NotchViewModel.Layout.compactTextSize, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .fixedSize()
                .id(activity.state)
                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.1)),
                                        removal: .opacity.animation(.easeIn(duration: 0.1))))
        }
        .animation(.easeInOut(duration: 0.4), value: color)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isWorking)
    }

    private var symbol: String {
        switch activity.kind {
        case .success: "checkmark.circle.fill"
        case .failed: "exclamationmark.circle.fill"
        case .stopped: "stop.circle.fill"
        case .limited: "hourglass.circle.fill"
        case .waiting: "hand.raised.circle.fill"
        default: "circle.fill"
        }
    }
}
