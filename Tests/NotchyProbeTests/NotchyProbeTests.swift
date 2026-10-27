import CoreGraphics
import Testing
@testable import NotchyProbe

@Suite struct ChromeSiteTests {
    @Test(arguments: [
        ("https://chatgpt.com/c/123", ChromeSite.chatgpt),
        ("chatgpt.com/c/123", .chatgpt),
        ("https://chat.openai.com/", .chatgpt),
        ("https://claude.ai/chat/abc", .claude),
        ("claude.ai/new", .claude),
        ("https://claude.ai.evil.com/", .other),
        ("https://notclaude.ai/", .other),
        ("https://example.com/claude.ai", .other),
        ("file:///tmp/fixture.html", .other),
    ])
    func classifiesHosts(url: String, expected: ChromeSite) {
        #expect(ChromeSite.classify(url: url) == expected)
    }

    @Test func missingURLIsUnknown() {
        #expect(ChromeSite.classify(url: nil) == .unknown)
        #expect(ChromeSite.classify(url: "  ") == .unknown)
    }

    @Test func recognisesChromeChannels() {
        #expect(ChromeWindowDetector.isChrome(bundleIdentifier: "com.google.Chrome"))
        #expect(ChromeWindowDetector.isChrome(bundleIdentifier: "com.google.Chrome.canary"))
        #expect(!ChromeWindowDetector.isChrome(bundleIdentifier: "com.apple.Safari"))
        #expect(!ChromeWindowDetector.isChrome(bundleIdentifier: nil))
    }
}

@Suite struct TextNormalizerTests {
    @Test func emptySelectionIsNil() {
        #expect(TextNormalizer.normalize(nil) == nil)
        #expect(TextNormalizer.normalize("") == nil)
        #expect(TextNormalizer.normalize(" \n\t\u{00A0}") == nil)
    }

    @Test func normalisesWhitespace() {
        let raw = "  First\u{00A0}line   \r\nsecond\r\n\r\n\r\n\nthird\u{200B}  \n"
        #expect(TextNormalizer.normalize(raw) == "First line\nsecond\n\nthird")
    }

    @Test func objectReplacementBecomesLineBreak() {
        #expect(TextNormalizer.normalize("model￼￼￼ChatGPT said: ￼ ok") == "model\nChatGPT said:\nok")
    }

    @Test func preservesCodeIndentation() {
        #expect(TextNormalizer.normalize("func a() {\n    return 1\n}") == "func a() {\n    return 1\n}")
    }
}

@Suite struct SpanAssemblerTests {
    let viewport = CGRect(x: 0, y: 100, width: 800, height: 600)

    func run(_ text: String, block: Int, y: CGFloat = 200, role: String = "AXStaticText", landmark: String? = "AXLandmarkMain") -> TextRun {
        TextRun(text: text, role: role, blockID: block, frame: CGRect(x: 10, y: y, width: 100, height: 20), landmark: landmark)
    }

    @Test func mergesInlineRunsOfOneParagraph() {
        let spans = SpanAssembler.assemble(
            [run("Read the ", block: 1), run("docs", block: 1), run(" first.", block: 1), run("Next paragraph.", block: 2)],
            viewport: viewport
        )
        #expect(spans.map(\.text) == ["Read the docs first.", "Next paragraph."])
        #expect(spans.map(\.id) == ["ax-0", "ax-1"])
        #expect(spans.map(\.order) == [0, 1])
        #expect(spans.allSatisfy { $0.method == .windowAccessibility })
    }

    @Test func doesNotMergeTextFieldsIntoParagraphs() {
        let spans = SpanAssembler.assemble(
            [run("Label", block: 1), run("typed", block: 1, role: "AXTextArea")], viewport: viewport
        )
        #expect(spans.count == 2)
    }

    @Test func marksOffscreenSpans() {
        let spans = SpanAssembler.assemble(
            [run("visible", block: 1, y: 300), run("below the fold", block: 2, y: 2_000)], viewport: viewport
        )
        #expect(spans.map(\.isOnScreen) == [true, false])
    }

    @Test func dropsWhitespaceOnlyGroups() {
        let spans = SpanAssembler.assemble([run("  ", block: 1), run("text", block: 2)], viewport: viewport)
        #expect(spans.map(\.text) == ["text"])
        #expect(spans.first?.id == "ax-0")
    }

    @Test func treatsChromeStyleGroupsAndLinksAsInline() {
        #expect(AccessibilityProbe.isInline(role: "AXGroup", subrole: "AXStrongStyleGroup"))
        #expect(AccessibilityProbe.isInline(role: "AXGroup", subrole: "AXCodeStyleGroup"))
        #expect(AccessibilityProbe.isInline(role: "AXLink", subrole: nil))
        #expect(!AccessibilityProbe.isInline(role: "AXGroup", subrole: nil))
        #expect(!AccessibilityProbe.isInline(role: "AXGroup", subrole: "AXDocumentArticle"))
    }

    @Test func breaksLinesBetweenBlockStyledLinks() {
        // Sidebar links rendered one per line, with no whitespace between them.
        let spans = SpanAssembler.assemble(
            [run("Offset accounts", block: 1, y: 200), run("Swift question", block: 1, y: 230)],
            viewport: viewport
        )
        #expect(spans.map(\.text) == ["Offset accounts\nSwift question"])
    }

    @Test func joinsTextWrappedAtWhitespace() {
        let spans = SpanAssembler.assemble(
            [run("See the ", block: 1, y: 200), run("fact sheet", block: 1, y: 230)], viewport: viewport
        )
        #expect(spans.map(\.text) == ["See the fact sheet"])
    }

    @Test func clampedScrolledOutFramesAreOffscreen() {
        // Chrome reports nodes scrolled out of an inner scroller as 1-pt slivers at its edge.
        let clamped = TextRun(
            text: "hidden", role: "AXStaticText", blockID: 1,
            frame: CGRect(x: 10, y: 121, width: 120, height: 1), landmark: nil
        )
        let spans = SpanAssembler.assemble([clamped, run("shown", block: 2)], viewport: viewport)
        #expect(spans.map(\.isOnScreen) == [false, true])
    }

    @Test func redactionKeepsProvenance() {
        let span = SpanAssembler.assemble([run("secret words", block: 1)], viewport: viewport)[0].redacted
        #expect(span.text == "[12 chars redacted]")
        #expect(span.landmark == "AXLandmarkMain")
        #expect(span.boundingBox != nil)
    }
}

@Suite struct SelectionMapperTests {
    func spans(_ texts: [String]) -> [SourceSpan] {
        texts.enumerated().map { index, text in
            SourceSpan(
                id: "ax-\(index)", text: text, method: .windowAccessibility, order: index,
                role: "AXStaticText", landmark: nil, boundingBox: nil, isOnScreen: true
            )
        }
    }

    // Shaped like Chrome's serialisation of a multi-message ChatGPT selection.
    let page = [
        "Recent chats", "You said:", "RAG is like base model", "ChatGPT said:",
        "Not exactly — let me clarify carefully.", "A base LLM is trained on general knowledge.",
        "Knowledge is fixed at training time.", "Ask anything",
        // Unselected remainder of the page, so a partial selection is not most of it.
        "You said:", "What is RAG in detail, and where would I initialise it in my project?",
        "ChatGPT said:", "Retrieval-augmented generation looks up relevant documents before the model answers.",
    ]

    @Test func restoresBlockBoundariesAndBullets() {
        let selection = "You said:RAG is like base model￼￼￼ChatGPT said:Not exactly — let me clarify carefully.• A base LLM is trained on general knowledge.• Knowledge is fixed at training time."
        let mapping = SelectionMapper.map(selection: selection, spans: spans(page))
        #expect(mapping.text == """
            You said:
            RAG is like base model
            ChatGPT said:
            Not exactly — let me clarify carefully.
            • A base LLM is trained on general knowledge.
            • Knowledge is fixed at training time.
            """)
        #expect(mapping.spanIDs == ["ax-1", "ax-2", "ax-3", "ax-4", "ax-5", "ax-6"])
        #expect(mapping.coverage > 0.95)
        #expect(!mapping.coversWholePage)
    }

    @Test func keepsPartialFirstAndLastBlocks() {
        let selection = "is like base model￼ChatGPT said:Not exactly — let me clarify carefully.• A base LLM"
        let mapping = SelectionMapper.map(selection: selection, spans: spans(page))
        #expect(mapping.text == "is like base model\nChatGPT said:\nNot exactly — let me clarify carefully.\n• A base LLM")
        #expect(mapping.spanIDs == ["ax-3", "ax-4"])
    }

    @Test func singleBlockSelectionIsUnchanged() {
        let mapping = SelectionMapper.map(selection: "Not exactly — let me clarify carefully.", spans: spans(page))
        #expect(mapping.text == "Not exactly — let me clarify carefully.")
        #expect(mapping.spanIDs == ["ax-4"])
    }

    @Test func partialSingleBlockFallsBackToSelection() {
        let mapping = SelectionMapper.map(selection: "clarify carefully", spans: spans(page))
        #expect(mapping.text == "clarify carefully")
        #expect(mapping.spanIDs.isEmpty)
        #expect(mapping.coverage == 0)
    }

    @Test func shortSpanCannotJumpAhead() {
        // "You said:" appears later in the selection but before it nothing anchors, so the
        // match must start from the long span, not skip forward on the short one.
        let mapping = SelectionMapper.map(
            selection: "Knowledge is fixed at training time.You said:", spans: spans(["You said:", "Knowledge is fixed at training time."])
        )
        #expect(mapping.spanIDs == ["ax-1"])
        #expect(mapping.text == "Knowledge is fixed at training time.\nYou said:")
    }

    @Test func ignoresCoincidentalEarlierSpan() {
        // A table cell earlier on the page ("Extra repayments") also occurs inside the selected
        // paragraph; anchoring on it would lose the paragraph. Seen on the fixture page.
        let paragraph = "The offset wins on flexibility. Extra repayments, by contrast, cost nothing."
        let mapping = SelectionMapper.map(selection: paragraph, spans: spans(["Extra repayments", paragraph]))
        #expect(mapping.text == paragraph)
        #expect(mapping.spanIDs == ["ax-1"])
    }

    @Test func flagsSelectAll() {
        let selection = page.joined()
        let mapping = SelectionMapper.map(selection: selection, spans: spans(page))
        #expect(mapping.coversWholePage)
        #expect(mapping.text == page.joined(separator: "\n"))
    }
}

@Suite struct LocalModelTests {
    @Test func everyStatusHasGuidance() {
        let statuses: [LocalModelReport.Status] = [
            .available, .deviceNotEligible, .appleIntelligenceNotEnabled, .modelNotReady, .unknownUnavailable,
        ]
        #expect(statuses.allSatisfy { !LocalModelAvailability.guidance(for: $0).isEmpty })
    }

    @Test func reportIsConsistent() {
        let report = LocalModelAvailability.check()
        #expect(report.canRun == (report.status == .available))
    }
}
