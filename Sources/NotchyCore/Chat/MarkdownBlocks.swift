import Foundation

/// The block structure of a markdown reply, enough to render an agent's answer: paragraphs,
/// headings, list items, quotes, tables and fenced code. Inline styling (bold, `code`, links) is left in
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
    case table(Table)
    case rule

    public struct Table: Equatable, Sendable {
        public enum Alignment: Equatable, Sendable { case leading, center, trailing }
        /// One per column; every row has exactly as many cells.
        public let alignments: [Alignment]
        public let header: [String]
        public let rows: [[String]]

        public init(alignments: [Alignment], header: [String], rows: [[String]]) {
            (self.alignments, self.header, self.rows) = (alignments, header, rows)
        }
    }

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
                // A longer fence can hold shorter ones, and code under a list item is set in with it.
                let mark = trimmed.first!, length = trimmed.prefix { $0 == mark }.count
                let language = trimmed.dropFirst(length).trimmingCharacters(in: .whitespaces)
                let inset = line.prefix { $0 == " " }.count
                var code: [String] = []
                var closed = false
                index += 1
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    if candidate.count >= length, candidate.allSatisfy({ $0 == mark }) {
                        closed = true
                        break
                    }
                    code.append(String(lines[index].dropFirst(min(inset, lines[index].prefix { $0 == " " }.count))))
                    index += 1
                }
                blocks.append(.code(language: language.isEmpty ? nil : language,
                                    code: code.joined(separator: "\n"), isClosed: closed))
                index += 1
                continue
            }

            if index + 1 < lines.count, trimmed.contains("|"), let alignments = tableAlignments(lines[index + 1]) {
                let header = cells(trimmed)
                if header.count == alignments.count {
                    flushParagraph()
                    var rows: [[String]] = []
                    index += 2
                    while index < lines.count, lines[index].contains("|"), !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                        let row = cells(lines[index].trimmingCharacters(in: .whitespaces)).prefix(header.count)
                        rows.append(row + Array(repeating: "", count: header.count - row.count))
                        index += 1
                    }
                    blocks.append(.table(Table(alignments: alignments, header: header, rows: rows)))
                    continue
                }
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

    /// The line under a table's header, `| --- | :-: |`, or `nil` if it isn't one.
    private static func tableAlignments(_ line: String) -> [Table.Alignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-"), trimmed.contains("|"), trimmed.allSatisfy({ "|-: \t".contains($0) }) else { return nil }
        var alignments: [Table.Alignment] = []
        for cell in cells(trimmed) {
            guard cell.contains("-"), !cell.contains(" ") else { return nil }
            alignments.append(!cell.hasSuffix(":") ? .leading : cell.hasPrefix(":") ? .center : .trailing)
        }
        return alignments
    }

    /// A row's cells. A pipe inside `code`, or written `\|`, belongs to its cell.
    private static func cells(_ line: String) -> [String] {
        var cells: [String] = [], cell = "", inCode = false, escaped = false
        for character in line {
            if escaped {
                if character != "|" { cell.append("\\") }
                cell.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|", !inCode {
                cells.append(cell)
                cell = ""
            } else {
                if character == "`" { inCode.toggle() }
                cell.append(character)
            }
        }
        if escaped { cell.append("\\") }
        cells.append(cell)
        if line.hasPrefix("|") { cells.removeFirst() }
        if line.hasSuffix("|"), cells.last?.isEmpty == true { cells.removeLast() }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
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
