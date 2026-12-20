import AppKit
import SwiftUI
import NotchyCore

/// Steps taken one after another. While there are many, the latest are in view.
struct StepList: View {
    @Environment(\.notchTheme) private var theme
    let steps: [AgentStep]
    @StateObject private var expanded = ToggleState()

    private static let shown = 5

    var body: some View {
        let hidden = expanded.isOn || steps.count <= Self.shown + 1 ? 0 : steps.count - Self.shown
        VStack(alignment: .leading, spacing: 3) {
            if hidden > 0 {
                Button("\(hidden) earlier steps") { expanded.isOn = true }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.tertiaryText)
                    .padding(.leading, 22)
            }
            ForEach(steps.dropFirst(hidden)) { StepRow(step: $0) }
        }
    }
}

/// One step: what kind, what it did, and how much it changed. One with more to it (a diff, the
/// whole command) opens when clicked.
struct StepRow: View {
    @Environment(\.notchTheme) private var theme
    let step: AgentStep
    @StateObject private var expanded = ToggleState()
    @StateObject private var hover = HoverState()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(NotchMotion.resize) { expanded.isOn.toggle() }
            } label: {
                HStack(spacing: 8) {
                    icon.frame(width: 14, height: 14)
                    Text(step.state == .running ? step.title : step.pastTitle)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(step.state == .running ? theme.primaryText : theme.secondaryText)
                    if !step.edits.isEmpty { ChangeCount(edits: step.edits) }
                    if step.detail != nil {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(theme.tertiaryText)
                            .rotationEffect(.degrees(expanded.isOn ? 90 : 0))
                            .opacity(hover.isHovering || expanded.isOn ? 1 : 0)
                    }
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12))
                .frame(minHeight: 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(step.detail != nil)
            .accessibilityRemoveTraits(step.detail == nil ? .isButton : [])
            .onHover { hover.isHovering = $0 }

            if expanded.isOn { detail.padding(.leading, 22).transition(.opacity) }
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch step.state {
        case .running:
            ActivitySpinner(color: theme.accent, size: 11)
        case .failed:
            Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(DiffLines.red)
                .accessibilityLabel("Failed")
        case .done:
            Image(systemName: symbol).font(.system(size: 10.5, weight: .medium)).foregroundStyle(theme.tertiaryText)
        }
    }

    private var symbol: String {
        switch step.kind {
        case .read: "doc.text"
        case .search: "magnifyingglass"
        case .edit: "pencil"
        case .command: "terminal"
        case .web: "globe"
        case .plan: "checklist"
        case .subagent: "person.2"
        case .other: "wrench.and.screwdriver"
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch step.detail {
        case let .edits(edits)?:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(edits) { edit in
                    if edits.count > 1 { Text(edit.name).font(.system(size: 11.5, weight: .medium)) }
                    DiffLines(edit: edit).modifier(Inset())
                }
            }
        case let .command(command)?:
            Text(CodeColours.styled(command, language: "bash"))
                .font(.system(size: 11.5, design: .monospaced))
                .lineSpacing(3)
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(Inset())
        case nil:
            EmptyView()
        }
    }
}

private struct Inset: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color.white.opacity(0.045))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.09)))
    }
}

/// "+12 −3".
private struct ChangeCount: View {
    let edits: [FileEdit]

    var body: some View {
        let added = edits.reduce(0) { $0 + $1.added }, removed = edits.reduce(0) { $0 + $1.removed }
        HStack(spacing: 5) {
            if added > 0 { Text("+\(added)").foregroundStyle(DiffLines.green) }
            if removed > 0 { Text("−\(removed)").foregroundStyle(DiffLines.red) }
        }
        .font(.system(size: 11, weight: .medium))
        .monospacedDigit()
        .fixedSize()
    }
}

/// The work behind an answer, in one line that opens to all of it in order.
struct WorkSummary: View {
    @Environment(\.notchTheme) private var theme
    let segments: [AgentTurn.Segment]
    @StateObject private var expanded = ToggleState()

    var body: some View {
        let count = segments.reduce(0) { if case let .steps(steps) = $1 { $0 + steps.count } else { $0 } }
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(NotchMotion.resize) { expanded.isOn.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(count == 0 ? "Earlier notes" : "Worked through \(count) step\(count == 1 ? "" : "s")")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .rotationEffect(.degrees(expanded.isOn ? 90 : 0))
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded.isOn {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                        switch segment {
                        case let .text(text): MarkdownText(markdown: text, isStreaming: false).opacity(0.8)
                        case let .steps(steps): StepList(steps: steps)
                        }
                    }
                }
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(Color.white.opacity(0.1)).frame(width: 1) }
                .transition(.opacity)
            }
        }
    }
}

/// The files a turn changed, under its answer. Each opens to its diff; the arrow opens the file.
struct ChangedFiles: View {
    @Environment(\.notchTheme) private var theme
    let files: [FileEdit]
    @StateObject private var expanded = ToggleState()

    private static let shown = 4

    var body: some View {
        let visible = expanded.isOn || files.count <= Self.shown + 1 ? files[...] : files.prefix(Self.shown)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("\(files.count) file\(files.count == 1 ? "" : "s") changed")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                ChangeCount(edits: files)
                Spacer()
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Color.white.opacity(0.05))
            ForEach(visible) { file in
                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
                ChangedFileRow(file: file)
            }
            if visible.count < files.count {
                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
                Button("Show \(files.count - visible.count) more") { withAnimation(NotchMotion.resize) { expanded.isOn = true } }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 28)
            }
        }
        .modifier(Inset())
    }
}

private struct ChangedFileRow: View {
    @Environment(\.notchTheme) private var theme
    let file: FileEdit
    @StateObject private var expanded = ToggleState()
    @StateObject private var hover = HoverState()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(NotchMotion.resize) { expanded.isOn.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(theme.tertiaryText)
                            .rotationEffect(.degrees(expanded.isOn ? 90 : 0))
                        Text(file.name).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        ChangeCount(edits: [file])
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(file.path)
                Button { FileOpener.open(file.path) } label: {
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(hover.isHovering ? 1 : 0.5)
                .help("Open \(file.name)")
                .accessibilityLabel("Open \(file.name)")
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            if expanded.isOn { DiffLines(edit: file).transition(.opacity) }
        }
        .background(Color.white.opacity(hover.isHovering ? 0.04 : 0))
        .onHover { hover.isHovering = $0 }
    }
}

/// Opens files an agent mentions: in VS Code if it's here, otherwise shown in the Finder. Never with
/// whatever app claims them, since for a script that would be running it.
@MainActor
enum FileOpener {
    static func open(_ path: String) {
        let file = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: file.path) else { return NSSound.beep() }
        if let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") {
            NSWorkspace.shared.open([file], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }

    /// Links in a reply: web pages in the browser, files (often given from the project's folder, with
    /// a line after a # or :) in the editor, and nothing else.
    static func links(in folder: String?) -> OpenURLAction {
        OpenURLAction { url in
            if let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) { return .systemAction }
            guard url.scheme == nil || url.isFileURL else { return .discarded }
            var path = url.path(percentEncoded: false)
            if let line = path.range(of: #":\d+([:-]\d+)?$"#, options: .regularExpression) { path.removeSubrange(line) }
            guard !path.isEmpty else { return .discarded }
            if !path.hasPrefix("/") {
                guard let folder else { return .discarded }
                path = (folder as NSString).appendingPathComponent(path)
            }
            open(path)
            return .handled
        }
    }
}
