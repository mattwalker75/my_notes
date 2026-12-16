// One test per finding of the Dec 13 2026 review (core side).
import XCTest
@testable import MyNotesCore

final class ReviewDec13Tests: XCTestCase {
    /// The names of the copies "as found" in a folder.
    private func asFound(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix("_as-found.yaml") }.sorted()
    }

    /// A note file that reads as ordinary text except for one damaged byte: the app can only guess at it.
    private func damaged(title: String, body: String) -> Data {
        var bytes = Data("id: \"ABC-1\"\ntitle: \"\(title)\"\ntags: []\nbody: |2-\n  \(body)\n".utf8)
        bytes.append(0xFF)
        return bytes
    }

    // MARK: - A file that is not ordinary text is kept as found before anything writes over it

    /// Found: saving a note's text and marking it with a colour kept the file as it was found before writing over a
    /// file that did not read as ordinary text, but Rename, a change of tags and Restore of an earlier version did
    /// not: they wrote the guessed text back, every accented letter and dash in it turned into wrong characters for
    /// good, and nothing kept the bytes as they were. The same for a tab's or a directory's own settings file.
    func testRenamingTaggingAndRestoringKeepAFileThatIsNotOrdinaryTextAsFound() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "T")
        let words = "caf\u{E9} \u{2014} \u{201C}x\u{201D}"
        let bytes = damaged(title: "Kept", body: words)

        // rename
        var note = try s.store.createNote(title: "Kept", in: tab)
        try bytes.write(to: note.appendingPathComponent(Naming.noteFile))
        XCTAssertFalse(s.store.read(note.appendingPathComponent(Naming.noteFile)).sound)
        note = try s.store.rename(note, to: "Renamed")
        var versions = note.appendingPathComponent(Naming.versions)
        XCTAssertEqual(asFound(in: versions).count, 1, "rename")
        XCTAssertEqual(try asFound(in: versions).first.map { try Data(contentsOf: versions.appendingPathComponent($0)) }, bytes)
        XCTAssertEqual(try s.store.readNote(note).title, "Renamed")

        // tags
        note = try s.store.createNote(title: "Tagged", in: tab)
        try bytes.write(to: note.appendingPathComponent(Naming.noteFile))
        try s.store.setTags(["a"], of: note)
        versions = note.appendingPathComponent(Naming.versions)
        XCTAssertEqual(asFound(in: versions).count, 1, "tags")
        XCTAssertEqual(try asFound(in: versions).first.map { try Data(contentsOf: versions.appendingPathComponent($0)) }, bytes)
        XCTAssertEqual(try s.store.readNote(note).tags, ["a"])

        // restoring an earlier version
        note = try s.store.createNote(title: "Restored", in: tab)
        try s.store.saveNote(note, body: "one", showPictures: false, pictureWidth: 320, keepVersions: 20)
        try s.store.saveNote(note, body: "two", showPictures: false, pictureWidth: 320, keepVersions: 20)
        let earlier = try XCTUnwrap(s.store.versions(of: note).first)
        XCTAssertEqual(s.store.readVersion(earlier).body, "one")
        try bytes.write(to: note.appendingPathComponent(Naming.noteFile))
        s.clock += 60
        try s.store.restoreVersion(earlier, of: note, keepVersions: 20)
        versions = note.appendingPathComponent(Naming.versions)
        XCTAssertEqual(asFound(in: versions).count, 1, "restore")
        XCTAssertEqual(try asFound(in: versions).first.map { try Data(contentsOf: versions.appendingPathComponent($0)) }, bytes)
        XCTAssertEqual(try s.store.readNote(note).body, "one")

        // a directory's own settings file has no versions folder: the copy goes beside it
        let dir = try s.store.createDirectory(title: "Caf\u{E9}", in: tab)
        let dirFile = dir.appendingPathComponent(Naming.directoryFile)
        let dirBytes = try XCTUnwrap("id: \"D-1\"\ntitle: \"Caf\u{E9}\"\ntags: []\n".data(using: .windowsCP1252))
        try dirBytes.write(to: dirFile)
        XCTAssertFalse(s.store.read(dirFile).sound)
        try s.store.setTags(["b"], of: dir)
        XCTAssertEqual(asFound(in: dir).count, 1, "a directory's settings file")
        XCTAssertEqual(try asFound(in: dir).first.map { try Data(contentsOf: dir.appendingPathComponent($0)) }, dirBytes)
        XCTAssertTrue(s.store.read(dirFile).sound)
        // …and the copy is not taken for something the directory holds
        let shown = try XCTUnwrap(s.store.load().all.first { $0.id == "D-1" })
        XCTAssertEqual(shown.title, "Caf\u{E9}"); XCTAssertEqual(shown.tags, ["b"]); XCTAssertEqual(shown.children.count, 0)

        // the same for the order of what a tab holds, written when something is made in it
        let tabFile = tab.appendingPathComponent(Naming.tabFile)
        var tabBytes = try Data(contentsOf: tabFile); tabBytes.append(0xFF)
        try tabBytes.write(to: tabFile)
        _ = try s.store.createNote(title: "One more", in: tab)
        XCTAssertEqual(asFound(in: tab).count, 1, "a tab's settings file")
        XCTAssertEqual(try asFound(in: tab).first.map { try Data(contentsOf: tab.appendingPathComponent($0)) }, tabBytes)

        // a file that reads as it should is written as before, with no copy made
        let plain = try s.store.createNote(title: "Plain", in: tab)
        try s.store.setTags(["c"], of: plain)
        _ = try s.store.rename(plain, to: "Plain still")
        XCTAssertEqual(asFound(in: tab).count, 1)
        XCTAssertFalse(s.exists("T_tab/Plain_still_note/versions"))
    }

    /// Found: the copy of a note's file as found is listed with the earlier versions, so the tidying that keeps only
    /// so many versions counted it and removed it for good — in the very save that made it when Settings keeps no
    /// versions, and after a few more versions otherwise. It is the only copy of what was there: it is never removed
    /// to keep to a number, and does not count toward that number.
    func testTheCopyOfAFileAsFoundIsNeverRemovedToKeepToANumberOfVersions() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "T")
        let bytes = damaged(title: "Kept", body: "caf\u{E9}")

        // no versions kept at all: the copy as found stays
        var note = try s.store.createNote(title: "None kept", in: tab)
        try bytes.write(to: note.appendingPathComponent(Naming.noteFile))
        try s.store.saveNote(note, body: "new text", showPictures: false, pictureWidth: 320, keepVersions: 0)
        var versions = note.appendingPathComponent(Naming.versions)
        XCTAssertEqual(asFound(in: versions).count, 1, "with no versions kept")
        XCTAssertEqual(try asFound(in: versions).first.map { try Data(contentsOf: versions.appendingPathComponent($0)) }, bytes)

        // one version kept: later versions come and go, the copy as found stays and is not the one that is counted
        note = try s.store.createNote(title: "One kept", in: tab)
        try bytes.write(to: note.appendingPathComponent(Naming.noteFile))
        try s.store.saveNote(note, body: "first", showPictures: false, pictureWidth: 320, keepVersions: 1)
        for words in ["second", "third", "fourth"] {
            s.clock += 11 * 60
            try s.store.saveNote(note, body: words, showPictures: false, pictureWidth: 320, keepVersions: 1)
        }
        versions = note.appendingPathComponent(Naming.versions)
        XCTAssertEqual(asFound(in: versions).count, 1, "with one version kept")
        XCTAssertEqual(try asFound(in: versions).first.map { try Data(contentsOf: versions.appendingPathComponent($0)) }, bytes)
        // (it is still listed among the earlier versions, with the one ordinary version that is kept)
        var listed = s.store.versions(of: note)
        XCTAssertEqual(listed.count, 2)
        XCTAssertEqual(listed.filter { !$0.url.lastPathComponent.hasSuffix("_as-found.yaml") }.map { s.store.readVersion($0).body }, ["third"])

        // the number in Settings lowered to none: the ordinary versions go, the copy as found stays
        s.store.pruneVersions(of: note, keep: 0)
        listed = s.store.versions(of: note)
        XCTAssertEqual(listed.map(\.url.lastPathComponent), asFound(in: versions))
        XCTAssertEqual(asFound(in: versions).count, 1, "after the number was lowered")

        // the person can still remove it: to the Trash
        try s.store.deleteVersion(try XCTUnwrap(listed.first))
        XCTAssertEqual(asFound(in: versions).count, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: s.trashed.path).filter { $0.hasSuffix("_as-found.yaml") }.count, 1)
    }

    // MARK: - The same letters can mean two things

    /// Found: a save was skipped whenever the text handed in was letter for letter what the file held. But in a
    /// note file from before numbered lists "1. Milk" is those words, and a real numbered item "Milk" is written
    /// with the very same letters: turned into a list, the note was never written, and came back as plain words.
    /// Restore had the same blind spot the other way round.
    func testTheSameLettersMeaningSomethingElseAreStillSavedAndRestored() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "T")
        let head = "id: \"A1\"\ntitle: \"Old\"\ntags: []\ncreated: \"2026-12-07T15:42:10Z\"\nmodified: \"2026-12-07T15:42:10Z\"\npictures: \"links\"\npicture_width: \"320\"\n"
        let asWords = [Para(runs: [Run("1. Milk")])], asAList = [Para(kind: .number, runs: [Run("Milk")])]

        // as version 1.1.0 wrote it: no "format" line, the words "1. Milk"
        let note = try s.store.createNote(title: "Old", in: tab)
        let path = "T_tab/Old_note/note.yaml"
        try (head + "body: |2-\n  1. Milk\n").write(to: s.root.appendingPathComponent(path), atomically: true, encoding: .utf8)
        XCTAssertEqual(try s.store.readNote(note).doc.paras, asWords)
        // the line made a real numbered item: the same letters, and it has to be written all the same
        s.clock += 3600
        let list = Doc(paras: asAList)
        XCTAssertEqual(list.markup, "1. Milk")
        XCTAssertTrue(try s.store.saveNote(note, body: list.markup, showPictures: false, pictureWidth: 320, keepVersions: 5), "written")
        XCTAssertTrue(s.read(path).hasSuffix("format: \"3\"\nbody: |2-\n  1. Milk\n"), s.read(path))
        XCTAssertEqual(try s.store.readNote(note).doc.paras, asAList)
        // what it said before is kept as an earlier version, still read as the words it was
        XCTAssertEqual(s.store.versions(of: note).map { s.store.readVersion($0).doc.paras }, [asWords])
        // saved again with nothing changed: nothing is written
        let written = s.read(path)
        s.clock += 3600
        XCTAssertFalse(try s.store.saveNote(note, body: list.markup, showPictures: false, pictureWidth: 320, keepVersions: 5))
        XCTAssertEqual(s.read(path), written)

        // a note from before whose text means the same either way is not written just for that
        let plain = try s.store.createNote(title: "Plain", in: tab)
        let plainPath = "T_tab/Plain_note/note.yaml"
        try (head.replacingOccurrences(of: "A1", with: "A2").replacingOccurrences(of: "Old", with: "Plain") + "body: |2-\n  just words\n")
            .write(to: s.root.appendingPathComponent(plainPath), atomically: true, encoding: .utf8)
        let before = s.read(plainPath)
        XCTAssertFalse(try s.store.saveNote(plain, body: "just words", showPictures: false, pictureWidth: 320, keepVersions: 5))
        XCTAssertEqual(s.read(plainPath), before)

        // restoring: the note now holds a numbered item, an earlier version holds the words "1. Milk" — the same letters
        let other = try s.store.createNote(title: "Other", in: tab)
        let otherFile = other.appendingPathComponent(Naming.noteFile)
        let versions = other.appendingPathComponent(Naming.versions)
        try FileManager.default.createDirectory(at: versions, withIntermediateDirectories: true)
        let was = head.replacingOccurrences(of: "A1", with: "A3").replacingOccurrences(of: "Old", with: "Other")
        try (was + "body: |2-\n  1. Milk\n").write(to: versions.appendingPathComponent("2026-12-07_15-42-10.yaml"), atomically: true, encoding: .utf8)
        try (was + "format: \"2\"\nbody: |2-\n  1. Milk\n").write(to: otherFile, atomically: true, encoding: .utf8)
        XCTAssertEqual(try s.store.readNote(other).doc.paras, asAList)
        let earlier = try XCTUnwrap(s.store.versions(of: other).first)
        XCTAssertEqual(s.store.readVersion(earlier).doc.paras, asWords)
        try s.store.restoreVersion(earlier, of: other, keepVersions: 5)
        XCTAssertEqual(try s.store.readNote(other).doc.paras, asWords, "the words came back as words")
        XCTAssertEqual(try s.store.readNote(other).format, 1)
        XCTAssertEqual(s.store.versions(of: other).count, 2, "what the note said is kept as a version first")
        // restoring a version that says the same as the note does nothing
        let count = s.store.versions(of: plain).count
        try FileManager.default.createDirectory(at: plain.appendingPathComponent(Naming.versions), withIntermediateDirectories: true)
        try before.write(to: plain.appendingPathComponent(Naming.versions).appendingPathComponent("2026-12-07_15-42-10.yaml"), atomically: true, encoding: .utf8)
        try s.store.restoreVersion(try XCTUnwrap(s.store.versions(of: plain).first), of: plain, keepVersions: 5)
        XCTAssertEqual(s.read(plainPath), before)
        XCTAssertEqual(s.store.versions(of: plain).count, count + 1)
    }

    // MARK: - A size no text can have

    /// Found: a size in a note file too large to be a whole number (or "inf"), as only a file changed or damaged
    /// outside the app can hold, stopped the whole app the first time that note's text was written — ticking one
    /// of its checkboxes was enough. Such a size is now left out when the file is read, and writing a number can
    /// no longer stop the app whatever the number.
    func testASizeNoTextCanHaveIsLeftOutAndTheNoteIsStillWritten() {
        for size in ["1e30", "inf", "-inf", "nan", "1e400", "0", "-12", "99999", "9223372036854775808"] {
            let doc = Doc.parse("- [ ] call <font size=\"\(size)\">x</font>")
            XCTAssertEqual(doc.paras, [Para(kind: .check(false), runs: [Run("call x")])], size)
            XCTAssertEqual(doc.markup, "- [ ] call x", size)
            // the typeface named with it is kept
            let named = Doc.parse("<font face=\"Georgia\" size=\"\(size)\">x</font>")
            XCTAssertEqual(named.paras, [Para(runs: [Run("x", face: "Georgia")])], size)
            XCTAssertEqual(named.markup, "<font face=\"Georgia\">x</font>", size)
        }
        // sizes a text can have are read and written as before
        for (size, value) in [("18", 18.0), ("12.5", 12.5), ("200", 200.0), ("1", 1.0), ("2000", 2000.0)] {
            let doc = Doc.parse("<font size=\"\(size)\">x</font>")
            XCTAssertEqual(doc.paras, [Para(runs: [Run("x", size: value)])], size)
            XCTAssertEqual(doc.markup, "<font size=\"\(size)\">x</font>", size)
        }
        // text made in the app with such a size (it should never be) is still written, not the end of the app
        for value in [1e30, Double.infinity, -Double.infinity, Double.nan, 9.3e18] {
            XCTAssertTrue(Doc(paras: [Para(runs: [Run("x", size: value)])]).markup.hasSuffix(">x</font>"))
        }
        XCTAssertEqual(Doc.number(18), "18"); XCTAssertEqual(Doc.number(-3), "-3"); XCTAssertEqual(Doc.number(12.5), "12.5")
        XCTAssertEqual(Doc.number(1e30), "1e+30"); XCTAssertEqual(Doc.number(.infinity), "inf")
    }

    // MARK: - Words that look like a line across the page, or like the start of a table

    /// Found: three dashes typed as words were kept as words only when the paragraph was exactly "---". With a
    /// space or a tab after them, or a non-breaking space before them (as text pasted from a web page has), the
    /// paragraph came back as a line across the page; and a non-breaking space followed by "{table}" swallowed
    /// the rest of the note into a table. The reader looks at a line with every kind of blank taken off both
    /// ends; the writer now does the same before deciding what needs a backslash.
    func testWordsThatOnlyLookLikeALineAcrossOrATableComeBackAsTheWords() throws {
        let nb = "\u{A0}", wide = "\u{3000}", thin = "\u{2009}"
        let dashes = ["--- ", "---\t", "---  \t ", nb + "---", "---" + nb, nb + "---" + nb, wide + "---" + thin, " ---", "\t---", " --- ", "---"]
        let braces = [nb + "{table}", nb + "{table widths=\"100\"}", wide + "{TABLE}" + nb, nb + "{side-by-side}", thin + "{side-by-side widths=\"1,2\"} ",
                      nb + "{/table}", nb + "{column}", nb + "{/side-by-side}", nb + "{center} x", " {table}", "{table} ", "{table}"]
        for words in dashes + braces {
            let name = words.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " ")
            for indent in [0, 2] {
                // alone, and with paragraphs after it that a table would have taken for its rows
                let d = Doc(paras: [Para(indent: indent, runs: [Run(words)]), Para(runs: [Run("next")]), Para(runs: [Run("| a | b |")])])
                XCTAssertEqual(Doc.parse(d.markup), d, name)
                XCTAssertEqual(Doc.parse(Doc(paras: [d.paras[0]]).markup).paras, [d.paras[0]], name)
            }
            // in a column of things side by side, where "{column}" and "{/side-by-side}" are marks too, and in a table cell
            let side = Doc(paras: [Para(kind: .columns(SideBySide(widths: [220, 220], columns: [[Para(runs: [Run(words)]), Para(runs: [Run("after")])], [Para(runs: [Run(words)])]]))),
                                   Para(runs: [Run("below")])])
            XCTAssertEqual(Doc.parse(side.markup), side, name)
            let table = Doc(paras: [Para(kind: .table(NoteTable(widths: [200, 200], heights: [0], rows: [[TableCell(paras: [Para(runs: [Run(words)])]), TableCell(paras: [Para(runs: [Run("x")]), Para(runs: [Run(words)])])]]))),
                                    Para(runs: [Run("below")])])
            XCTAssertEqual(Doc.parse(table.markup), table, name)
            // styled words never looked like a mark, and still don't
            let bold = Doc(paras: [Para(runs: [Run(words, bold: true)]), Para(runs: [Run("next")])])
            XCTAssertEqual(Doc.parse(bold.markup), bold, name)
        }
        // one backslash is all it takes, at the very start of the words
        XCTAssertEqual(Doc(paras: [Para(runs: [Run("--- ")])]).markup, "\\--- ")
        XCTAssertEqual(Doc(paras: [Para(indent: 1, runs: [Run(nb + "---")])]).markup, "    \\" + nb + "---")
        XCTAssertEqual(Doc(paras: [Para(runs: [Run(nb + "{table}")])]).markup, "\\" + nb + "{table}")
        XCTAssertEqual(Doc(paras: [Para(runs: [Run("---")])]).markup, "\\---")
        XCTAssertEqual(Doc(paras: [Para(runs: [Run(" ---")])]).markup, "\\ ---")
        XCTAssertEqual(Doc(paras: [Para(runs: [Run("{table}")])]).markup, "\\{table}")
        // other words are written as they always were
        for words in ["-- ", "----", "--- x", nb + "x", "x" + nb, "a {table}", nb + "- x", nb] {
            XCTAssertEqual(Doc(paras: [Para(runs: [Run(words)])]).markup, words)
            XCTAssertEqual(Doc.parse(words).paras, [Para(runs: [Run(words)])])
        }
        // and what is in the files already means what it meant: a line across, with or without blanks around it
        for line in ["---", "  ---  ", "\t---", nb + "---", "--- "] { XCTAssertEqual(Doc.parse(line).paras, [Para(kind: .rule)]) }
        XCTAssertEqual(Doc.parse("\\---").paras, [Para(runs: [Run("---")])])

        // through a note file and back
        let s = try Scratch()
        let note = try s.store.createNote(title: "N", in: try s.store.createTab(title: "T"))
        let d = Doc(paras: (dashes + braces).map { Para(runs: [Run($0)]) } + [Para(runs: [Run("the end")])])
        try s.store.saveNote(note, body: d.markup, showPictures: false, pictureWidth: 320, keepVersions: 0)
        XCTAssertEqual(try s.store.readNote(note).doc, d)
    }

    // MARK: - A backslash at the end of a table cell

    /// Found: a table cell whose words end with a backslash (a Windows path, "C:\\Temp\\") came back with a space
    /// added. In the file the backslash is doubled and then comes the space that belongs to the cell's "|" mark;
    /// the reader took that for a space kept by a backslash, without looking whether the backslash was itself
    /// one that had been kept by another.
    func testATableCellEndingInABackslashComesBackWithoutAnAddedSpace() {
        let bs = "\\"
        for words in ["C:" + bs + "Temp" + bs, bs, bs + bs, bs + bs + bs, "a" + bs + " ", "a" + bs + "  ", " ", "x ", "x  ", " x", bs + " " + bs, "a|" + bs] {
            let name = words.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " ")
            for background in [nil, "#FFEEAA"] {
                // as the only cell, the first, the last, and as the last of two paragraphs in a cell
                let cell = TableCell(paras: [Para(runs: [Run(words)])], background: background)
                let two = TableCell(paras: [Para(runs: [Run("above")]), Para(runs: [Run(words)])], background: background)
                for row in [[cell], [cell, TableCell(paras: [Para(runs: [Run("x")])])], [TableCell(), cell], [two, cell, two]] {
                    let d = Doc(paras: [Para(kind: .table(NoteTable(widths: Array(repeating: 200, count: row.count), heights: [0], rows: [row]))), Para()])
                    XCTAssertEqual(Doc.parse(d.markup), d, name + " / " + d.markup)
                }
            }
        }
        // as it is in the file: each backslash doubled, then the mark's own space
        let path = Doc(paras: [Para(kind: .table(NoteTable(widths: [200], heights: [0], rows: [[TableCell(paras: [Para(runs: [Run("C:" + bs + "Temp" + bs)])])]]))), Para()])
        XCTAssertEqual(path.markup.components(separatedBy: "\n")[1], "| C:" + bs + bs + "Temp" + bs + bs + " |")
        // a space kept by a backslash at the end of a cell written by hand is still kept
        let byHand = Doc.parse("{table widths=\"200,200\"}\n| x" + bs + " | y" + bs + bs + bs + " |\n{/table}")
        guard case .table(let t)? = byHand.paras.first?.kind else { return XCTFail("no table") }
        XCTAssertEqual(t.rows[0].map(\.text), ["x ", "y" + bs + " "])
    }

    // MARK: - The links to an attached file, wherever they are

    /// Found: when an attached file of a note that is not in the main editor was deleted, its links were taken out
    /// of the note's paragraphs only. A table and things side by side keep their words in cells and columns, so a
    /// link or a picture there stayed in the note, pointing at a file that had gone to the Trash.
    func testTheLinksToAnAttachedFileAreTakenOutOfTablesAndColumnsToo() {
        let link = Doc.attachmentLink("My Photo.png"), other = Doc.attachmentLink("plan.docx")
        func paras(_ with: Bool) -> [Para] {
            [Para(kind: .bullet, runs: [Run("see ")] + (with ? [Run("the photo", link: link)] : []) + [Run(" and "), Run("the plan", link: other)])]
        }
        func doc(_ with: Bool) -> Doc {
            let cell = TableCell(paras: paras(with) + [Para(runs: with ? [Run("My Photo.png", link: link)] : [])], background: "#FFEEAA")
            let table = Para(kind: .table(NoteTable(widths: [200, 200], heights: [0, 0], rows: [[TableCell(paras: [Para(runs: [Run("plain")])]), cell], [cell, TableCell()]])))
            let side = Para(kind: .columns(SideBySide(widths: [220, 220], columns: [paras(with) + [table, Para()], [Para(runs: [Run("web", link: "https://example.com/My%20Photo.png")])] + paras(with)])))
            return Doc(paras: paras(with) + [table, Para(runs: [Run("between")]), side, Para(runs: (with ? [Run("again", bold: true, link: link)] : []) + [Run("the end")])])
        }
        var d = doc(true)
        XCTAssertEqual(d.attachmentNames, ["My Photo.png", "plan.docx"])
        // capitals ignored, as the Mac's disks do
        XCTAssertTrue(d.removeLinks(toFile: "my photo.PNG"))
        XCTAssertEqual(d, doc(false))
        XCTAssertEqual(d.attachmentNames, ["plan.docx"], "the other file's links stay, and the web address that only looks alike")
        // nothing left to take out: nothing changes
        XCTAssertFalse(d.removeLinks(toFile: "My Photo.png"))
        XCTAssertEqual(d, doc(false))
        // …and it reads back the same from the file
        XCTAssertEqual(Doc.parse(d.markup), d.tidied)
    }
}
