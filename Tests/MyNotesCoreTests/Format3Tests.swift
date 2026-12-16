import XCTest
@testable import MyNotesCore

/// Format 3 (Dec 15 2026): headings (`## ` / `### `), the highlighter (`==words==`) and strikethrough (`~~words~~`).
/// A file that says format 2 or nothing keeps such characters as words; text that uses none of this is written
/// byte for byte as before.
final class Format3Tests: XCTestCase {

    private func lines(_ doc: Doc) -> [String] { doc.markup.components(separatedBy: "\n") }
    private func parse(_ lines: [String], format: Int = Doc.currentFormat) -> [Para] { Doc.parse(lines.joined(separator: "\n"), format: format).paras }

    func testTheCurrentFormatIsThree() {
        XCTAssertEqual(Doc.currentFormat, 3)
        XCTAssertEqual(NoteFile(title: "x").format, 3)
        XCTAssertTrue(NoteFile(id: "A", title: "x", body: "## Steps").yaml.text.contains("format: \"3\"\nbody: |2-\n  ## Steps\n"))
    }

    // MARK: - each mark, read and written

    func testEachMarkIsReadAndWrittenExactly() {
        let written = [
            "## Steps",
            "### Details",
            "==highlighted== and ~~struck through~~",
            "{center} ## Centred heading",
            "    ### Indented subheading",
            "        {right} ## ",
            "## ",
            "### ",
            "<font face=\"Georgia\" size=\"18\"><u>==~~**all**~~==</u></font> then ==*it*==",
            "## *Steps* and ==this== and <u>~~that~~</u>",
            "### <font face=\"Menlo\" size=\"24\">Big</font> [a link](https://example.com/?a==b~~c)",
            "a = b and x ~ y and a=b and x~y",
            "a \\=\\= b and \\~\\~ \\=\\=\\=",
            "==a\\=== and ==\\=a== and ~~x\\~~~",
            "\\## not a heading",
            "\\# one",
            "\\#### four",
            "\\##",
            "#x and ##y and C# and a #",
            "- ## in a bullet",
            "1. ==item==",
            "- [ ] ~~done~~",
            "{center} \\### centred words",
        ]
        let want: [Para] = [
            Para(kind: .heading(1), runs: [Run("Steps")]),
            Para(kind: .heading(2), runs: [Run("Details")]),
            Para(runs: [Run("highlighted", highlight: true), Run(" and "), Run("struck through", strike: true)]),
            Para(kind: .heading(1), align: .center, runs: [Run("Centred heading")]),
            Para(kind: .heading(2), indent: 1, runs: [Run("Indented subheading")]),
            Para(kind: .heading(1), indent: 2, align: .right),
            Para(kind: .heading(1)),
            Para(kind: .heading(2)),
            Para(runs: [Run("all", bold: true, underline: true, highlight: true, strike: true, face: "Georgia", size: 18), Run(" then "), Run("it", italic: true, highlight: true)]),
            Para(kind: .heading(1), runs: [Run("Steps", italic: true), Run(" and "), Run("this", highlight: true), Run(" and "), Run("that", underline: true, strike: true)]),
            Para(kind: .heading(2), runs: [Run("Big", face: "Menlo", size: 24), Run(" "), Run("a link", link: "https://example.com/?a==b~~c")]),
            Para(runs: [Run("a = b and x ~ y and a=b and x~y")]),
            Para(runs: [Run("a == b and ~~ ===")]),
            Para(runs: [Run("a=", highlight: true), Run(" and "), Run("=a", highlight: true), Run(" and "), Run("x~", strike: true)]),
            Para(runs: [Run("## not a heading")]),
            Para(runs: [Run("# one")]),
            Para(runs: [Run("#### four")]),
            Para(runs: [Run("##")]),
            Para(runs: [Run("#x and ##y and C# and a #")]),
            Para(kind: .bullet, runs: [Run("## in a bullet")]),
            Para(kind: .number, runs: [Run("item", highlight: true)]),
            Para(kind: .check(false), runs: [Run("done", strike: true)]),
            Para(align: .center, runs: [Run("### centred words")]),
        ]
        XCTAssertEqual(written.count, want.count)
        let read = parse(written)
        for (i, p) in want.enumerated() where i < read.count { XCTAssertEqual(read[i], p, written[i]) }
        XCTAssertEqual(read, want)
        XCTAssertEqual(lines(Doc(paras: want)), written, "written back exactly")
    }

    func testLinesThatAreReadButWrittenAnotherWay() {
        let cases: [(String, Para, String)] = [
            ("# one", Para(runs: [Run("# one")]), "\\# one"),
            ("#### four", Para(runs: [Run("#### four")]), "\\#### four"),
            ("##x", Para(runs: [Run("##x")]), "##x"),
            ("##", Para(kind: .heading(1)), "## "),
            ("###", Para(kind: .heading(2)), "### "),
            ("## **Bold** words", Para(kind: .heading(1), runs: [Run("Bold words")]), "## Bold words"),
            ("### ***both***", Para(kind: .heading(2), runs: [Run("both", italic: true)]), "### *both*"),
            ("a===b", Para(runs: [Run("a"), Run("=b", highlight: true)]), "a==\\=b=="),
            ("==not closed", Para(runs: [Run("not closed", highlight: true)]), "==not closed=="),
            ("~~~", Para(runs: [Run("~", strike: true)]), "~~\\~~~"),
            ("====", Para(), ""),
            ("- [x] ## done", Para(kind: .check(true), runs: [Run("## done")]), "- [x] ## done"),
            ("{right} ##", Para(kind: .heading(1), align: .right), "{right} ## "),
            ("\t## tabbed", Para(kind: .heading(1), indent: 1, runs: [Run("tabbed")]), "    ## tabbed"),
        ]
        for (line, para, back) in cases {
            XCTAssertEqual(Doc.parse(line).paras, [para], line)
            XCTAssertEqual(Doc(paras: [para]).markup, back, line)
            XCTAssertEqual(Doc.parse(back).paras, [para], back)
        }
    }

    func testMarksInTableCellsAndThingsSideBySide() {
        let written = [
            "{table widths=\"160,160\"}",
            "| ## Cell heading<br>==hi== \\| ~~no~~ | {bg=#FFEEAA} ### Sub<br>\\## words |",
            "| {center} ##  |     ### indented<br>- ==a== |",
            "{/table}",
            "{side-by-side widths=\"200,200\"}",
            "{column}",
            "## Left",
            "==marked==",
            "{column}",
            "### Right",
            "\\## words",
            "{table widths=\"90\"}",
            "| ~~x~~<br>## In a column's table |",
            "{/table}",
            "",
            "{/side-by-side}",
            "",
        ]
        let table = NoteTable(widths: [160, 160], heights: [0, 0], rows: [
            [TableCell(paras: [Para(kind: .heading(1), runs: [Run("Cell heading")]), Para(runs: [Run("hi", highlight: true), Run(" | "), Run("no", strike: true)])]),
             TableCell(paras: [Para(kind: .heading(2), runs: [Run("Sub")]), Para(runs: [Run("## words")])], background: "#FFEEAA")],
            [TableCell(paras: [Para(kind: .heading(1), align: .center)]),
             TableCell(paras: [Para(kind: .heading(2), indent: 1, runs: [Run("indented")]), Para(kind: .bullet, runs: [Run("a", highlight: true)])])],
        ])
        let inner = NoteTable(widths: [90], heights: [0], rows: [[TableCell(paras: [Para(runs: [Run("x", strike: true)]), Para(kind: .heading(1), runs: [Run("In a column's table")])])]])
        let columns = SideBySide(widths: [200, 200], columns: [
            [Para(kind: .heading(1), runs: [Run("Left")]), Para(runs: [Run("marked", highlight: true)])],
            [Para(kind: .heading(2), runs: [Run("Right")]), Para(runs: [Run("## words")]), Para(kind: .table(inner)), Para()],
        ])
        let want = [Para(kind: .table(table)), Para(kind: .columns(columns)), Para()]
        XCTAssertEqual(parse(written), want)
        XCTAssertEqual(lines(Doc(paras: want)), written)
        // the headings, in the order the text shows them, with their paragraphs counted as a checkbox's are
        XCTAssertEqual(Doc(paras: want).headings, [
            DocHeading(level: 1, text: "Cell heading", paragraph: 0), DocHeading(level: 2, text: "Sub", paragraph: 2),
            DocHeading(level: 1, text: "", paragraph: 4), DocHeading(level: 2, text: "indented", paragraph: 5),
            DocHeading(level: 1, text: "Left", paragraph: 7), DocHeading(level: 2, text: "Right", paragraph: 9),
            DocHeading(level: 1, text: "In a column's table", paragraph: 12),
        ])
    }

    func testTheHeadingsOfANoteAreListedInOrder() {
        let doc = Doc.parse(["## Plan", "words", "- [ ] a box", "### Step one", "---", "{center} ### Step *two*", "1. item", "## Done"].joined(separator: "\n"))
        XCTAssertEqual(doc.headings, [
            DocHeading(level: 1, text: "Plan", paragraph: 0), DocHeading(level: 2, text: "Step one", paragraph: 3),
            DocHeading(level: 2, text: "Step two", paragraph: 5), DocHeading(level: 1, text: "Done", paragraph: 7),
        ])
        // the paragraph number is the one a checkbox is found by
        var ticked = doc
        XCTAssertTrue(ticked.setCheck(textParagraph: 2, done: true, words: "a box"))
        XCTAssertEqual(Doc.parse("just words\n- a bullet").headings, [])
        // levels outside 1…2 are put back in range when the text is tidied
        XCTAssertEqual(Doc(paras: [Para(kind: .heading(0), runs: [Run("a")]), Para(kind: .heading(7), runs: [Run("b")])]).markup, "## a\n### b")
        XCTAssertEqual(Doc(paras: [Para(kind: .heading(9), runs: [Run("b")])]).headings, [DocHeading(level: 2, text: "b", paragraph: 0)])
    }

    // MARK: - formats 1 and 2: the same lines are words

    func testInFormatsOneAndTwoTheseAreWords() {
        let written = [
            "## Steps",
            "### Details",
            "==hi== and ~~no~~",
            "{center} ## C",
            "    ### four in",
            "\\=\\= \\~\\~ \\## x",
            "1. item",
            "{table widths=\"100\"}",
            "| ## cell<br>==x== |",
            "{/table}",
            "{side-by-side widths=\"100\"}",
            "{column}",
            "~~y~~",
            "{/side-by-side}",
            "",
        ]
        func expected(numbered: Bool) -> [Para] {
            [
                Para(runs: [Run("## Steps")]),
                Para(runs: [Run("### Details")]),
                Para(runs: [Run("==hi== and ~~no~~")]),
                Para(align: .center, runs: [Run("## C")]),
                Para(indent: 1, runs: [Run("### four in")]),
                Para(runs: [Run("== ~~ ## x")]),
                numbered ? Para(kind: .number, runs: [Run("item")]) : Para(runs: [Run("1. item")]),
                Para(kind: .table(NoteTable(widths: [100], heights: [0], rows: [[TableCell(paras: [Para(runs: [Run("## cell")]), Para(runs: [Run("==x==")])])]]))),
                Para(kind: .columns(SideBySide(widths: [100], columns: [[Para(runs: [Run("~~y~~")])]]))),
                Para(),
            ]
        }
        XCTAssertEqual(parse(written, format: 2), expected(numbered: true))
        XCTAssertEqual(parse(written, format: 1), expected(numbered: false))
        // written now (format 3), those words stay words
        XCTAssertEqual(lines(Doc(paras: expected(numbered: true))), [
            "\\## Steps",
            "\\### Details",
            "\\=\\=hi\\=\\= and \\~\\~no\\~\\~",
            "{center} \\## C",
            "    \\### four in",
            "\\=\\= \\~\\~ ## x",
            "1. item",
            "{table widths=\"100\"}",
            "| \\## cell<br>\\=\\=x\\=\\= |",
            "{/table}",
            "{side-by-side widths=\"100\"}",
            "{column}",
            "\\~\\~y\\~\\~",
            "{/side-by-side}",
            "",
        ])
        XCTAssertEqual(Doc.parse(Doc(paras: expected(numbered: true)).markup).paras, expected(numbered: true))
        XCTAssertEqual(NoteFile(title: "x", format: 2, body: "## Steps\n==hi==").doc.paras, [Para(runs: [Run("## Steps")]), Para(runs: [Run("==hi==")])])
        XCTAssertEqual(NoteFile(title: "x", format: 3, body: "## Steps\n==hi==").doc.paras, [Para(kind: .heading(1), runs: [Run("Steps")]), Para(runs: [Run("hi", highlight: true)])])
        XCTAssertEqual(Doc.parse("## Steps").headings.count, 1)
        XCTAssertEqual(Doc.parse("## Steps", format: 2).headings, [])
    }

    // MARK: - text with none of this is written as before

    func testASingleEqualsOrTildeIsNeverGivenABackslash() {
        for words in ["a = b", "x ~ y", "a=b", "x~y", "=", "~", "a =", "= a", "~a", "a~", "=~=~", "~=", "é=\u{301}"] {
            XCTAssertEqual(Doc(paras: [Para(runs: [Run(words)])]).markup, words, words)
            XCTAssertEqual(Doc.parse(words).paras, [Para(runs: [Run(words)])], words)
        }
    }

    func testTextWithNoneOfTheNewMarksIsWrittenAsBefore() {
        // as the writer of version 1.4.0 (commit a42e222) wrote this corpus: run once, pasted here
        let before: [[String]] = [
            [
                "a = b",
                "x ~ y",
                "x =",
                "= y",
                "~",
                "=",
                "#x",
                "C# and F#",
                "a#",
            ],
            [
                "Every release goes out the same way. **Never skip the backup step**.",
                "",
                "- [x] Tell the team",
                "- [ ] Back up the database",
                "    - a sub-bullet (four spaces in)",
                "1. Copy the build to the server",
                "    1. Check the free disk space first",
                "2. Restart the service",
                "See the [Deployment dashboard](https://example.com/?a=b&c=d~e) and [diagram.png](attachments/diagram.png).",
            ],
            [
                "{center} centred, *italic* and <u>underlined</u>",
                "        {right} right = left ~ middle",
                "<font face=\"Georgia\" size=\"18\">Georgia</font> then <font size=\"24.5\">big</font> and <font face=\"Menlo\"><u>***all of them***</u></font>",
                "---",
                "\\- not a bullet",
                "1\\. not an item",
                "\\{center} not centred",
                "\\---",
                "\\ a space first",
                "star \\* and \\[bracket] and \\<tag> and back\\\\slash",
                "e\u{301}=\u{301} and ~\u{301} and \u{1F642} = \u{1F642}",
            ],
            [
                "{table widths=\"120,200\" heights=\"0,40\"}",
                "| a \\| b | {bg=#FFEEAA} **x = 1**<br>- [ ] y ~ 2 |",
                "| one # two | \\{bg=#123456} words |",
                "{/table}",
                "after",
                "{side-by-side widths=\"150,210\"}",
                "{column}",
                "left = side",
                "- a ~ b",
                "{column}",
                "1. right",
                "{table widths=\"90\"}",
                "| in = cell |",
                "{/table}",
                "",
                "{/side-by-side}",
                "",
            ],
        ]
        let corpus = oldCorpus()
        XCTAssertEqual(corpus.count, before.count)
        for (doc, want) in zip(corpus, before) {
            XCTAssertEqual(lines(doc), want)
            XCTAssertEqual(Doc.parse(doc.markup), doc.tidied, "and it reads back")
        }
    }

    // MARK: - an exact round trip for every mix

    func testEveryMixOfStylesReadsBackExactly() {
        var rng = LCG(seed: 0x5EED_2026_1215)
        var failures = 0
        var seen: [String: Int] = [:]
        defer {
            // the generator really did make every kind of thing it is meant to
            for what in ["## ", "### ", "==", "~~", "\\=", "\\~", "\\#", "{table", "{side-by-side", "<font", "](", "**"] {
                XCTAssertGreaterThan(seen[what, default: 0], 50, what)
            }
        }
        for i in 0..<3000 {
            let doc = randomDoc(&rng)
            let markup = doc.markup
            for what in ["## ", "### ", "==", "~~", "\\=", "\\~", "\\#", "{table", "{side-by-side", "<font", "](", "**"] where markup.contains(what) { seen[what, default: 0] += 1 }
            let back = Doc.parse(markup)
            if back != doc.tidied {
                failures += 1
                XCTFail("doc \(i) did not read back:\n\(markup)\n\(doc.tidied)\n\(back)")
                if failures >= 5 { break }
            }
            // and it is written the same way again
            if failures == 0 { XCTAssertEqual(back.markup, markup, "doc \(i)") }
        }
    }

    /// A small linear congruential generator with a fixed seed, so a failure can be repeated.
    struct LCG {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next(_ n: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(n))
        }
        mutating func chance(_ inN: Int) -> Bool { next(inN) == 0 }
    }

    static let tricky = ["=", "==", "===", "a=", "=a", "~", "~~", "#", "## x", "#x", "# x", "*", "[", "<", "\\", "|", " \u{301}", "🙂", "",
                         "words", " ", "a = b", "x ~ y", "]", ")", "{", "-", "1. ", "### y", "#### z", "<u>", "**", "\\=", "=\\", "~\u{301}~"]

    private func randomRun(_ rng: inout LCG) -> Run {
        var text = Format3Tests.tricky[rng.next(Format3Tests.tricky.count)]
        if rng.chance(2) { text += Format3Tests.tricky[rng.next(Format3Tests.tricky.count)] }
        let faces: [String?] = [nil, nil, nil, "Georgia", "Menlo"]
        let sizes: [Double?] = [nil, nil, nil, 12, 18, 24.5]
        let links: [String?] = [nil, nil, nil, nil, nil, "https://example.com/?a==b&c=~~d", "note:6F2C", "attachments/a%20b.png"]
        return Run(text, bold: rng.chance(3), italic: rng.chance(3), underline: rng.chance(3), highlight: rng.chance(3), strike: rng.chance(3),
                   face: faces[rng.next(faces.count)], size: sizes[rng.next(sizes.count)], link: links[rng.next(links.count)])
    }

    private func randomPara(_ rng: inout LCG) -> Para {
        let kinds: [ParaKind] = [.plain, .plain, .plain, .heading(1), .heading(2), .bullet, .check(true), .check(false), .number]
        let aligns: [ParaAlign] = [.left, .left, .center, .right]
        return Para(kind: kinds[rng.next(kinds.count)], indent: rng.next(3), align: aligns[rng.next(aligns.count)],
                    runs: (0..<rng.next(5)).map { _ in randomRun(&rng) })
    }

    private func randomTable(_ rng: inout LCG) -> NoteTable {
        let cols = 1 + rng.next(3), rows = 1 + rng.next(2)
        return NoteTable(widths: Array(repeating: 120, count: cols), rows: (0..<rows).map { _ in
            (0..<cols).map { _ in TableCell(paras: (0..<(1 + rng.next(2))).map { _ in randomPara(&rng) }, background: rng.chance(3) ? "#FFEEAA" : nil) }
        })
    }

    private func randomDoc(_ rng: inout LCG) -> Doc {
        Doc(paras: (0..<(1 + rng.next(6))).map { _ -> Para in
            switch rng.next(20) {
            case 0: return Para(kind: .rule)
            case 1: return Para(kind: .table(randomTable(&rng)))
            case 2:
                return Para(kind: .columns(SideBySide(widths: [150, 150], columns: (0..<2).map { _ in
                    (0..<(1 + rng.next(3))).map { _ in rng.chance(4) ? Para(kind: .table(randomTable(&rng))) : randomPara(&rng) }
                })))
            default: return randomPara(&rng)
            }
        })
    }

    // MARK: - saving and restoring a note from before

    private let head = "id: \"B1\"\ntitle: \"Old\"\ntags: []\ncreated: \"2026-12-07T15:42:10Z\"\nmodified: \"2026-12-07T15:42:10Z\"\npictures: \"links\"\npicture_width: \"320\"\n"

    private func oldNote(_ s: Scratch, format: String?, body: [String]) throws -> (URL, String) {
        let tab = try s.store.createTab(title: "T\(format ?? "1")")
        let note = try s.store.createNote(title: "Old", in: tab)
        let path = "T\(format ?? "1")_tab/Old_note/note.yaml"
        try (head + (format.map { "format: \"\($0)\"\n" } ?? "") + "body: |2-\n" + body.map { "  " + $0 + "\n" }.joined())
            .write(to: s.root.appendingPathComponent(path), atomically: true, encoding: .utf8)
        return (note, path)
    }

    func testAFormatTwoNoteIsSavedOnlyWhenChangedAndKeepsItsWordsAsWords() throws {
        for format in ["2", nil] {
            let s = try Scratch()
            let body = ["## Steps", "a == b and ~~x~~", "just words", "# one", "    ### in"]
            let (note, path) = try oldNote(s, format: format, body: body)
            let words = [Para(runs: [Run("## Steps")]), Para(runs: [Run("a == b and ~~x~~")]), Para(runs: [Run("just words")]),
                         Para(runs: [Run("# one")]), Para(indent: 1, runs: [Run("### in")])]
            let old = try s.store.readNote(note)
            XCTAssertEqual(old.format, format == nil ? 1 : 2)
            XCTAssertEqual(old.doc.paras, words)
            XCTAssertEqual(s.store.load().all.first { $0.title == "Old" }?.text, "## Steps\na == b and ~~x~~\njust words\n# one\n### in")

            // opened and left as it was: what the app hands in is written another way, but means the same
            let before = s.read(path)
            s.clock += 3600
            XCTAssertNotEqual(old.doc.markup, old.body)
            XCTAssertFalse(try s.store.saveNote(note, body: old.doc.markup, showPictures: false, pictureWidth: 320, keepVersions: 5))
            XCTAssertEqual(s.read(path), before, "not written again")
            XCTAssertEqual(s.store.versions(of: note).count, 0, "and no version kept for nothing")

            // changed: written as format 3, the old words still words
            s.clock += 3600
            let changed = Doc(paras: words + [Para(kind: .heading(1), runs: [Run("New")]), Para(runs: [Run("now", highlight: true)])])
            XCTAssertTrue(try s.store.saveNote(note, body: changed.markup, showPictures: false, pictureWidth: 320, keepVersions: 5))
            XCTAssertTrue(s.read(path).hasSuffix("format: \"3\"\nbody: |2-\n  \\## Steps\n  a \\=\\= b and \\~\\~x\\~\\~\n  just words\n  \\# one\n      \\### in\n  ## New\n  ==now==\n"), s.read(path))
            XCTAssertEqual(try s.store.readNote(note).doc, changed)
            XCTAssertEqual(try s.store.readNote(note).format, 3)

            // the version kept is the file as it was, still read the old way
            let version = try XCTUnwrap(s.store.versions(of: note).first)
            XCTAssertEqual(s.store.versions(of: note).count, 1)
            XCTAssertEqual(s.store.readVersion(version).format, format == nil ? 1 : 2)
            XCTAssertEqual(s.store.readVersion(version).doc.paras, words)

            // restored: the version's text comes back with its format, so its words are words again
            s.clock += 3600
            try s.store.restoreVersion(version, of: note, keepVersions: 5)
            XCTAssertEqual(try s.store.readNote(note).format, format == nil ? 1 : 2)
            XCTAssertEqual(try s.store.readNote(note).body, body.joined(separator: "\n"))
            XCTAssertEqual(try s.store.readNote(note).doc.paras, words)
            XCTAssertEqual(s.store.versions(of: note).count, 2)
            XCTAssertEqual(s.store.readVersion(try XCTUnwrap(s.store.versions(of: note).first)).doc, changed, "what it said is kept first")
        }
    }

    func testAFormatTwoNoteWithNoneOfTheseIsNotWrittenAgain() throws {
        let s = try Scratch()
        let (note, path) = try oldNote(s, format: "2", body: ["just words", "- a bullet", "1. an item", "a = b"])
        let before = s.read(path)
        s.clock += 3600
        let doc = try s.store.readNote(note).doc
        XCTAssertEqual(doc.markup, "just words\n- a bullet\n1. an item\na = b", "the same letters")
        XCTAssertFalse(try s.store.saveNote(note, body: doc.markup, showPictures: false, pictureWidth: 320, keepVersions: 5))
        XCTAssertEqual(s.read(path), before)
        XCTAssertEqual(s.store.versions(of: note).count, 0)
    }

    func testTheSameLettersMadeIntoARealHeadingAreSaved() throws {
        // a format-2 file holds the words "## Steps"; the person makes a real heading "Steps": the very same letters
        let s = try Scratch()
        let (note, path) = try oldNote(s, format: "2", body: ["## Steps"])
        let heading = Doc(paras: [Para(kind: .heading(1), runs: [Run("Steps")])])
        XCTAssertEqual(heading.markup, "## Steps")
        s.clock += 3600
        XCTAssertTrue(try s.store.saveNote(note, body: heading.markup, showPictures: false, pictureWidth: 320, keepVersions: 5))
        XCTAssertTrue(s.read(path).hasSuffix("format: \"3\"\nbody: |2-\n  ## Steps\n"), s.read(path))
        XCTAssertEqual(try s.store.readNote(note).doc, heading)
        // restoring the version (format 2, the same letters) brings the words back
        s.clock += 3600
        try s.store.restoreVersion(try XCTUnwrap(s.store.versions(of: note).first), of: note, keepVersions: 5)
        XCTAssertEqual(try s.store.readNote(note).doc.paras, [Para(runs: [Run("## Steps")])])
    }

    // MARK: - a quick note, search

    func testAQuickNoteTypedWithTheseMarksIsSavedAsThoseWords() throws {
        let s = try Scratch()
        let url = try XCTUnwrap(try s.store.addQuickNote("Ideas\n## Idea ==now==\n~~gone~~", toTab: nil, showPictures: false))
        let note = try s.store.readNote(url)
        XCTAssertEqual(note.format, 3)
        XCTAssertEqual(note.body, "\\## Idea \\=\\=now\\=\\=\n\\~\\~gone\\~\\~")
        XCTAssertEqual(note.doc.paras, [Para(runs: [Run("## Idea ==now==")]), Para(runs: [Run("~~gone~~")])])
        // one line only: it is the note's name, exactly as typed
        let named = try XCTUnwrap(try s.store.addQuickNote("## Idea ==now==", toTab: nil, showPictures: false))
        XCTAssertEqual(try s.store.readNote(named).title, "## Idea ==now==")
    }

    func testSearchFindsAHeadingsWordsWithoutItsMarks() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "T")
        let note = try s.store.createNote(title: "Plan", in: tab)
        let doc = Doc(paras: [Para(kind: .heading(1), runs: [Run("Rollback")]), Para(runs: [Run("Keep the "), Run("spare key", highlight: true), Run(" and "), Run("old way", strike: true)]),
                              Para(kind: .heading(2), runs: [Run("Details")])])
        XCTAssertEqual(doc.plainText, "Rollback\nKeep the spare key and old way\nDetails")
        try s.store.saveNote(note, body: doc.markup, showPictures: false, pictureWidth: 320, keepVersions: 5)
        let lib = s.store.load()
        XCTAssertEqual(lib.all.first { $0.title == "Plan" }?.text, doc.plainText)
        XCTAssertEqual(Search.run("rollback", in: lib).map(\.snippet), ["Rollback"])
        XCTAssertEqual(Search.run("spare", in: lib).map(\.snippet), ["Keep the spare key and old way"])
        XCTAssertEqual(Search.run("details", in: lib).map(\.snippet), ["Details"])
        XCTAssertEqual(Search.run("==", in: lib), [])
        XCTAssertEqual(Search.run("##", in: lib), [])
    }
}

// The corpus the old writer was run on (tmp: Corpus.swift beside the old Markup.swift).
private func oldCorpus() -> [Doc] {
    let cell = { (s: String) in TableCell(paras: [Para(runs: [Run(s)])]) }
    return [
        Doc(paras: [Para(runs: [Run("a = b")]), Para(runs: [Run("x ~ y")]), Para(runs: [Run("x =")]), Para(runs: [Run("= y")]),
                    Para(runs: [Run("~")]), Para(runs: [Run("=")]), Para(runs: [Run("#x")]), Para(runs: [Run("C# and F#")]), Para(runs: [Run("a#")])]),
        Doc(paras: [Para(runs: [Run("Every release goes out the same way. "), Run("Never skip the backup step", bold: true), Run(".")]),
                    Para(),
                    Para(kind: .check(true), runs: [Run("Tell the team")]),
                    Para(kind: .check(false), runs: [Run("Back up the database")]),
                    Para(kind: .bullet, indent: 1, runs: [Run("a sub-bullet (four spaces in)")]),
                    Para(kind: .number, runs: [Run("Copy the build to the server")]),
                    Para(kind: .number, indent: 1, runs: [Run("Check the free disk space first")]),
                    Para(kind: .number, runs: [Run("Restart the service")]),
                    Para(runs: [Run("See the "), Run("Deployment dashboard", link: "https://example.com/?a=b&c=d~e"), Run(" and "), Run("diagram.png", link: "attachments/diagram.png"), Run(".")])]),
        Doc(paras: [Para(align: .center, runs: [Run("centred, "), Run("italic", italic: true), Run(" and "), Run("underlined", underline: true)]),
                    Para(indent: 2, align: .right, runs: [Run("right = left ~ middle")]),
                    Para(runs: [Run("Georgia", face: "Georgia", size: 18), Run(" then "), Run("big", size: 24.5), Run(" and "), Run("all of them", bold: true, italic: true, underline: true, face: "Menlo")]),
                    Para(kind: .rule),
                    Para(runs: [Run("- not a bullet")]), Para(runs: [Run("1. not an item")]), Para(runs: [Run("{center} not centred")]),
                    Para(runs: [Run("---")]), Para(runs: [Run(" a space first")]), Para(runs: [Run("star * and [bracket] and <tag> and back\\slash")]),
                    Para(runs: [Run("e\u{301}=\u{301} and ~\u{301} and 🙂 = 🙂")])]),
        Doc(paras: [Para(kind: .table(NoteTable(widths: [120, 200], heights: [0, 40], rows: [
                        [cell("a | b"), TableCell(paras: [Para(runs: [Run("x = 1", bold: true)]), Para(kind: .check(false), runs: [Run("y ~ 2")])], background: "#FFEEAA")],
                        [cell("one # two"), cell("{bg=#123456} words")]]))),
                    Para(runs: [Run("after")]),
                    Para(kind: .columns(SideBySide(widths: [150, 210], columns: [
                        [Para(runs: [Run("left = side")]), Para(kind: .bullet, runs: [Run("a ~ b")])],
                        [Para(kind: .number, runs: [Run("right")]), Para(kind: .table(NoteTable(widths: [90], rows: [[cell("in = cell")]])))]])))]),
    ]
}

