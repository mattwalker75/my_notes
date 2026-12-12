// One group of tests per thing added or fixed for version 1.2.0 (Dec 12 2026), core side.
import XCTest
@testable import MyNotesCore

final class Version12Tests: XCTestCase {
    // MARK: - Speed: a note that has not changed is not read again

    func testANoteThatHasNotChangedIsNotReadAgain() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "T")
        let dir = try s.store.createDirectory(title: "d", in: tab)
        var notes: [URL] = []
        for i in 0..<6 { notes.append(try s.store.createNote(title: "note \(i)", in: i < 3 ? tab : dir)) }
        try s.store.saveNote(notes[0], body: "first words", showPictures: false, pictureWidth: 320, keepVersions: 0)
        let lib = s.store.load()
        XCTAssertEqual(lib.all.filter { $0.kind == .note }.count, 6)
        let read = s.store.noteFilesRead

        // loading again, checking a name, sorting, tagging: no note is read again, and the answer is the same
        XCTAssertEqual(s.store.load(), lib)
        _ = s.store.sibling(named: "x", kind: .note, in: dir)
        _ = s.store.tabNamed("x")
        try s.store.sortByName(tab)
        try s.store.setTags(["a"], of: dir)
        XCTAssertEqual(s.store.load().all.map(\.id).sorted(), lib.all.map(\.id).sorted())
        XCTAssertEqual(s.store.noteFilesRead, read)

        // a note the app saves: that one is read again, the others are not
        try s.store.saveNote(notes[1], body: "second", showPictures: false, pictureWidth: 320, keepVersions: 0)
        try s.store.setTags(["x"], of: notes[5])
        let again = s.store.load()
        XCTAssertEqual(s.store.noteFilesRead, read + 2)
        XCTAssertEqual(again.all.first { $0.title == "note 1" }?.text, "second")
        XCTAssertEqual(again.all.first { $0.title == "note 5" }?.tags, ["x"])
        XCTAssertEqual(again.all.first { $0.title == "note 0" }?.text, "first words")

        // a file changed by hand straight away, in place and at the same size (the same file on the disk): still seen
        let file = notes[2].appendingPathComponent(Naming.noteFile)
        let before = try String(contentsOf: file, encoding: .utf8)
        let handle = try FileHandle(forWritingTo: file)
        handle.write(Data(before.replacingOccurrences(of: "note 2", with: "NOTE 2").utf8))
        try handle.close()
        XCTAssertEqual(try Data(contentsOf: file).count, before.utf8.count)
        XCTAssertEqual(s.store.load().all.filter { $0.title == "NOTE 2" }.count, 1, "a change made outside the app is taken in at the next load, as before")

        // moved, renamed, deleted: found where they are now, gone when they are gone
        let steady = s.store.noteFilesRead
        _ = try s.store.move(notes[3], into: tab)
        _ = try s.store.rename(notes[4], to: "other name")
        try s.store.delete(notes[0], allowNonEmpty: false)
        let after = s.store.load()
        XCTAssertEqual(Set(after.all.filter { $0.kind == .note }.map(\.title)), ["note 1", "NOTE 2", "note 3", "other name", "note 5"])
        XCTAssertEqual(after.parent(of: after.all.first { $0.title == "note 3" }!.id)?.title, "T")
        XCTAssertEqual(s.store.noteFilesRead, steady + 2, "the two whose folders moved are read where they are now")
        XCTAssertEqual(s.store.load(), after); XCTAssertEqual(s.store.noteFilesRead, steady + 2)

        // a folder copied by hand has the same id inside: the copy gets its own, written once, and then nothing more is read
        let original = try XCTUnwrap(after.all.first { $0.title == "note 1" })
        try FileManager.default.copyItem(at: original.url, to: original.url.deletingLastPathComponent().appendingPathComponent("Copied_by_hand_note"))
        let withCopy = s.store.load()
        let twins = withCopy.all.filter { $0.title == "note 1" }
        XCTAssertEqual(twins.count, 2); XCTAssertNotEqual(twins[0].id, twins[1].id)
        let settled = s.store.load()
        XCTAssertEqual(settled.all.map(\.id), withCopy.all.map(\.id), "the ids stay the ones written down")
        let quiet = s.store.noteFilesRead
        XCTAssertEqual(s.store.load(), settled); XCTAssertEqual(s.store.noteFilesRead, quiet)
        // another store on the same folder (the app opened again) reads everything once and agrees
        XCTAssertEqual(NotesStore(root: s.root).load(), settled)
    }

    func testDatesAsTheAppWritesThemAreReadTheSameTheQuickWay() {
        for s in ["2026-12-07T15:42:10Z", "2024-02-29T23:59:59Z", "1970-01-01T00:00:00Z", "1999-12-31T23:59:59Z", "2026-02-30T10:00:00Z", "2026-13-01T10:00:00Z",
                  "2026-12-07T24:00:00Z", "2026-12-07T15:42:60Z", "2026-12-07T15:42:10+01:00", "2026-12-07T15:42:10.250Z", "2026-12-07 15:42:10Z",
                  "2026-12-07T15:42:10z", "0000-01-01T00:00:00Z", "2026-1-07T15:42:10Z0", "", "yesterday", "２０２６-12-07T15:42:10Z"] {
            XCTAssertEqual(NoteFile.date(s), NoteFile.stamp.date(from: s), s)
        }
        XCTAssertEqual(NoteFile.date("2026-12-07T15:42:10Z")?.timeIntervalSince1970, 1_796_658_130)
    }

    /// The reader now looks for marks only where one can be; every line must still read exactly as before.
    func testLinesStillReadTheSameWhateverTheyStartWith() {
        let lines = ["plain words", "    indented", "\tindented with a tab", "- bullet", "    - sub bullet", "- [ ] box", "- [x] ticked", "-", "- [ ]", "---", "  ---  ", "----",
                     "{center} middle", "{Right} right", "{center}", "    {right} - [x] all three", "{centre} not a mark", "{ odd", "\\- not a bullet", "\\{center} not a mark",
                     "-no space", "–  an en dash", "\u{00A0}- after a no-break space", "\u{00A0}{center} after a no-break space", " - one space then a bullet", "e\u{0301}- accent first",
                     "{table widths=\"100,100\"}", "| a | b |", "{/table}", "after", "{side-by-side widths=\"100,100\"}", "{column}", "left", "{column}", "- [x] right", "{/side-by-side}", "",
                     "**bold** and *it* and <u>u</u> and [l](https://example.com) and <font size=\"18\">big</font> \\* star"]
        let doc = Doc.parse(lines.joined(separator: "\n"))
        XCTAssertEqual(doc.paras.count, 31)
        XCTAssertEqual(doc.paras[0], Para(runs: [Run("plain words")]))
        XCTAssertEqual(doc.paras[2], Para(indent: 1, runs: [Run("indented with a tab")]))
        XCTAssertEqual(doc.paras[4], Para(kind: .bullet, indent: 1, runs: [Run("sub bullet")]))
        XCTAssertEqual(doc.paras[6], Para(kind: .check(true), runs: [Run("ticked")]))
        XCTAssertEqual(doc.paras[7], Para(kind: .bullet)); XCTAssertEqual(doc.paras[8], Para(kind: .check(false)))
        XCTAssertEqual(doc.paras[9], Para(kind: .rule)); XCTAssertEqual(doc.paras[10], Para(kind: .rule))
        XCTAssertEqual(doc.paras[11], Para(runs: [Run("----")]))
        XCTAssertEqual(doc.paras[12], Para(align: .center, runs: [Run("middle")])); XCTAssertEqual(doc.paras[13], Para(align: .right, runs: [Run("right")]))
        XCTAssertEqual(doc.paras[14], Para(align: .center))
        XCTAssertEqual(doc.paras[15], Para(kind: .check(true), indent: 1, align: .right, runs: [Run("all three")]))
        XCTAssertEqual(doc.paras[16], Para(runs: [Run("{centre} not a mark")])); XCTAssertEqual(doc.paras[17], Para(runs: [Run("{ odd")]))
        XCTAssertEqual(doc.paras[18], Para(runs: [Run("- not a bullet")])); XCTAssertEqual(doc.paras[19], Para(runs: [Run("{center} not a mark")]))
        XCTAssertEqual(doc.paras[20], Para(runs: [Run("-no space")])); XCTAssertEqual(doc.paras[21], Para(runs: [Run("–  an en dash")]))
        XCTAssertEqual(doc.paras[22], Para(runs: [Run("\u{00A0}- after a no-break space")])); XCTAssertEqual(doc.paras[23], Para(runs: [Run("\u{00A0}{center} after a no-break space")]))
        XCTAssertEqual(doc.paras[24], Para(kind: .bullet, runs: [Run("one space then a bullet")]))
        XCTAssertEqual(doc.paras[25], Para(runs: [Run("e\u{0301}- accent first")]))
        guard case .table(let t) = doc.paras[26].kind else { return XCTFail("a table") }
        XCTAssertEqual(t.rows.map { $0.map(\.text) }, [["a", "b"]])
        XCTAssertEqual(doc.paras[27], Para(runs: [Run("after")]))
        guard case .columns(let c) = doc.paras[28].kind else { return XCTFail("things side by side") }
        XCTAssertEqual(c.columns, [[Para(runs: [Run("left")])], [Para(kind: .check(true), runs: [Run("right")])]])
        XCTAssertEqual(doc.paras[29], Para())
        XCTAssertEqual(doc.paras[30].runs, [Run("bold", bold: true), Run(" and "), Run("it", italic: true), Run(" and "), Run("u", underline: true), Run(" and "),
                                            Run("l", link: "https://example.com"), Run(" and "), Run("big", size: 18), Run(" * star")])
        XCTAssertEqual(Doc.parse(doc.markup), doc, "and what is written reads back the same")
    }

    // MARK: - Web addresses in pasted words

    func testOnlyWhatSaysItIsAWebAddressIsTakenForOne() {
        func found(_ s: String) -> [String] { Links.webAddresses(in: s).map { "\((s as NSString).substring(with: $0.range)) → \($0.address)" } }
        XCTAssertEqual(found("https://example.com/a?b=1"), ["https://example.com/a?b=1 → https://example.com/a?b=1"])
        XCTAssertEqual(found("See www.example.com/page. Then (HTTP://Two.example/x), ok"), ["www.example.com/page → https://www.example.com/page", "HTTP://Two.example/x → HTTP://Two.example/x"])
        XCTAssertEqual(found("http://localhost:3030/status and http://192.168.1.5"), ["http://localhost:3030/status → http://localhost:3030/status", "http://192.168.1.5 → http://192.168.1.5"])
        XCTAssertEqual(found("notes.txt, example.com, me@example.com, mailto:me@example.com, e.g. this, 3.5 and file:///tmp/x"), [], "nothing here says it is a web address")
        XCTAssertEqual(found(""), [])
        XCTAssertEqual(Links.loneWebAddress("  https://example.com/x\n"), "https://example.com/x")
        XCTAssertEqual(Links.loneWebAddress("www.example.com"), "https://www.example.com")
        XCTAssertNil(Links.loneWebAddress("see https://example.com/x")); XCTAssertNil(Links.loneWebAddress("https://a.example https://b.example")); XCTAssertNil(Links.loneWebAddress("words"))
    }

    // MARK: - Duplicate

    func testADuplicateIsACopyOfItsOwnRightAfterTheOriginal() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "My work")
        let dir = try s.store.createDirectory(title: "project 1", in: tab)
        let plan = try s.store.createNote(title: "Plan", in: dir)
        try s.store.createNote(title: "Other", in: dir)
        try s.store.saveNote(plan, body: "- [x] first\n- [ ] second", showPictures: true, pictureWidth: 200, keepVersions: 5)
        s.clock = s.clock.addingTimeInterval(3600)
        try s.store.saveNote(plan, body: "- [x] first\n- [ ] second, changed", showPictures: true, pictureWidth: 200, keepVersions: 5)
        XCTAssertEqual(s.store.versions(of: plan).count, 1)
        _ = try s.store.attach(Data([1, 2, 3]), named: "pic.png", to: plan)
        try s.store.setTags(["deploy"], of: plan)
        try s.store.addColorCode(ColorCode(name: "Current work", color: "blue"))
        try s.store.setColorCode("Current work", of: plan)
        let original = try s.store.readNote(plan)

        s.clock = s.clock.addingTimeInterval(3600)
        let copy = try s.store.duplicate(plan)
        XCTAssertEqual(copy.lastPathComponent, "Plan_copy_note")
        var c = try s.store.readNote(copy)
        XCTAssertEqual(c.title, "Plan copy"); XCTAssertNotEqual(c.id, original.id)
        XCTAssertEqual(c.created, s.clock, "the copy was made now"); XCTAssertEqual(c.modified, original.modified, "its words were last changed when the original's were")
        c.id = original.id; c.title = original.title; c.created = original.created
        XCTAssertEqual(c, original, "everything else is the same: text, tags, colour code, pictures")
        XCTAssertEqual(s.store.attachments(of: copy), ["pic.png"], "its attached files came along")
        XCTAssertTrue(s.store.versions(of: copy).isEmpty, "its earlier versions did not: the copy has no past")
        XCTAssertEqual(try s.store.readNote(plan), original, "the original is as it was")
        XCTAssertEqual(s.store.versions(of: plan).count, 1)
        func inside(_ title: String) -> [String] { s.store.load().all.first { $0.title == title }?.children.map(\.title) ?? [] }
        XCTAssertEqual(inside("project 1"), ["Plan", "Plan copy", "Other"], "right after the original")

        // again: another name; and a copy of the copy
        XCTAssertEqual(try s.store.readNote(try s.store.duplicate(plan)).title, "Plan copy 2")
        XCTAssertEqual(try s.store.readNote(try s.store.duplicate(copy)).title, "Plan copy copy")
        XCTAssertEqual(inside("project 1"), ["Plan", "Plan copy 2", "Plan copy", "Plan copy copy", "Other"])

        // a directory: everything in it comes along, each thing with an id of its own
        let dirCopy = try s.store.duplicate(dir)
        XCTAssertEqual(dirCopy.lastPathComponent, "project_1_copy")
        let lib = s.store.load()
        let a = try XCTUnwrap(lib.all.first { $0.title == "project 1" }), b = try XCTUnwrap(lib.all.first { $0.title == "project 1 copy" })
        XCTAssertEqual(lib.tabs[0].children.map(\.title), ["project 1", "project 1 copy"])
        XCTAssertEqual(b.children.map(\.title), a.children.map(\.title), "the same things in the same order, under their own names")
        XCTAssertTrue(Set(a.all.map(\.id)).isDisjoint(with: b.all.map(\.id)))
        XCTAssertEqual(Set(lib.all.map(\.id)).count, lib.all.count, "no id twice anywhere")
        XCTAssertEqual(b.children.first { $0.title == "Plan" }?.colorCode, "Current work")
        XCTAssertTrue(s.store.versions(of: b.children[0].url).isEmpty)
        XCTAssertThrowsError(try s.store.duplicate(tab), "a tab is not duplicated")
    }

    // MARK: - Numbered lists

    func testNumbersAreCountedDownEachListAndStartAgainUnderEachParent() {
        func n(_ items: [(Bool, Int)]) -> [Int] { Doc.listNumbers(items.map { (numbered: $0.0, indent: $0.1) }) }
        XCTAssertEqual(n([(true, 0), (true, 0), (true, 0)]), [1, 2, 3])
        XCTAssertEqual(n([(true, 0), (true, 1), (true, 1), (true, 0), (true, 1), (true, 0)]), [1, 1, 2, 2, 1, 3], "sub-items are numbered under each parent")
        XCTAssertEqual(n([(true, 0), (false, 1), (false, 2), (true, 0)]), [1, 0, 0, 2], "what is further in does not interrupt a list")
        XCTAssertEqual(n([(true, 0), (false, 0), (true, 0)]), [1, 0, 1], "anything else at the same level ends it")
        XCTAssertEqual(n([(true, 1), (true, 1), (false, 0), (true, 1)]), [1, 2, 0, 1])
        XCTAssertEqual(n([(true, 0), (true, 2), (true, 1), (true, 2), (true, 2), (true, 0)]), [1, 1, 1, 1, 2, 2])
        XCTAssertEqual(n([]), [])
    }

    func testANumberedListIsWrittenAsPlainNumbersAndReadsBack() {
        let doc = Doc(paras: [
            Para(runs: [Run("Steps")]),
            Para(kind: .number, runs: [Run("Copy the "), Run("build", bold: true)]),
            Para(kind: .number, indent: 1, runs: [Run("Check disk")]),
            Para(kind: .number, indent: 1, runs: [Run("Check backup")]),
            Para(kind: .bullet, indent: 2, runs: [Run("a bullet further in")]),
            Para(kind: .number, indent: 1),
            Para(kind: .number, runs: [Run("Restart")]),
            Para(kind: .number, align: .center, runs: [Run("centred third")]),
            Para(runs: [Run("1. words that only look like an item")]),
            Para(runs: [Run("12.")]), Para(runs: [Run("3.5 is a number, not an item")]), Para(runs: [Run("2.x")]),
            Para(indent: 1, align: .right, runs: [Run("7. indented and on the right")]),
            Para(kind: .bullet, runs: [Run("1. inside a bullet")]),
            Para(kind: .number, runs: [Run("starts again at one")]),
            Para(kind: .number, runs: [Run(" a space first")]),
            Para(kind: .table(NoteTable(widths: [100, 100], rows: [[
                TableCell(paras: [Para(kind: .number, runs: [Run("in a cell")]), Para(kind: .number, runs: [Run("second | with a bar")])]),
                TableCell(paras: [Para(runs: [Run("1. words")])])]]))),
            Para(kind: .columns(SideBySide(widths: [100, 100], columns: [
                [Para(kind: .number, runs: [Run("left one")]), Para(kind: .number, runs: [Run("left two")])], [Para(kind: .number, runs: [Run("right one")])]]))),
            Para(kind: .number, runs: [Run("after the columns: one again")]),
        ]).tidied
        let markup = doc.markup
        XCTAssertEqual(markup.components(separatedBy: "\n"), [
            "Steps",
            "1. Copy the **build**",
            "    1. Check disk",
            "    2. Check backup",
            "        - a bullet further in",
            "    3. ",
            "2. Restart",
            "{center} 3. centred third",
            "1\\. words that only look like an item",
            "12\\.",
            "3.5 is a number, not an item",
            "2.x",
            "    {right} 7\\. indented and on the right",
            "- 1. inside a bullet",
            "1. starts again at one",
            "2.  a space first",
            "{table widths=\"100,100\"}",
            "| 1. in a cell<br>2. second \\| with a bar | 1\\. words |",
            "{/table}",
            "{side-by-side widths=\"100,100\"}", "{column}", "1. left one", "2. left two", "{column}", "1. right one", "{/side-by-side}",
            "1. after the columns: one again",
        ])
        XCTAssertEqual(Doc.parse(markup), doc, "what is written reads back the same")
        // the numbers themselves are not kept: whatever they say, the items are counted again
        XCTAssertEqual(Doc.parse("7. a\n7. b\n    1. c\n003. d\n3.").markup, "1. a\n2. b\n    1. c\n3. d\n4. ")
        // not items: another mark after the number, digits that are not 0-9, too long a number
        for words in ["1) one", "１. one", "1234567890. one", "1.one", ".1 one", "a. one", "1 . one"] {
            XCTAssertEqual(Doc.parse(words).paras, [Para(runs: [Run(words)])], words)
        }
        // read the first way (a note from before): every such line is ordinary words, and "\\." is a full stop
        let first = Doc.parse(markup, format: 1)
        XCTAssertEqual(first.paras[1], Para(runs: [Run("1. Copy the "), Run("build", bold: true)]))
        XCTAssertEqual(first.paras[2], Para(indent: 1, runs: [Run("1. Check disk")]))
        XCTAssertEqual(first.paras[8], Para(runs: [Run("1. words that only look like an item")]))
        XCTAssertFalse(first.paras.contains { $0.kind == .number })
        XCTAssertEqual(doc.plainText.components(separatedBy: "\n").prefix(3), ["Steps", "Copy the build", "Check disk"], "search looks at an item's words, not its number")
    }

    func testANoteFromBeforeNumberedListsKeepsItsWords() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "T")
        let note = try s.store.createNote(title: "Old", in: tab)
        // as version 1.1.0 wrote it: no "format" line, and lines of words that start with a number and a full stop
        let path = "T_tab/Old_note/note.yaml"
        let body = "body: |2-\n  2. Call the bank\n  5. was the answer\n  - a bullet\n"
        try ("id: \"A1\"\ntitle: \"Old\"\ntags: []\ncreated: \"2026-12-07T15:42:10Z\"\nmodified: \"2026-12-07T15:42:10Z\"\npictures: \"links\"\npicture_width: \"320\"\n" + body)
            .write(to: s.root.appendingPathComponent(path), atomically: true, encoding: .utf8)
        let old = try s.store.readNote(note)
        XCTAssertEqual(old.format, 1)
        let words = [Para(runs: [Run("2. Call the bank")]), Para(runs: [Run("5. was the answer")]), Para(kind: .bullet, runs: [Run("a bullet")])]
        XCTAssertEqual(old.doc.paras, words, "the words are the words they were, numbers and all")
        XCTAssertEqual(s.store.load().all.first { $0.title == "Old" }?.text, "2. Call the bank\n5. was the answer\na bullet")

        // given a colour code and a tag: its text is still written the first way, exactly
        try s.store.addColorCode(ColorCode(name: "Current work", color: "blue"))
        try s.store.setColorCode("Current work", of: note)
        try s.store.setTags(["x"], of: note)
        XCTAssertTrue(s.read(path).hasSuffix(body), s.read(path))
        XCTAssertFalse(s.read(path).contains("format"))
        XCTAssertEqual(try s.store.readNote(note).doc.paras, words)

        // changed in the app (one real numbered item added): now written the new way, the old words still words
        s.clock = s.clock.addingTimeInterval(3600)
        let changed = Doc(paras: words + [Para(kind: .number, runs: [Run("a real item")])])
        try s.store.saveNote(note, body: changed.markup, showPictures: false, pictureWidth: 320, keepVersions: 5)
        XCTAssertTrue(s.read(path).hasSuffix("format: \"2\"\nbody: |2-\n  2\\. Call the bank\n  5\\. was the answer\n  - a bullet\n  1. a real item\n"), s.read(path))
        XCTAssertEqual(try s.store.readNote(note).doc, changed)

        // the version kept from before is still in the first way of writing; restoring it brings the words back as words
        let version = try XCTUnwrap(s.store.versions(of: note).first)
        XCTAssertEqual(s.store.readVersion(version).format, 1)
        XCTAssertEqual(s.store.readVersion(version).doc.paras, words)
        s.clock = s.clock.addingTimeInterval(3600)
        try s.store.restoreVersion(version, of: note, keepVersions: 5)
        XCTAssertEqual(try s.store.readNote(note).doc.paras, words)
        XCTAssertEqual(try s.store.readNote(note).format, 1)
        XCTAssertEqual(s.store.versions(of: note).count, 2)

        // a note made now is in the new way from the start
        XCTAssertEqual(try s.store.readNote(try s.store.createNote(title: "New", in: tab)).format, Doc.currentFormat)
        XCTAssertTrue(s.read("T_tab/New_note/note.yaml").contains("picture_width: \"320\"\nformat: \"2\"\nbody: \"\"\n"), s.read("T_tab/New_note/note.yaml"))
        // a file from a later version of the app still reads (as well as this one can)
        XCTAssertEqual(NoteFile(yaml: YamlDoc.parse("title: \"x\"\nformat: \"3\"\nbody: |2-\n  1. one\n"), fallbackTitle: "").doc.paras, [Para(kind: .number, runs: [Run("one")])])
    }

    // MARK: - Links from one note to another

    func testALinkToANoteIsWrittenWithThatNotesId() {
        let id = "6F2C1A2B-0000-4000-8000-ABCDEF012345"
        XCTAssertEqual(Doc.noteLink(id), "note:" + id)
        XCTAssertEqual(Doc.noteID("note:" + id), id)
        for other in ["https://example.com", "attachments/a.png", "note:", "notes:abc", "Note:abc", nil] { XCTAssertNil(Doc.noteID(other)) }
        let doc = Doc(paras: [Para(runs: [Run("See "), Run("Rollback [steps]", bold: true, link: Doc.noteLink(id)), Run(" and "), Run("the site", link: "https://example.com")]),
                              Para(kind: .table(NoteTable(widths: [100], rows: [[TableCell(paras: [Para(runs: [Run("in a cell", link: Doc.noteLink("B2"))])])]])))]).tidied
        XCTAssertEqual(doc.markup.components(separatedBy: "\n").first, "See **[Rollback \\[steps\\]](note:\(id))** and [the site](https://example.com)")
        XCTAssertEqual(Doc.parse(doc.markup), doc)
        XCTAssertEqual(doc.linkedNoteIDs, [id, "B2"])
        XCTAssertEqual(doc.attachmentNames, [], "a link to a note is not an attached file")
        // read the first way too (version 1.1.0 kept any link it did not know as a link)
        XCTAssertEqual(Doc.parse(doc.markup, format: 1), doc)
    }
}
