import AppKit
import SwiftUI
import NotchyCore

/// An agent's reply, set for reading: block structure from `MarkdownBlock`, inline styling from
/// AttributedString, and code coloured by `CodeHighlighter`.
struct MarkdownText: View {
    @Environment(\.notchTheme) private var theme
    let markdown: String
    let isStreaming: Bool

    static let size: CGFloat = 13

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
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                blockView(block, cursor: isStreaming && index == blocks.count - 1)
                    .padding(.top, index == 0 ? 0 : Self.gap(blocks[index - 1], block))
            }
        }
        .foregroundStyle(theme.primaryText)
        .tint(theme.accent)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Room above a block. A heading stands off from what came before and sits close to what it
    /// introduces; list items keep together.
    private static func gap(_ previous: MarkdownBlock, _ block: MarkdownBlock) -> CGFloat {
        switch (previous, block) {
        case (.heading, .heading): 8
        case (.heading, _): 6
        case (_, .heading): 18
        case (.listItem, .listItem): 5
        case (.paragraph, .listItem): 7
        case (_, .code), (.code, _), (_, .table), (.table, _), (_, .rule), (.rule, _): 11
        default: 10
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock, cursor: Bool) -> some View {
        switch block {
        case let .paragraph(text):
            inline(text, cursor: cursor).font(prose()).lineSpacing(3.5)
        case let .heading(level, text):
            inline(text, cursor: cursor)
                .font(prose(level == 1 ? 17 : level == 2 ? 15 : Self.size, .semibold))
                .accessibilityAddTraits(.isHeader)
        case let .listItem(marker, text, indent):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                ListMarker(marker: marker)
                inline(text, cursor: cursor).lineSpacing(3.5)
            }
            .font(prose())
            .padding(.leading, CGFloat(indent) * 18)
        case let .quote(text):
            inline(text, cursor: cursor)
                .font(prose())
                .lineSpacing(3.5)
                .foregroundStyle(theme.secondaryText)
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    Capsule().fill(theme.accent.opacity(0.6)).frame(width: 2.5)
                }
        case let .code(language, code, _):
            CodeBlock(language: language, code: code, cursor: cursor)
        case let .table(table):
            TableView(table: table)
        case .rule:
            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
        }
    }

    private func prose(_ size: CGFloat = size, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: theme.proseDesign)
    }

    private func inline(_ text: String, cursor: Bool) -> Text {
        let body = Text(InlineMarkdown.styled(text))
        return cursor ? Text("\(body)\(Text(" ▍").foregroundStyle(theme.accent))") : body
    }
}

/// Bold, italics, links and `code` within a line.
@MainActor
enum InlineMarkdown {
    private static var cache: [String: AttributedString] = [:]

    static func styled(_ text: String) -> AttributedString {
        if let styled = cache[text] { return styled }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                              failurePolicy: .returnPartiallyParsedIfPossible)
        var styled = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        for run in styled.runs {
            if run.inlinePresentationIntent?.contains(.code) == true {
                // Its own face and a light behind it, so a name in code can't be mistaken for prose.
                styled[run.range].font = .system(size: MarkdownText.size - 1, weight: .medium, design: .monospaced)
                styled[run.range].backgroundColor = .white.opacity(0.11)
            }
            if run.link != nil { styled[run.range].underlineStyle = .single }
        }
        if cache.count > 600 { cache.removeAll(keepingCapacity: true) }
        cache[text] = styled
        return styled
    }
}

private struct ListMarker: View {
    @Environment(\.notchTheme) private var theme
    let marker: String

    var body: some View {
        switch marker {
        case "•":
            Text("•").fontWeight(.heavy).foregroundStyle(theme.accent).frame(width: 10)
        case "☐", "☑":
            Image(systemName: marker == "☑" ? "checkmark.square.fill" : "square")
                .font(.system(size: 12))
                .foregroundStyle(marker == "☑" ? theme.accent : theme.tertiaryText)
                .accessibilityLabel(marker == "☑" ? "Done" : "To do")
        default:
            Text(marker).monospacedDigit().foregroundStyle(theme.secondaryText).frame(minWidth: 16, alignment: .trailing)
        }
    }
}

// MARK: - Table

private struct TableView: View {
    @Environment(\.notchTheme) private var theme
    let table: MarkdownBlock.Table

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 0, verticalSpacing: 0) {
            row(table.header, isHeader: true)
                .background(Color.white.opacity(0.06))
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, cells in
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                row(cells, isHeader: false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
    }

    private func row(_ cells: [String], isHeader: Bool) -> some View {
        GridRow {
            ForEach(Array(cells.enumerated()), id: \.offset) { column, cell in
                Text(InlineMarkdown.styled(cell))
                    .font(.system(size: 12, weight: isHeader ? .semibold : .regular))
                    .lineSpacing(2)
                    .foregroundStyle(isHeader ? theme.secondaryText : theme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: alignment(column))
            }
        }
    }

    private func alignment(_ column: Int) -> Alignment {
        switch table.alignments[column] {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

// MARK: - Code

/// Code in a reply: what it's written in, a copy button, and colours. A long one shows its start.
private struct CodeBlock: View {
    @Environment(\.notchTheme) private var theme
    let language: String?
    let code: String
    let cursor: Bool
    @StateObject private var expanded = ToggleState()

    private static let shownLines = 18

    var body: some View {
        let lines = code.split(separator: "\n", omittingEmptySubsequences: false)
        // While it's being written the end is what matters, so nothing is folded yet.
        let isLong = lines.count > Self.shownLines + 4 && !cursor
        let shown = isLong && !expanded.isOn ? lines.prefix(Self.shownLines).joined(separator: "\n") : code
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(CodeHighlighter.displayName(language) ?? "Text")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                Spacer()
                CopyButton { code }
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Color.white.opacity(0.05))

            if language?.lowercased() == "diff" || language?.lowercased() == "patch" {
                DiffLines(edit: FileEdit(path: "", diff: shown))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(CodeColours.styled(shown + (cursor ? " ▍" : ""), language: language))
                        .font(.system(size: 12, design: .monospaced))
                        .lineSpacing(3.5)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                }
            }
            if isLong {
                Button {
                    withAnimation(NotchMotion.resize) { expanded.isOn.toggle() }
                } label: {
                    Text(expanded.isOn ? "Show less" : "Show all \(lines.count) lines")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(Color.white.opacity(0.04))
            }
        }
        .background(Color.white.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
    }
}

@MainActor
enum CodeColours {
    private static var cache: [String: AttributedString] = [:]

    static func styled(_ code: String, language: String?) -> AttributedString {
        let key = (language ?? "") + "|" + code
        if let styled = cache[key] { return styled }
        var styled = AttributedString()
        for token in CodeHighlighter.tokens(code, language: language) {
            var part = AttributedString(token.text)
            part.foregroundColor = colour(token.kind)
            styled += part
        }
        if cache.count > 80 { cache.removeAll(keepingCapacity: true) }
        cache[key] = styled
        return styled
    }

    /// Soft on black, and far enough apart to tell at a glance.
    private static func colour(_ kind: CodeHighlighter.Kind) -> Color {
        switch kind {
        case .plain: Color(red: 0.88, green: 0.89, blue: 0.91)
        case .comment: Color(red: 0.52, green: 0.55, blue: 0.60)
        case .string: Color(red: 0.66, green: 0.84, blue: 0.56)
        case .number: Color(red: 0.95, green: 0.72, blue: 0.48)
        case .keyword: Color(red: 0.84, green: 0.60, blue: 0.94)
        case .type: Color(red: 0.95, green: 0.82, blue: 0.52)
        case .call: Color(red: 0.50, green: 0.75, blue: 0.98)
        case .property: Color(red: 0.50, green: 0.82, blue: 0.84)
        }
    }
}

// MARK: - Changes

/// A change line by line: what went in green, what came out red.
struct DiffLines: View {
    @Environment(\.notchTheme) private var theme
    let edit: FileEdit

    static let green = Color(red: 0.42, green: 0.82, blue: 0.50)
    static let red = Color(red: 0.97, green: 0.47, blue: 0.44)

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(edit.lines.enumerated()), id: \.offset) { _, line in
                    row(line)
                }
                if edit.isCut {
                    Text("More not shown")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.tertiaryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                }
            }
            .padding(.vertical, 6)
            .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in width }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func row(_ line: FileEdit.Line) -> some View {
        let colour: Color? = line.kind == .added ? Self.green : line.kind == .removed ? Self.red : nil
        if line.kind == .gap {
            Text("⋯").foregroundStyle(theme.tertiaryText).padding(.horizontal, 12)
        } else {
            HStack(spacing: 8) {
                Text(line.kind == .added ? "+" : line.kind == .removed ? "−" : " ")
                    .foregroundStyle(colour ?? theme.tertiaryText)
                Text(line.text.isEmpty ? " " : line.text)
                    .foregroundStyle(colour == nil ? theme.secondaryText : theme.primaryText)
                    .fixedSize()
            }
            .font(.system(size: 11.5, design: .monospaced))
            .padding(.horizontal, 12)
            .padding(.vertical, 1.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colour?.opacity(0.13) ?? .clear)
        }
    }
}
