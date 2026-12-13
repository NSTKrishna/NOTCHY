import Foundation

/// The block structure of a markdown reply, enough to render an agent's answer: paragraphs,
/// headings, list items, quotes and fenced code. Inline styling (bold, `code`, links) is left in
/// the text for the renderer.
///
/// It copes with text that is still streaming in: an unclosed code fence becomes a code block
/// that runs to the end.
public enum MarkdownBlock: Equatable, Sendable {
    case paragraph(String)
    case heading(level: Int, text: String)
    /// `marker` is "•" for bullets, or "1." etc. for numbered items. `indent` counts levels.
    case listItem(marker: String, text: String, indent: Int)
    case quote(String)
    case code(language: String?, code: String, isClosed: Bool)
    case rule

    public static func parse(_ markdown: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")

        func flushParagraph() {
            let text = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { blocks.append(.paragraph(text)) }
            paragraph = []
        }

        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                let fence = String(trimmed.prefix(3))
                let language = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                var closed = false
                index += 1
                while index < lines.count {
                    if lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                        closed = true
                        break
                    }
                    code.append(lines[index])
                    index += 1
                }
                blocks.append(.code(language: language.isEmpty ? nil : language,
                                    code: code.joined(separator: "\n"), isClosed: closed))
                index += 1
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
            } else if let heading = headingLevel(trimmed) {
                flushParagraph()
                blocks.append(.heading(level: heading, text: trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)))
            } else if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                blocks.append(.rule)
            } else if let item = listItem(line) {
                flushParagraph()
                blocks.append(item)
            } else if trimmed.hasPrefix(">") {
                flushParagraph()
                let text = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
                if case let .quote(previous)? = blocks.last {
                    blocks[blocks.count - 1] = .quote(previous + "\n" + text)
                } else {
                    blocks.append(.quote(text))
                }
            } else if case let .listItem(marker, text, indent)? = blocks.last, paragraph.isEmpty,
                      line.hasPrefix("  ") {
                // A wrapped continuation of the previous list item.
                blocks[blocks.count - 1] = .listItem(marker: marker, text: text + " " + trimmed, indent: indent)
            } else {
                paragraph.append(trimmed)
            }
            index += 1
        }
        flushParagraph()
        return blocks
    }

    private static func headingLevel(_ line: String) -> Int? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return hashes
    }

    private static func listItem(_ line: String) -> MarkdownBlock? {
        let leading = line.prefix { $0 == " " || $0 == "\t" }
        let indent = leading.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } / 2
        let rest = line.dropFirst(leading.count)
        for bullet in ["- ", "* ", "+ "] where rest.hasPrefix(bullet) {
            var text = String(rest.dropFirst(2))
            // Task lists: "- [ ] item" / "- [x] item".
            if text.hasPrefix("[ ] ") { return .listItem(marker: "☐", text: String(text.dropFirst(4)), indent: indent) }
            if text.hasPrefix("[x] ") || text.hasPrefix("[X] ") {
                text = String(text.dropFirst(4))
                return .listItem(marker: "☑", text: text, indent: indent)
            }
            return .listItem(marker: "•", text: text, indent: indent)
        }
        let digits = rest.prefix { $0.isNumber }
        if !digits.isEmpty, digits.count <= 3 {
            let after = rest.dropFirst(digits.count)
            if after.hasPrefix(". ") || after.hasPrefix(") ") {
                return .listItem(marker: digits + ".", text: String(after.dropFirst(2)), indent: indent)
            }
        }
        return nil
    }
}
