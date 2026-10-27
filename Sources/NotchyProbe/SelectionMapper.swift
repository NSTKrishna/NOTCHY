import Foundation

/// A selection re-expressed in terms of window-text spans.
public struct SelectionMapping: Codable, Sendable {
    /// One block per line: matched span texts, plus any selected text no span accounts for.
    public let text: String
    /// Spans that lie wholly inside the selection, in reading order.
    public let spanIDs: [String]
    /// Fraction of the selection's non-whitespace characters accounted for by matched spans.
    public let coverage: Double
    /// The selection contains most of the page, e.g. after ⌘A. Treat it like "no selection".
    public let coversWholePage: Bool
}

/// Chrome serialises a selection that spans several blocks as one run of text: no breaks
/// between paragraphs, list items or messages, and U+FFFC wherever an embedded element sits.
/// Window-text spans keep those boundaries, so the selection is mapped back onto them.
public enum SelectionMapper {
    /// How far past the previous match the next span may start. Allows for selected text that
    /// no span carries (list markers, button labels) without letting a short span jump ahead.
    static let maxGap = 300
    /// The first match anchors everything after it, so it must be long enough not to collide.
    static let minAnchorLength = 12
    static let maxAnchorCandidates = 8

    public static func map(selection: String, spans: [SourceSpan]) -> SelectionMapping {
        // Compare in a compact form without whitespace or U+FFFC, which the two sources disagree
        // on, and remember where each compact unit came from.
        let original = selection as NSString
        var compactUnits: [unichar] = []
        var originalOffset: [Int] = []
        for offset in 0..<original.length {
            let unit = original.character(at: offset)
            if !isIgnorable(unit) {
                compactUnits.append(unit)
                originalOffset.append(offset)
            }
        }
        let compact = NSString(characters: compactUnits, length: compactUnits.count)

        let needles = spans.map { compactForm($0.text) }

        // A long span can also occur inside the selection by coincidence (a table cell quoted
        // in a later paragraph), so try the first few anchors and keep the best alignment.
        var anchors: [(index: Int, start: Int)] = []
        for (index, needle) in needles.enumerated() where needle.length >= minAnchorLength {
            let found = compact.range(of: needle as String, options: .literal)
            if found.location != NSNotFound { anchors.append((index, found.location)) }
            if anchors.count == maxAnchorCandidates { break }
        }
        var matches: [Match] = []
        var bestCovered = 0
        for anchor in anchors {
            let candidate = align(spans, needles, in: compact, anchor: anchor)
            let covered = candidate.reduce(0) { $0 + ($1.end - $1.start) }
            if covered > bestCovered { matches = candidate; bestCovered = covered }
            if Double(covered) >= 0.98 * Double(compact.length) { break }
        }

        let fallback = TextNormalizer.normalize(selection) ?? ""
        guard !matches.isEmpty else {
            return SelectionMapping(text: fallback, spanIDs: [], coverage: 0, coversWholePage: false)
        }

        // Rebuild: selected text between matches is kept as its own lines, except tiny
        // fragments such as list bullets, which are prefixed to the following block.
        func originalText(fromCompact start: Int, to end: Int) -> String? {
            guard start < end else { return nil }
            let lower = start == 0 ? 0 : originalOffset[start - 1] + 1
            let upper = end == compact.length ? original.length : originalOffset[end]
            guard lower < upper else { return nil }
            return TextNormalizer.normalize(original.substring(with: NSRange(location: lower, length: upper - lower)))
        }

        var lines: [String] = []
        var pendingPrefix: String?
        var previousEnd = 0
        for match in matches {
            if let gap = originalText(fromCompact: previousEnd, to: match.start) {
                if gap.count <= 2 { pendingPrefix = gap } else { lines.append(gap) }
            }
            lines.append([pendingPrefix, match.span.text].compactMap { $0 }.joined(separator: " "))
            pendingPrefix = nil
            previousEnd = match.end
        }
        if let tail = originalText(fromCompact: previousEnd, to: compact.length) { lines.append(tail) }

        let matchedUnits = matches.reduce(0) { $0 + ($1.end - $1.start) }
        let pageUnits = needles.reduce(0) { $0 + $1.length }
        return SelectionMapping(
            text: lines.joined(separator: "\n"),
            spanIDs: matches.map(\.span.id),
            coverage: compact.length == 0 ? 0 : Double(matchedUnits) / Double(compact.length),
            coversWholePage: Double(compact.length) >= 0.8 * Double(pageUnits)
        )
    }

    typealias Match = (span: SourceSpan, start: Int, end: Int)

    /// Greedy alignment from one anchor: following spans must start within `maxGap` of the
    /// previous match; spans before the anchor are claimed only while directly adjacent.
    static func align(
        _ spans: [SourceSpan], _ needles: [NSString], in compact: NSString, anchor: (index: Int, start: Int)
    ) -> [Match] {
        var matches: [Match] = [(spans[anchor.index], anchor.start, anchor.start + needles[anchor.index].length)]
        var cursor = matches[0].end
        for index in spans.indices.dropFirst(anchor.index + 1) {
            let needle = needles[index]
            guard needle.length > 0 else { continue }
            let searchEnd = min(compact.length, cursor + maxGap + needle.length)
            guard searchEnd - cursor >= needle.length else { continue }
            let found = compact.range(
                of: needle as String, options: .literal, range: NSRange(location: cursor, length: searchEnd - cursor)
            )
            guard found.location != NSNotFound else { continue }
            matches.append((spans[index], found.location, found.location + found.length))
            cursor = found.location + found.length
        }

        // Short spans just before the anchor (speaker labels like "You said:") cannot anchor on
        // their own; claim them backwards while they sit directly against the first match.
        var head = anchor.start
        for index in spans.indices.prefix(anchor.index).reversed() {
            let needle = needles[index]
            guard needle.length > 0 else { continue }
            guard head >= needle.length,
                  compact.substring(with: NSRange(location: head - needle.length, length: needle.length)) == needle as String
            else { break }
            head -= needle.length
            matches.insert((spans[index], head, head + needle.length), at: 0)
        }
        return matches
    }

    static func compactForm(_ text: String) -> NSString {
        let source = text as NSString
        var units: [unichar] = []
        for offset in 0..<source.length {
            let unit = source.character(at: offset)
            if !isIgnorable(unit) { units.append(unit) }
        }
        return NSString(characters: units, length: units.count)
    }

    /// Whitespace and U+FFFC. Every such character is a single UTF-16 unit; surrogate halves
    /// are never ignorable, so emoji survive intact.
    static func isIgnorable(_ unit: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return scalar == "\u{FFFC}" || CharacterSet.whitespacesAndNewlines.contains(scalar)
    }
}
