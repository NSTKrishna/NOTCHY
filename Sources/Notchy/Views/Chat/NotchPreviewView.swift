import AppKit
import SwiftUI
import NotchyCore

/// The closed notch while the agent works, or once it has replied.
///
/// Beside the camera housing: the agent's logo on the left wing; the status, a flickering pixel
/// grid and a shimmering label ("Thinking", "Failed"), on the right. Underneath, the detail line:
/// what is happening right now ("Read Package.swift · 4 files", "> swift build · 12s"). Colours
/// come from the agent's theme for that kind of work.
struct NotchPreviewView: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel
    @StateObject private var clock = StepClock()

    private var chat: ChatController { model.chat }

    var body: some View {
        if let preview = chat.closedPreview {
            let turn = preview.turn
            // Ticks once a second so a running command's time stays current.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                // A session elsewhere says in its log when the step began; NOTCHY's own are timed here.
                let started = preview.stepStarted ?? turn.currentStep.map { clock.start(of: $0.id, at: context.date) }
                let activity = NotchActivity.from(turn, stepStarted: started, now: context.date)
                let color = theme.activityColor(activity.kind)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        HStack(spacing: 4) {
                            if let agent = preview.agent ?? chat.agent {
                                AgentIcon(agent: agent, size: 16)
                                    .id(agent.id)
                                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                            }
                            // A session elsewhere: which project it's working in.
                            if let project = preview.project {
                                Text(project)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(theme.secondaryText)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .layoutPriority(-1)
                                    .transition(.opacity)
                            }
                            // Several sessions at work, here and elsewhere: say how many.
                            if chat.workingCount > 1 {
                                Text("\(chat.workingCount)")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(theme.primaryText)
                                    .padding(.horizontal, 5)
                                    .frame(height: 15)
                                    .background(Capsule().fill(.white.opacity(0.14)))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Color.clear.frame(width: model.geometry.closedSize.width) // Camera housing.

                        ActivityStatus(activity: activity, color: color)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .padding(.horizontal, NotchViewModel.Layout.activityWingPadding)
                    .frame(height: model.geometry.closedSize.height)

                    ActivityDetail(activity: activity)
                        .frame(height: NotchViewModel.Layout.activityHeight - 4)
                        .padding(.horizontal, NotchViewModel.Layout.activityLinePadding)
                }
                .animation(.easeInOut(duration: 0.6), value: color)
            }
        }
    }
}

/// Remembers when each step was first seen, for its running time.
private final class StepClock: ObservableObject {
    private var starts: [String: Date] = [:]

    func start(of stepID: String, at now: Date) -> Date {
        if let start = starts[stepID] { return start }
        starts[stepID] = now
        return now
    }
}

/// The right wing: pixel grid and label. A new status fades out, then the next fades in.
private struct ActivityStatus: View {
    let activity: NotchActivity
    let color: Color

    var body: some View {
        HStack(spacing: 7) {
            PixelGrid(color: color, size: 12)
            ShimmerLabel(text: activity.label, color: color, size: 12.5)
                .fixedSize()
        }
        .id(activity.label)
        .transition(.asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.18)),
            removal: .opacity.animation(.easeIn(duration: 0.14))
        ))
    }
}

/// The line under the camera: what's happening right now, with a dimmer count or running time.
private struct ActivityDetail: View {
    @Environment(\.notchTheme) private var theme
    let activity: NotchActivity

    var body: some View {
        let meta = Text(activity.meta.map { "  \($0)" } ?? "").foregroundStyle(theme.secondaryText.opacity(0.6))
        Text("\(activity.detail)\(meta)")
            .font(.system(size: 12.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(theme.secondaryText)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: .infinity)
            .id(activity.kind)
            .transition(.asymmetric(
                insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.18)),
                removal: .opacity.animation(.easeIn(duration: 0.14))
            ))
    }
}
