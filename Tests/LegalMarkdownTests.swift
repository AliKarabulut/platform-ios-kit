import XCTest
@testable import AppHost

/// The legal page's markdown subset (LEGAL-U2): the blocks a published document is drawn from —
/// headings, paragraphs, bulleted and numbered lists — and the inline runs inside them.
final class LegalMarkdownTests: XCTestCase {
    func testBlocksAreHeadingsParagraphsAndLists() {
        let source = """
        # Privacy policy

        We keep what the app needs
        to work.

        ## What we store
        - your saved words
        * your study progress
          and its dates
        1. Sign in
        2) Play

        ####  Not a heading
        """
        XCTAssertEqual(LegalMarkdown.parse(source), [
            .heading(level: 1, text: "Privacy policy"),
            .paragraph("We keep what the app needs to work."),
            .heading(level: 2, text: "What we store"),
            .unorderedList(["your saved words", "your study progress and its dates"]),
            .orderedList(["Sign in", "Play"]),
            .paragraph("####  Not a heading"),
        ])
    }

    func testWindowsLineEndingsAndBlankSourcesAreHandled() {
        XCTAssertEqual(LegalMarkdown.parse("# A\r\n\r\nB\r\nC"), [.heading(level: 1, text: "A"), .paragraph("B C")])
        XCTAssertEqual(LegalMarkdown.parse(""), [])
        XCTAssertEqual(LegalMarkdown.parse("   \n\n"), [])
        // A heading needs its space; a list marker needs its space.
        XCTAssertEqual(LegalMarkdown.parse("#Title\n-dash"), [.paragraph("#Title -dash")])
    }

    func testInlineRunsKeepBoldItalicAndSafeLinksOnly() {
        let runs = LegalMarkdown.parseInline("Read **this**, _that_ and [the terms](https://example.com/terms) or [mail](mailto:a@b.c) but not [this](javascript:alert(1)).")
        XCTAssertEqual(runs.map(\.text), ["Read ", "this", ", ", "that", " and ", "the terms", " or ", "mail", " but not ", "this", ")."])
        XCTAssertTrue(runs[1].isBold)
        XCTAssertTrue(runs[3].isItalic)
        XCTAssertEqual(runs[5].link?.absoluteString, "https://example.com/terms")
        XCTAssertEqual(runs[7].link?.scheme, "mailto")
        XCTAssertNil(runs[9].link, "a script link stays plain text")
        // Snake case inside a word is not italic.
        XCTAssertEqual(LegalMarkdown.parseInline("user_id_value").map(\.text), ["user_id_value"])
    }
}
