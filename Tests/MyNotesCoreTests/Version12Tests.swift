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
}
