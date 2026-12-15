// The built-in help (Help/ at the top of the repo, Contents/Resources/Help in the app): reading its contents page,
// splitting a page into the blocks the Help window draws, and the check that every page, link and picture is there.
import XCTest
@testable import MyNotesCore

final class HelpBookTests: XCTestCase {
    /// The repo's own Help folder, found from this file.
    static let helpFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Help", isDirectory: true)

    private var dirs: [URL] = []
    override func tearDown() { dirs.forEach { try? FileManager.default.removeItem(at: $0) }; dirs = [] }

    /// A scratch Help folder holding these files (`"pictures/a.png"` makes a picture file).
    private func folder(_ files: [String: String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-help-\(UUID().uuidString)", isDirectory: true)
        dirs.append(dir)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("pictures"), withIntermediateDirectories: true)
        for (name, text) in files { try text.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        return dir
    }

    // MARK: - the real pages

    func testTheRealHelpPagesAreSound() throws {
        let book = try HelpBook.load(Self.helpFolder)
        XCTAssertEqual(book.problems(), [])
        XCTAssertFalse(book.topics.isEmpty)
        // the app opens these by name
        for id in ["the-window", "keys"] { XCTAssertNotNil(book.topic(id), "Help/index.md does not list \(id)") }
    }

    // MARK: - blocks

    func testBlocksOfEveryKindTheSisterAppKnows() {
        let text = """
        # Title

        A paragraph
        on two lines.

        ## Steps
        1. First
        2. Second,
           continued
           - a dash under it
        3. Third

        - one
        - two
        lazily continued

        After the list.

        > A note
        > on two lines.

        ```
        swift build
          indented
        ```
        ### Small
        """
        XCTAssertEqual(HelpMarkdown.blocks(text), [
            .heading(level: 1, text: "Title"),
            .paragraph("A paragraph on two lines."),
            .heading(level: 2, text: "Steps"),
            .numbered(start: 1, items: [.init(level: 0, text: "First"), .init(level: 0, text: "Second, continued"), .init(level: 1, text: "a dash under it"), .init(level: 0, text: "Third")]),
            .bullets([.init(level: 0, text: "one"), .init(level: 0, text: "two lazily continued")]),
            .paragraph("After the list."),
            .note("A note on two lines."),
            .code("swift build\n  indented"),
            .heading(level: 3, text: "Small"),
        ])
    }

    func testATable() {
        let text = """
        | Key | Does |
        |---|---|
        | ⌘N | A new note |
        | ⌘F | Find in **this** note |
        """
        XCTAssertEqual(HelpMarkdown.blocks(text), [
            .table(header: ["Key", "Does"], rows: [["⌘N", "A new note"], ["⌘F", "Find in **this** note"]]),
        ])
    }

    func testATablesRaggedRowsAreEvenedOut() {
        let text = """
        | A | B | C |
        | :--- | :---: | ---: |
        | 1 |
        | 1 | 2 | 3 | 4 | 5 |
        | 1 | 2
        """
        XCTAssertEqual(HelpMarkdown.blocks(text), [
            .table(header: ["A", "B", "C"], rows: [["1", "", ""], ["1", "2", "3"], ["1", "2", ""]]),
        ])
    }

    func testAnEscapedBarIsARealBarInACell() {
        let text = "| Key | Does |\n| --- | --- |\n| ⌘\\| | Centre \\| a line |\n"
        XCTAssertEqual(HelpMarkdown.blocks(text), [.table(header: ["Key", "Does"], rows: [["⌘|", "Centre | a line"]])])
    }

    func testATableStraightAfterAParagraphAndBeforeOne() {
        let text = "Words before.\n| A | B |\n|---|---|\n| 1 | 2 |\nWords after.\n"
        XCTAssertEqual(HelpMarkdown.blocks(text), [
            .paragraph("Words before."),
            .table(header: ["A", "B"], rows: [["1", "2"]]),
            .paragraph("Words after."),
        ])
    }

    func testABarLineWithoutASeparatorIsNotATable() {
        XCTAssertEqual(HelpMarkdown.blocks("| not a table |\nmore words"), [.paragraph("| not a table | more words")])
        // a table with only its header row
        XCTAssertEqual(HelpMarkdown.blocks("| A | B |\n|---|---|"), [.table(header: ["A", "B"], rows: [])])
    }

    func testWindowsLineEndsAreReadLikeAnyOther() {
        let text = "# Title\r\n\r\nWords\r\non two lines.\r\n\r\n| A | B |\r\n|---|---|\r\n| 1 | 2 |\r\n\r\n![A picture](pictures/a.png)\r\n"
        XCTAssertEqual(HelpMarkdown.blocks(text), [
            .heading(level: 1, text: "Title"),
            .paragraph("Words on two lines."),
            .table(header: ["A", "B"], rows: [["1", "2"]]),
            .picture(file: "a.png", caption: "A picture"),
        ])
    }

    func testAPicture() {
        XCTAssertEqual(HelpMarkdown.blocks("Before.\n\n![The main window, with **notes**](pictures/the-window.png)\n\nAfter."), [
            .paragraph("Before."),
            .picture(file: "the-window.png", caption: "The main window, with **notes**"),
            .paragraph("After."),
        ])
        // straight under a paragraph's line, it is still a picture of its own
        XCTAssertEqual(HelpMarkdown.blocks("Before.\n![Cap](pictures/a.png)"), [.paragraph("Before."), .picture(file: "a.png", caption: "Cap")])
        // with no words
        XCTAssertEqual(HelpMarkdown.blocks("![](pictures/a.png)"), [.picture(file: "a.png", caption: "")])
        // in the middle of a line it is not a picture block (problems() reports it)
        XCTAssertEqual(HelpMarkdown.blocks("See ![Cap](pictures/a.png) here."), [.paragraph("See ![Cap](pictures/a.png) here.")])
    }

    func testAPictureBetweenListItemsEndsTheList() {
        XCTAssertEqual(HelpMarkdown.blocks("- one\n![Cap](pictures/a.png)\n- two"), [
            .bullets([.init(level: 0, text: "one")]),
            .picture(file: "a.png", caption: "Cap"),
            .bullets([.init(level: 0, text: "two")]),
        ])
        // a numbered list goes on counting from the number written
        XCTAssertEqual(HelpMarkdown.blocks("1. one\n2. two\n\n   ![Cap](pictures/a.png)\n\n3. three"), [
            .numbered(start: 1, items: [.init(level: 0, text: "one"), .init(level: 0, text: "two")]),
            .picture(file: "a.png", caption: "Cap"),
            .numbered(start: 3, items: [.init(level: 0, text: "three")]),
        ])
    }

    func testAFenceKeepsBarsAndPicturesAsTheyAre() {
        XCTAssertEqual(HelpMarkdown.blocks("```\n| A | B |\n|---|---|\n![x](pictures/a.png)\n```"), [.code("| A | B |\n|---|---|\n![x](pictures/a.png)")])
    }

    // MARK: - the contents page

    func testTheContentsPage() throws {
        let book = try HelpBook.read(index: """
        # My Notes Help

        These pages are also what the Help window shows. A paragraph like this one is for GitHub only.

        ## Getting started

        - [The window](the-window.md)
        - [Keys](keys.md)

        Words under a group are left alone.

        ## More
        * [Page three](page-3.md)
        """, folder: URL(fileURLWithPath: "/nowhere"))
        XCTAssertEqual(book.groups.map(\.title), ["Getting started", "More"])
        XCTAssertEqual(book.topics.map(\.id), ["the-window", "keys", "page-3"])
        XCTAssertEqual(book.topics.map(\.title), ["The window", "Keys", "Page three"])
        XCTAssertEqual(book.topic("keys")?.group, "Getting started")
        XCTAssertNil(book.topic("nope"))
    }

    private func indexError(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        do { _ = try HelpBook.read(index: text, folder: URL(fileURLWithPath: "/nowhere")); XCTFail("no error", file: file, line: line); return "" }
        catch { return error.localizedDescription }
    }

    func testEachMistakeInTheContentsPageIsSaidWithItsLine() {
        var e = indexError("# Help\n\n## One\n- [A](a.md)\n- Just words\n")
        XCTAssertTrue(e.contains("line 5"), e); XCTAssertTrue(e.contains("Just words"), e)
        e = indexError("## One\n- [A](a.md) and [B](b.md)\n")
        XCTAssertTrue(e.contains("line 2"), e)
        e = indexError("## One\n- [A](https://example.org)\n")
        XCTAssertTrue(e.contains("line 2"), e)
        e = indexError("## One\n- [A](Some Page.md)\n")
        XCTAssertTrue(e.contains("line 2"), e)
        e = indexError("## One\n- [A](Keys.md)\n")
        XCTAssertTrue(e.contains("line 2"), e); XCTAssertTrue(e.contains("small letters"), e)
        e = indexError("## One\n- [A](a.md)\n## Two\n- [A again](a.md)\n")
        XCTAssertTrue(e.contains("line 4"), e); XCTAssertTrue(e.contains("twice"), e)
        e = indexError("# Help\n- [A](a.md)\n## One\n- [B](b.md)\n")
        XCTAssertTrue(e.contains("line 2"), e)
        e = indexError("# Help\n\nNo groups here.\n")
        XCTAssertTrue(e.contains("##"), e)
        e = indexError("## One\n\n## Two\n- [B](b.md)\n")
        XCTAssertTrue(e.contains("line 1"), e); XCTAssertTrue(e.contains("One"), e)
        // never jargon
        for word in ["invalid", "parse", "nil", "syntax"] { XCTAssertFalse(e.lowercased().contains(word)) }
    }

    /// Pages saved by an editor on Windows: line ends of two characters, and the mark some editors put first.
    func testPagesWithWindowsLineEndsOrAStartMarkAreReadLikeAnyOther() throws {
        let dir = try folder([
            "index.md": "# Help\r\n\r\n## One\r\n- [A](a.md)\r\n- [B](b.md)\r\n\r\n## Two\r\n- [C](c.md)\r\n",
            "a.md": "\u{FEFF}# A\r\n\r\nSee [B](b.md).\r\n",
            "b.md": "# B\n",
            "c.md": "# C\n",
        ])
        try Data([0xEF, 0xBB, 0xBF] + Array("## One\n- [A](a.md)\n- [B](b.md)\n- [C](c.md)\n".utf8)).write(to: dir.appendingPathComponent("index.md"))
        let book = try HelpBook.load(dir)
        XCTAssertEqual(book.topics.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(book.problems(), [])
        XCTAssertEqual(HelpMarkdown.blocks(try XCTUnwrap(book.page("a"))).first, .heading(level: 1, text: "A"))
        let crlf = try HelpBook.read(index: "# Help\r\n\r\n## One\r\n- [A](a.md)\r\n\r\n## Two\r\n- [C](c.md)\r\n", folder: dir)
        XCTAssertEqual(crlf.groups.map(\.title), ["One", "Two"])
        XCTAssertEqual(crlf.topics.map(\.id), ["a", "c"])
    }

    func testAMissingFolderIsASentence() throws {
        let dir = try folder([:])
        XCTAssertThrowsError(try HelpBook.load(dir)) { XCTAssertTrue($0.localizedDescription.contains("index.md")) }
    }

    // MARK: - links, pictures, words

    func testBothSpellingsOfALinkToAPage() {
        XCTAssertEqual(HelpMarkdown.topic(ofLink: "keys.md"), "keys")
        XCTAssertEqual(HelpMarkdown.topic(ofLink: "keys.md#the-table"), "keys")
        XCTAssertEqual(HelpMarkdown.topic(ofLink: "./the-window.md"), "the-window")
        XCTAssertEqual(HelpMarkdown.topic(ofLink: "help:keys"), "keys")
        XCTAssertEqual(HelpMarkdown.topic(ofLink: "help://keys#top"), "keys")
        XCTAssertEqual(HelpMarkdown.topic(ofLink: "HELP:keys"), "keys")
        for other in ["https://example.org/keys.md", "http://example.org", "mailto:someone@example.org", "file:///Users/x/keys.md",
                      "pictures/keys.md", "../keys.md", "Keys.md", "keys", "keys.txt", "#top", "", "help:", ".md"] {
            XCTAssertNil(HelpMarkdown.topic(ofLink: other), other)
        }
    }

    func testLinksPicturesAndPlainWords() {
        let text = """
        # Title
        See [the keys](keys.md), [a site](https://example.org/p?q=1) and `[not](a-link.md)`.

        ![The **window**](pictures/the-window.png)

        | Key | Does |
        |---|---|
        | ⌘K | [Add a link](help:links) |

        ```
        [also not](code.md)
        ```
        """
        XCTAssertEqual(HelpMarkdown.links(in: text), ["keys.md", "https://example.org/p?q=1", "help:links"])
        XCTAssertEqual(HelpMarkdown.pictures(in: text), ["pictures/the-window.png"])
        let plain = HelpMarkdown.plainText(text)
        for kept in ["Title", "the keys", "a site", "The window", "Add a link", "Does"] { XCTAssertTrue(plain.contains(kept), "\(kept) in \(plain)") }
        for gone in ["keys.md", "https", "pictures/", "**", "|", "help:", "#", "---"] { XCTAssertFalse(plain.contains(gone), "\(gone) in \(plain)") }
    }

    func testSearchNeedsEveryWordInAnyCapitalsOrAccents() throws {
        let book = try HelpBook.read(index: "## One\n- [The window](the-window.md)\n- [Keys](keys.md)\n", folder: URL(fileURLWithPath: "/nowhere"))
        let pages = ["the-window": "# The window\n\nThe tree of folders, and the café.\n\n![A picture of the tabs](pictures/w.png)",
                     "keys": "# Keys\n\n| Key | Does |\n|---|---|\n| ⌘N | A new note |\n\nSee [the window](the-window.md)."]
        XCTAssertEqual(book.search("", pages: pages).map(\.id), ["the-window", "keys"])
        XCTAssertEqual(book.search("  ", pages: pages).map(\.id), ["the-window", "keys"])
        XCTAssertEqual(book.search("CAFE tree", pages: pages).map(\.id), ["the-window"])
        XCTAssertEqual(book.search("cafe zzz", pages: pages).map(\.id), [])
        XCTAssertEqual(book.search("tabs", pages: pages).map(\.id), ["the-window"], "a caption is searched")
        XCTAssertEqual(book.search("new note", pages: pages).map(\.id), ["keys"], "a table's words are searched")
        XCTAssertEqual(book.search("keys", pages: pages).map(\.id), ["keys"], "a title is searched")
        XCTAssertEqual(book.search("the-window.md", pages: pages).map(\.id), [], "an address is not searched")
    }

    func testAPictureNameCanNotLeaveThePicturesFolder() throws {
        let dir = try folder(["index.md": "## One\n- [A](a.md)\n"])
        let book = try HelpBook.load(dir)
        XCTAssertEqual(book.pictureURL("the-window.png")?.standardizedFileURL, dir.appendingPathComponent("pictures/the-window.png").standardizedFileURL)
        for bad in ["", "../index.md", "..", "a/b.png", "/etc/passwd", ".hidden.png", "a..png", "sub/../a.png"] {
            XCTAssertNil(book.pictureURL(bad), bad)
        }
    }

    // MARK: - problems

    func testEachKindOfProblemIsFound() throws {
        let dir = try folder([
            "index.md": "## One\n- [A](a.md)\n- [B](b.md)\n- [C](c.md)\n",
            // a link to a page not in the contents, a link that is neither a page nor a web address, a picture that is
            // not there, one outside the pictures folder, one in the middle of a line
            "a.md": "# A\n\nSee [C](c.md), [nowhere](nowhere.md), [mail](mailto:x@example.org), [site](https://example.org) and [B](help:b).\n\n![Here](pictures/here.png)\n\n![Gone](pictures/gone.png)\n\n![Outside](elsewhere/x.png)\n\nWords ![inline](pictures/here.png) words.\n",
            // a page that does not begin with its title
            "b.md": "Some words first.\n\n# B\n",
            // (c.md is missing)
            "stray.md": "# Not listed\n",
        ])
        try Data([1, 2, 3]).write(to: dir.appendingPathComponent("pictures/here.png"))
        try Data([1, 2, 3]).write(to: dir.appendingPathComponent("pictures/unused.png"))
        try Data([1]).write(to: dir.appendingPathComponent("pictures/.DS_Store"))
        let problems = try HelpBook.load(dir).problems()
        func has(_ words: String...) -> Bool { problems.contains { p in words.allSatisfy { p.contains($0) } } }
        XCTAssertTrue(has("c.md"), "a topic without a page: \(problems)")
        XCTAssertTrue(has("b.md", "#"), "a page that does not begin with a heading: \(problems)")
        XCTAssertTrue(has("a.md", "nowhere.md"), "a link to a page that is not in the contents: \(problems)")
        XCTAssertTrue(has("a.md", "mailto:x@example.org"), "a link that is neither a page nor a web address: \(problems)")
        XCTAssertTrue(has("a.md", "gone.png"), "a picture that is not there: \(problems)")
        XCTAssertTrue(has("a.md", "elsewhere/x.png"), "a picture outside the pictures folder: \(problems)")
        XCTAssertTrue(has("unused.png"), "a picture no page shows: \(problems)")
        XCTAssertTrue(has("stray.md"), "a page the contents do not list: \(problems)")
        XCTAssertTrue(has("a.md", "line 11"), "a picture in the middle of a line: \(problems)")
        XCTAssertEqual(problems.count, 9, "\(problems)")
        XCTAssertFalse(has("https://example.org")); XCTAssertFalse(has("help:b")); XCTAssertFalse(has(".DS_Store"))
        XCTAssertFalse(problems.contains { $0.contains("here.png") && !$0.contains("line") }, "here.png is shown by a page")
    }

    func testNoProblemsWhenAllIsWell() throws {
        let dir = try folder([
            "index.md": "# Help\n\n## One\n- [A](a.md)\n- [B](b.md)\n",
            "a.md": "# A\n\nSee [B](b.md).\n\n![Cap](pictures/p.png)\n",
            "b.md": "\n# B\n\nBack to [A](help:a#top).\n",
        ])
        try Data([1]).write(to: dir.appendingPathComponent("pictures/p.png"))
        XCTAssertEqual(try HelpBook.load(dir).problems(), [])
    }

    func testAPageNameCanNotLeaveTheFolder() throws {
        let dir = try folder(["index.md": "## One\n- [A](a.md)\n", "a.md": "# A\n"])
        let book = try HelpBook.load(dir)
        XCTAssertEqual(book.page("a"), "# A\n")
        XCTAssertNil(book.page("../index"))
        XCTAssertNil(book.page("index"), "the contents page is not a page")
    }
}
