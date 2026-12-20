import AppKit
import SwiftUI
import NotchyCore

/// Perch's menu bar panel, on the system's glass: what's going on and a way into the notch, the few
/// settings there are, and how to talk to it from anywhere.
struct MenuBarPanel: View {
    let store: AgentStore
    let settings: NotchSettings
    let chat: ChatController
    let openNotch: () -> Void

    static let size = CGSize(width: 340, height: 404)

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(store: store, chat: chat, openNotch: openNotch)
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 4)

            ScrollViewReader { scroller in
                ScrollView(.vertical) {
                    SimpleSettings(settings: settings, store: store, chat: chat) {
                        scroller.scrollTo(SimpleSettings.moreID, anchor: .top)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                         .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))

            PanelFooter(voiceShortcutTaken: chat.voiceShortcutTaken)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Header

/// What's working, in a line, and the way into the notch.
private struct PanelHeader: View {
    let store: AgentStore
    let chat: ChatController
    let openNotch: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Perch").font(.system(size: 15, weight: .bold))
                Text(status)
                    .font(.system(size: 12))
                    .foregroundStyle(SettingsStyle.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action: openNotch) {
                Text("Open Notch")
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(Capsule().fill(.white.opacity(0.92)))
                    .foregroundStyle(.black)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(chat.agent == nil)
        }
    }

    private var status: String {
        guard chat.agent != nil else { return store.hasScanned ? "No coding agent found" : "Looking for coding agents…" }
        switch chat.workingCount {
        case 0: return "Nothing running"
        case 1: return "1 session working"
        case let count: return "\(count) sessions working"
        }
    }
}

// MARK: - Footer

private struct PanelFooter: View {
    let voiceShortcutTaken: Bool

    var body: some View {
        HStack {
            Text(voiceShortcutTaken ? "⌃⌥V is used by another app" : "Press ⌃⌥V anywhere to talk")
                .font(.system(size: 11.5))
                .foregroundStyle(SettingsStyle.secondary)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SettingsStyle.secondary)
                .keyboardShortcut("q")
                .help("Quit Perch \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
        }
        .padding(.horizontal, 18)
        .frame(height: 38)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
    }
}
