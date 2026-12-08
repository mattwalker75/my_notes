import XCTest
@testable import MyNotesCore

final class YamlTests: XCTestCase {
    func testWhatIsWrittenReadsBackTheSame() {
        var y = YamlDoc()
        y["title"] = .string("He said \"hi\": a\\b #not a comment")
        y["tags"] = .list(["one", "two words", "with: colon", ""])
        y["empty"] = .list([])
        y["body"] = .block("first line\n    indented line\n\n- [x] done\n\tafter a tab\nkey: looks like yaml\n# looks like a comment")
        y["after"] = .string("still read")
        let back = YamlDoc.parse(y.text)
        XCTAssertEqual(back, y, y.text)
    }

    func testABlockThatStartsWithSpacesKeepsThem() {
        var y = YamlDoc(); y["body"] = .block("    starts indented\nnot indented")
        XCTAssertEqual(YamlDoc.parse(y.text).string("body"), "    starts indented\nnot indented")
        XCTAssertTrue(y.text.hasPrefix("body: |2-\n      starts indented\n  not indented\n"), y.text)
    }

    func testTrailingBlankLinesAndControlCharactersAreDropped() {
        var y = YamlDoc(); y["body"] = .block("a\u{0}b\r\nc\n\n   \n")
        XCTAssertEqual(YamlDoc.parse(y.text).string("body"), "ab\nc")
        var e = YamlDoc(); e["body"] = .block("\n\n")
        XCTAssertEqual(e.text, "body: \"\"\n")
        XCTAssertEqual(YamlDoc.parse(e.text).string("body"), "")
    }

    func testFormsAPersonWouldTypeByHand() {
        let y = YamlDoc.parse("""
        # a comment
        title: My plain title   # trailing comment
        single: 'it''s quoted'
        tags: [alpha, "beta, gamma", delta]
        more:
          - one
          - "two"

        body: |
          line one
            line two
        last: yes
        """)
        XCTAssertEqual(y.string("title"), "My plain title")
        XCTAssertEqual(y.string("single"), "it's quoted")
        XCTAssertEqual(y.list("tags"), ["alpha", "beta, gamma", "delta"])
        XCTAssertEqual(y.list("more"), ["one", "two"])
        XCTAssertEqual(y.string("body"), "line one\n  line two")
        XCTAssertEqual(y.string("last"), "yes")
    }

    func testSettingAKeyTwiceKeepsOneEntryAndNilRemovesIt() {
        var y = YamlDoc(); y["a"] = .string("1"); y["b"] = .string("2"); y["a"] = .string("3")
        XCTAssertEqual(y.entries.map(\.key), ["a", "b"]); XCTAssertEqual(y.string("a"), "3")
        y["a"] = nil
        XCTAssertEqual(y.entries.map(\.key), ["b"])
    }
}

final class MarkupTests: XCTestCase {
    func roundTrip(_ d: Doc, file: StaticString = #filePath, line: UInt = #line) {
        let text = d.markup
        XCTAssertEqual(Doc.parse(text), d.tidied, text, file: file, line: line)
        // and through a note file
        let note = NoteFile(title: "t", body: text)
        let back = NoteFile(yaml: YamlDoc.parse(note.yaml.text), fallbackTitle: "")
        XCTAssertEqual(back.doc, d.tidied, note.yaml.text, file: file, line: line)
    }

    func testEveryKindOfParagraphAndStyle() {
        let d = Doc(paras: [
            Para(runs: [Run("Plain, "), Run("bold", bold: true), Run(" and "), Run("both", bold: true, italic: true), Run(" then "), Run("under", underline: true)]),
            Para(kind: .bullet, runs: [Run("a bullet")]),
            Para(kind: .bullet, indent: 1, runs: [Run("a sub-bullet with "), Run("Georgia", face: "Georgia", size: 18)]),
            Para(kind: .check(false), runs: [Run("to do")]),
            Para(kind: .check(true), indent: 2, runs: [Run("done", italic: true)]),
            Para(indent: 3, runs: [Run("tabbed over")]),
            Para(align: .center, runs: [Run("centred", bold: true)]),
            Para(kind: .check(false), indent: 1, align: .right, runs: [Run("a right-aligned checkbox")]),
            Para(align: .right),
            Para(runs: [Run("{center} only looks like it")]),
            Para(),
            Para(runs: [Run("See the "), Run("Deployment dashboard", link: "https://example.com/a_(b)?x=1"), Run(" and "), Run("diagram.png", bold: true, link: Doc.attachmentLink("my diagram (1).png"))]),
            Para(runs: [Run("size only", size: 22.5), Run(" face only", face: "Menlo")]),
        ])
        roundTrip(d)
        XCTAssertEqual(d.markup.components(separatedBy: "\n")[1], "- a bullet")
        XCTAssertEqual(d.markup.components(separatedBy: "\n")[2], "    - a sub-bullet with <font face=\"Georgia\" size=\"18\">Georgia</font>")
        XCTAssertEqual(d.markup.components(separatedBy: "\n")[3], "- [ ] to do")
        XCTAssertEqual(d.markup.components(separatedBy: "\n")[4], "        - [x] *done*")
        XCTAssertEqual(d.attachmentNames, ["my diagram (1).png"])
        XCTAssertEqual(d.markup.components(separatedBy: "\n")[6], "{center} **centred**")
        XCTAssertEqual(d.markup.components(separatedBy: "\n")[7], "    {right} - [ ] a right-aligned checkbox")
        XCTAssertEqual(d.markup.components(separatedBy: "\n")[8], "{right} ")
        XCTAssertEqual(d.markup.components(separatedBy: "\n")[9], "\\{center} only looks like it")
    }

    func testTextThatLooksLikeMarkupStaysText() {
        roundTrip(Doc(paras: [
            Para(runs: [Run("2 * 3 ** 4 [not a link](nope) <u>not underline</u> back\\slash <font>")]),
            Para(runs: [Run("- not a bullet")]),
            Para(runs: [Run("- [ ] not a checkbox")]),
            Para(runs: [Run("  starts with spaces")]),
            Para(kind: .bullet, runs: [Run("- [x] a bullet whose text looks like a checkbox")]),
            Para(runs: [Run("[x](y)", link: "https://a.b/c")]),
            Para(runs: [Run("*", bold: true), Run("*", italic: true), Run("**")]),
        ]))
    }

    func testStylesThatOverlapAndChangeMidWord() {
        roundTrip(Doc(paras: [Para(runs: [
            Run("a", bold: true), Run("b", bold: true, italic: true), Run("c", italic: true), Run("d", italic: true, underline: true),
            Run("e", underline: true, face: "Georgia"), Run("f", face: "Georgia", size: 20), Run("g", face: "Menlo", size: 20), Run("h"),
        ])]))
    }

    func testManyRandomDocs() {
        var g = SystemRandomNumberGenerator()
        let bits = ["word", " ", "*", "**", "[", "]", "(", ")", "<u>", "\\", "- ", "é", "日本", "</font>", "a b", "#", "\t"]
        for _ in 0..<400 {
            var paras: [Para] = []
            for _ in 0..<Int.random(in: 0...5, using: &g) {
                var runs: [Run] = []
                for _ in 0..<Int.random(in: 0...5, using: &g) {
                    let text = (0..<Int.random(in: 1...4, using: &g)).map { _ in bits.randomElement(using: &g)! }.joined()
                    var r = Run(text, bold: .random(using: &g), italic: .random(using: &g), underline: .random(using: &g))
                    if Int.random(in: 0...3, using: &g) == 0 { r.face = "Georgia" }
                    if Int.random(in: 0...3, using: &g) == 0 { r.size = 18 }
                    if Int.random(in: 0...4, using: &g) == 0 { r.link = "https://example.com/x)y" }
                    runs.append(r)
                }
                let kind: ParaKind = [.plain, .bullet, .check(true), .check(false)].randomElement(using: &g)!
                let para = Para(kind: kind, indent: Int.random(in: 0...3, using: &g), align: ParaAlign.allCases.randomElement(using: &g)!, runs: runs)
                // now and then the paragraph sits in a table cell instead, or a line across the page follows it
                switch Int.random(in: 0...9, using: &g) {
                case 0:
                    var t = NoteTable(rows: Int.random(in: 1...3, using: &g), columns: Int.random(in: 1...3, using: &g))
                    t.rows[t.rows.count - 1][t.columns - 1] = TableCell(paras: [para, Para(runs: [Run("|")])], background: Bool.random(using: &g) ? "#A1B2C3" : nil)
                    paras.append(Para(kind: .table(t)))
                case 1: paras.append(para); paras.append(Para(kind: .rule))
                default: paras.append(para)
                }
            }
            var d = Doc(paras: paras)
            // a tab inside text is kept; trailing empty paragraphs are not (the file has no trailing blank lines)
            while let last = d.paras.last, last.runs.allSatisfy({ $0.text.isEmpty }), last.kind == .plain, last.indent == 0, last.align == .left { d.paras.removeLast() }
            if d.paras.isEmpty { continue }
            let text = d.markup
            XCTAssertEqual(Doc.parse(text), d.tidied, text)
        }
    }

    func testALineAcrossThePageAndATableAreWrittenReadably() {
        let table = NoteTable(widths: [200, 120.5, 80], heights: [0, 40], rows: [
            [TableCell(paras: [Para(runs: [Run("Server")])]), TableCell(paras: [Para(align: .center, runs: [Run("Status", bold: true)])]), TableCell()],
            [TableCell(paras: [Para(runs: [Run("mac-mini | the "), Run("main", italic: true), Run(" one ")]), Para(kind: .check(true), runs: [Run("patched")]), Para()], background: "#FFEEAA"),
             TableCell(paras: [Para(runs: [Run("see "), Run("the page", link: "https://example.com/a|b"), Run(" <br> not a break")])]),
             TableCell(paras: [Para(runs: [Run("{bg=#000000} just text")]), Para(runs: [Run(" leading space")])])],
        ])
        let d = Doc(paras: [Para(runs: [Run("Before")]), Para(kind: .rule), Para(kind: .table(table)), Para(runs: [Run("---")]), Para(runs: [Run("{table} only looks like one")]),
                            Para(runs: [Run("{/table}")]), Para(kind: .table(NoteTable(rows: 1, columns: 2)))])
        XCTAssertEqual(d.markup, """
        Before
        ---
        {table widths="200,120.5,80" heights="0,40"}
        | Server | {center} **Status** |  |
        | {bg=#FFEEAA} mac-mini \\| the *main* one <br>- [x] patched<br> | see [the page](https://example.com/a\\|b) \\<br> not a break | \\{bg=#000000} just text<br>\\ leading space |
        {/table}
        \\---
        \\{table} only looks like one
        \\{/table}
        {table widths="160,160"}
        |  |  |
        {/table}

        """, "the empty last line is the paragraph that always follows a table")
        let back = Doc.parse(d.markup)
        XCTAssertEqual(back, d.tidied)
        XCTAssertEqual(back.paras.count, d.paras.count + 1, "a table at the end is followed by a paragraph to click into")
        // through a note file, and found by search
        let note = NoteFile(title: "t", body: d.markup)
        XCTAssertEqual(NoteFile(yaml: YamlDoc.parse(note.yaml.text), fallbackTitle: "").doc, d.tidied)
        XCTAssertTrue(d.plainText.contains("mac-mini | the main one")); XCTAssertTrue(d.plainText.contains("patched"))
        XCTAssertEqual(Doc(paras: [Para(kind: .table(NoteTable(widths: [100], rows: [[TableCell(paras: [Para(runs: [Run("f", link: Doc.attachmentLink("in cell.png"))])])]])))]).attachmentNames, ["in cell.png"])
    }

    func testATableWrittenByHandOrDamagedStillReads() {
        // no widths, ragged rows, no closing line, capitals, a table in a cell
        let d = Doc.parse("{TABLE}\n| a | b | c |\n| only one |\nno pipes at all\n\n|  | x |")
        guard case .table(let t) = d.paras[0].kind else { return XCTFail("not a table") }
        XCTAssertEqual(t.widths, [160, 160, 160]); XCTAssertEqual(t.rows.count, 4)
        XCTAssertEqual(t.rows.map { $0.map(\.text) }, [["a", "b", "c"], ["only one", "", ""], ["no pipes at all", "", ""], ["", "x", ""]])
        XCTAssertEqual(d.paras.count, 2)
        var nested = NoteTable(rows: 1, columns: 1)
        nested.rows[0][0].paras = [Para(kind: .table(NoteTable(widths: [50], rows: [[TableCell(paras: [Para(runs: [Run("inner")])])]]))), Para(kind: .rule), Para(runs: [Run("after")])]
        XCTAssertEqual(nested.tidied.rows[0][0].paras, [Para(runs: [Run("inner")]), Para(), Para(runs: [Run("after")])], "a cell holds ordinary paragraphs only")
        XCTAssertEqual(NoteTable.color("ffeeaa"), "#FFEEAA"); XCTAssertNil(NoteTable.color("#12")); XCTAssertNil(NoteTable.color("yellow"))
        XCTAssertEqual(NoteTable(widths: [5, 9999], heights: [-3], rows: []).tidied, NoteTable(widths: [30, 1200], heights: [0], rows: [[TableCell(), TableCell()]]))
        XCTAssertEqual(Doc(paras: [Para(kind: .table(NoteTable(rows: 1, columns: 1))), Para(kind: .rule), Para(runs: [Run("x")])]).flattened.paras, [Para(), Para(runs: [Run("x")])])
    }

    func testATablesShapeCanChange() {
        var t = NoteTable(rows: 2, columns: 2)
        t.rows[0][0].paras = [Para(runs: [Run("a")])]; t.rows[1][1].paras = [Para(runs: [Run("d")])]; t.widths = [100, 200]; t.heights = [0, 50]
        t.insertRow(at: 1); t.insertColumn(at: 0)
        XCTAssertEqual(t.rows.map { $0.map(\.text) }, [["", "a", ""], ["", "", ""], ["", "", "d"]])
        XCTAssertEqual(t.widths, [160, 100, 200]); XCTAssertEqual(t.heights, [0, 0, 50])
        t.removeRow(at: 0); t.removeColumn(at: 1)
        XCTAssertEqual(t.rows.map { $0.map(\.text) }, [["", ""], ["", "d"]]); XCTAssertEqual(t.widths, [160, 200]); XCTAssertEqual(t.heights, [0, 50])
        t.resize(rows: 3, columns: 1)
        XCTAssertEqual(t.rows.map { $0.map(\.text) }, [[""], [""], [""]]); XCTAssertEqual(t.widths, [160])
        t.resize(rows: 0, columns: 99)
        XCTAssertEqual(t.rows.count, 1); XCTAssertEqual(t.columns, NoteTable.maxColumns)
        t.resize(rows: 1, columns: 1); t.removeRow(at: 0); t.removeColumn(at: 0)
        XCTAssertEqual(t, t.tidied, "never fewer than one row and one column"); XCTAssertEqual(t.rows.count, 1); XCTAssertEqual(t.columns, 1)
    }

    func testHandWrittenMarkdownIsUnderstood() {
        let d = Doc.parse("Title line\n\n- one\n\t- two\n- [X] three\n**b** and *i*")
        XCTAssertEqual(d.paras.map(\.kind), [.plain, .plain, .bullet, .bullet, .check(true), .plain])
        XCTAssertEqual(d.paras[3].indent, 1)
        XCTAssertEqual(d.paras[5].runs, [Run("b", bold: true), Run(" and "), Run("i", italic: true)])
        XCTAssertEqual(d.plainText, "Title line\n\none\ntwo\nthree\nb and i")
    }
}

final class NamingTests: XCTestCase {
    func testTitlesBecomeFolderNames() {
        XCTAssertEqual(Naming.base("My awesome notes"), "My_awesome_notes")
        XCTAssertEqual(Naming.base("  a / b : c \\ d  "), "a_b_c_d")
        XCTAssertEqual(Naming.base("..hidden"), "hidden")
        XCTAssertEqual(Naming.base("///"), "Untitled")
        XCTAssertEqual(Naming.base("a/b: c?"), "a_b_c?")
        XCTAssertEqual(Naming.base(""), "Untitled")
        XCTAssertEqual(Naming.base(String(repeating: "x", count: 200)).count, 80)
        XCTAssertEqual(Naming.title(fromFolder: "My_work_tab", suffix: Naming.tabSuffix), "My work")
        XCTAssertEqual(Naming.title(fromFolder: "_tab", suffix: Naming.tabSuffix), " tab")
    }

    func testNamesStayUniqueWhateverTheCase() throws {
        let s = try Scratch()
        try FileManager.default.createDirectory(at: s.root.appendingPathComponent("plan_note"), withIntermediateDirectories: true)
        XCTAssertEqual(Naming.unique("Plan", suffix: Naming.noteSuffix, in: s.root), "Plan_2_note")
        try Data().write(to: s.root.appendingPathComponent("Pic.PNG"))
        XCTAssertEqual(Naming.uniqueFile("pic.png", in: s.root), "pic_2.png")
        XCTAssertEqual(Naming.uniqueFile("my file.name.docx", in: s.root), "my_file.name.docx")
        XCTAssertEqual(Naming.uniqueFile("README", in: s.root), "README")
    }

    func testTags() {
        XCTAssertEqual(Tags.parse(" deploy, check list ,#urgent, Deploy,, "), ["deploy", "check list", "urgent"])
    }
}
