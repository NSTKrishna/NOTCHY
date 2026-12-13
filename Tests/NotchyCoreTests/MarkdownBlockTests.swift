import Testing
@testable import NotchyCore

@Test func paragraphsListsAndCodeAreSeparated() {
    let markdown = """
    Three things stand between you and a calm launch:

    - **Fix the sign-up bug.** Trim the input:
    ```swift
    let email = input.trimmingCharacters(in: .whitespaces)
    ```
    1. Pay invoice #1042.
    2) Ship.
    """
    #expect(MarkdownBlock.parse(markdown) == [
        .paragraph("Three things stand between you and a calm launch:"),
        .listItem(marker: "•", text: "**Fix the sign-up bug.** Trim the input:", indent: 0),
        .code(language: "swift", code: "let email = input.trimmingCharacters(in: .whitespaces)", isClosed: true),
        .listItem(marker: "1.", text: "Pay invoice #1042.", indent: 0),
        .listItem(marker: "2.", text: "Ship.", indent: 0),
    ])
}

@Test func unclosedFenceWhileStreamingIsStillACodeBlock() {
    #expect(MarkdownBlock.parse("Try:\n```\nlet email =") == [
        .paragraph("Try:"),
        .code(language: nil, code: "let email =", isClosed: false),
    ])
}

@Test func headingsQuotesRulesAndNestedItems() {
    #expect(MarkdownBlock.parse("## Plan\n> one\n> two\n---\n  - nested\n- [x] done") == [
        .heading(level: 2, text: "Plan"),
        .quote("one\ntwo"),
        .rule,
        .listItem(marker: "•", text: "nested", indent: 1),
        .listItem(marker: "☑", text: "done", indent: 0),
    ])
}

@Test func softLineBreaksStayInOneParagraph() {
    #expect(MarkdownBlock.parse("one\ntwo\n\nthree") == [.paragraph("one\ntwo"), .paragraph("three")])
}

@Test func hashWithoutSpaceIsNotAHeading() {
    #expect(MarkdownBlock.parse("#1042 is due") == [.paragraph("#1042 is due")])
}
