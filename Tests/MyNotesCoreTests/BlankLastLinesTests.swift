// Empty lines at the end of a note are part of the note (Matt, Dec 15 2026: "when you press Enter and just leave
// the blank line at the bottom of the note, it will end up disappearing if I click to another note and go back").
// The file keeps them with YAML's own "keep" mark (`body: |2+`); a note that does not end with one is written
// exactly as before (`body: |2-`).
import XCTest
@testable import MyNotesCore

final class BlankLastLinesTests: XCTestCase {
    private func through(_ body: String) -> String {
        NoteFile(yaml: YamlDoc.parse(NoteFile(title: "t", body: body).yaml.text), fallbackTitle: "").body
    }

    func testEmptyLinesAtTheEndOfANoteAreWrittenAndReadBackOneForOne() {
        for n in 1...4 {
            let body = "abc" + String(repeating: "\n", count: n)
            var y = YamlDoc(); y["body"] = .block(body)
            // the keep mark, the text, and one empty line fewer than the text ends with: YAML's own line break after
            // the last line of text is the first of them (so any YAML tool reads the same text)
            XCTAssertEqual(y.text, "body: |2+\n  abc\n" + String(repeating: "\n", count: n - 1), "\(n)")
            XCTAssertEqual(YamlDoc.parse(y.text).string("body"), body, "\(n) empty lines at the end come back as \(n)")
            XCTAssertEqual(through(body), body)
            XCTAssertEqual(NoteFile(title: "t", body: body).doc.paras.count, 1 + n, "the text and an empty paragraph for each")
        }
    }

    func testABlockThatEndsWithEmptyLinesReadsTheSameWhenAnotherKeyFollowsIt() {
        for n in 0...4 {
            var y = YamlDoc()
            y["body"] = .block("first\n\n  indented" + String(repeating: "\n", count: n))
            y["after"] = .string("still read")
            XCTAssertEqual(YamlDoc.parse(y.text), y, y.text)
        }
    }

    func testATextOfNothingButEmptyLinesIsKept() {
        for n in 1...4 {
            let body = String(repeating: "\n", count: n)
            var y = YamlDoc(); y["body"] = .block(body)
            XCTAssertEqual(y.text, "body: |2+\n" + String(repeating: "\n", count: n), "\(n)")
            XCTAssertEqual(YamlDoc.parse(y.text).string("body"), body)
            y["after"] = .string("x")
            XCTAssertEqual(YamlDoc.parse(y.text), y, y.text)
            XCTAssertEqual(through(body), body)
        }
        // one empty paragraph is no text at all, as before
        var e = YamlDoc(); e["body"] = .block("")
        XCTAssertEqual(e.text, "body: \"\"\n")
    }

    func testANoteThatDoesNotEndWithAnEmptyLineIsWrittenExactlyAsBefore() {
        var y = YamlDoc(); y["body"] = .block("abc\n\n    def\nlast")
        XCTAssertEqual(y.text, "body: |2-\n  abc\n\n      def\n  last\n")
        XCTAssertEqual(YamlDoc.parse(y.text).string("body"), "abc\n\n    def\nlast")
        let note = NoteFile(id: "A1", title: "Plan", format: 2, body: "one\ntwo")
        XCTAssertTrue(note.yaml.text.hasSuffix("format: \"2\"\nbody: |2-\n  one\n  two\n"), note.yaml.text)
    }

    func testControlCharactersAndLinesOfOnlySpacesAreStillCleanedAtTheEnd() {
        var y = YamlDoc(); y["body"] = .block("a\u{0}b\r\nc\n   \n\u{7F}\n")
        XCTAssertEqual(y.text, "body: |2+\n  ab\n  c\n\n\n")
        XCTAssertEqual(YamlDoc.parse(y.text).string("body"), "ab\nc\n\n\n")
    }

    /// What a copy of the app from before this change reads: its reader has understood the keep mark since the
    /// first version, and a note's text is the last thing in its file, so it gets the very same text.
    func testAFileWithTheKeepMarkReadsTheSameWithTheReaderOfBefore() {
        for n in 1...3 {
            let body = "abc" + String(repeating: "\n", count: n)
            var y = YamlDoc(); y["title"] = .string("t"); y["body"] = .block(body)
            XCTAssertEqual(BlankLastLinesTests.readerOfBefore(y.text)["body"], body, "\(n)")
        }
    }

    /// The block reading of Yaml.swift as it was from the first version until Dec 15 2026 (only what a note file
    /// written by the app needs).
    static func readerOfBefore(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        let lines = text.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i]; i += 1
            guard !line.isEmpty, !line.hasPrefix(" "), let colon = line.range(of: ": ") else { continue }
            let key = String(line[..<colon.lowerBound]), rest = String(line[colon.upperBound...])
            guard rest.hasPrefix("|") else { out[key] = rest; continue }
            let indent = 2, keep = rest.contains("+")
            var block: [String] = []
            while i < lines.count {
                let l = lines[i]
                if l.allSatisfy({ $0 == " " }) { block.append(""); i += 1; continue }
                if l.prefix(while: { $0 == " " }).count < indent { break }
                block.append(String(l.dropFirst(indent))); i += 1
            }
            if !keep { while block.last == "" { block.removeLast() } }
            out[key] = block.joined(separator: "\n")
        }
        return out
    }

    // MARK: - saving

    func testAddingOrTakingAwayAnEmptyLineAtTheEndIsSavedAndTheSameTextIsNot() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "Work")
        let note = try s.store.createNote(title: "Plan", in: tab)
        XCTAssertTrue(try s.store.saveNote(note, body: "abc", showPictures: false, pictureWidth: 320, keepVersions: 5))
        for body in ["abc\n", "abc\n\n", "abc\n\n\n", "abc\n", "abc"] {
            s.clock += 3600
            XCTAssertTrue(try s.store.saveNote(note, body: body, showPictures: false, pictureWidth: 320, keepVersions: 5), "\(body.debugDescription) is a change")
            XCTAssertEqual(try s.store.readNote(note).body, body)
            let file = s.read("Work_tab/Plan_note/note.yaml")
            // the same text again, as a note opened and left hands it in: nothing is written, no earlier version kept
            let versions = s.store.versions(of: note).count
            s.clock += 3600
            XCTAssertFalse(try s.store.saveNote(note, body: try s.store.readNote(note).doc.markup, showPictures: false, pictureWidth: 320, keepVersions: 5))
            XCTAssertEqual(s.read("Work_tab/Plan_note/note.yaml"), file)
            XCTAssertEqual(s.store.versions(of: note).count, versions)
        }
        // the earlier versions keep their empty lines too, and bring them back
        let kept = s.store.versions(of: note).map { s.store.readVersion($0).body }
        XCTAssertTrue(kept.contains("abc\n\n\n"), "\(kept)")
        let three = try XCTUnwrap(s.store.versions(of: note).first { s.store.readVersion($0).body == "abc\n\n\n" })
        s.clock += 3600
        try s.store.restoreVersion(three, of: note, keepVersions: 5)
        XCTAssertEqual(try s.store.readNote(note).body, "abc\n\n\n")
        XCTAssertEqual(try s.store.readNote(note).doc.paras.count, 4)
    }

    func testADuplicateKeepsTheEmptyLinesAtTheEnd() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "Work")
        let note = try s.store.createNote(title: "Plan", in: tab)
        try s.store.saveNote(note, body: "abc\n\n", showPictures: false, pictureWidth: 320, keepVersions: 5)
        let copy = try s.store.duplicate(note)
        XCTAssertEqual(try s.store.readNote(copy).body, "abc\n\n")
    }

    /// A table is always followed by a paragraph to click into. That paragraph is an empty line at the end of the
    /// text: it must be written once and read back once, not one more each time the note is saved and opened.
    func testANoteEndingInATableDoesNotGainAnEmptyLineEachTimeItIsSavedAndOpened() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "Work")
        let note = try s.store.createNote(title: "Plan", in: tab)
        let doc = Doc(paras: [Para(runs: [Run("above")]), Para(kind: .table(NoteTable(rows: 2, columns: 2)))])
        XCTAssertTrue(try s.store.saveNote(note, body: doc.markup, showPictures: false, pictureWidth: 320, keepVersions: 5))
        let file = s.read("Work_tab/Plan_note/note.yaml")
        for _ in 0..<3 {
            let read = try s.store.readNote(note).doc
            XCTAssertEqual(read, doc.tidied)
            XCTAssertEqual(read.paras.count, 3, "above, the table, the paragraph after it")
            s.clock += 3600
            XCTAssertFalse(try s.store.saveNote(note, body: read.markup, showPictures: false, pictureWidth: 320, keepVersions: 5))
        }
        XCTAssertEqual(s.read("Work_tab/Plan_note/note.yaml"), file)
        // a note written before, without the paragraph after the table, reads the same
        let before = file.replacingOccurrences(of: "body: |2+\n", with: "body: |2-\n")
        XCTAssertNotEqual(before, file)
        XCTAssertEqual(NoteFile(yaml: YamlDoc.parse(before), fallbackTitle: "").doc, doc.tidied)
        // and an empty line typed after the paragraph after the table is one more, kept
        var more = doc.tidied; more.paras.append(Para())
        s.clock += 3600
        XCTAssertTrue(try s.store.saveNote(note, body: more.markup, showPictures: false, pictureWidth: 320, keepVersions: 5))
        XCTAssertEqual(try s.store.readNote(note).doc.paras.count, 4)
    }

    // MARK: - a second look (Dec 15 2026)

    /// The block writing of Yaml.swift as it was until Dec 15 2026 (what every earlier copy of the app writes).
    static func writerOfBefore(_ key: String, _ s: String) -> String {
        var t = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        t.unicodeScalars.removeAll { ($0.value < 0x20 && $0 != "\n" && $0 != "\t") || $0.value == 0x7F || $0.value == 0x85 || $0.value == 0x2028 || $0.value == 0x2029 }
        var lines = t.components(separatedBy: "\n").map { $0.utf8.allSatisfy { $0 == 0x20 } ? "" : $0 }
        while lines.last == "" { lines.removeLast() }
        if lines.isEmpty { return "\(key): \"\"\n" }
        return "\(key): |2-\n" + lines.map { $0.isEmpty ? "\n" : "  \($0)\n" }.joined()
    }

    /// A whole note file as an earlier copy of the app wrote it.
    static func fileOfBefore(_ note: NoteFile) -> String {
        var y = note.yaml; y["body"] = nil
        return y.text + writerOfBefore("body", note.body)
    }

    /// The last paragraph of a note, of every kind there is.
    static let endings: [(name: String, para: Para)] = [
        ("words", Para(runs: [Run("abc")])),
        ("a list item", Para(kind: .bullet, runs: [Run("milk")])),
        ("an empty list item", Para(kind: .bullet)),
        ("a ticked box", Para(kind: .check(true), runs: [Run("done")])),
        ("an empty box", Para(kind: .check(false))),
        ("a numbered item", Para(kind: .number, indent: 1, runs: [Run("two")])),
        ("a table", Para(kind: .table(NoteTable(rows: 2, columns: 2)))),
        ("things side by side", Para(kind: .columns(SideBySide(columns: 2)))),
        ("a line across the page", Para(kind: .rule)),
        ("an indented line", Para(indent: 2, runs: [Run("in")])),
        ("a centred empty line", Para(align: .center)),
        ("a right-aligned line", Para(align: .right, runs: [Run("r")])),
        ("an indented empty line", Para(indent: 1)),
    ]

    /// The text as its file holds it: an empty line has no indentation there (a line of only spaces is an empty
    /// line, as it always was).
    static func asFileHoldsIt(_ doc: Doc) -> Doc {
        Doc(paras: doc.tidied.paras.map { $0.kind == .plain && $0.runs.isEmpty && $0.align == .left ? Para() : $0 })
    }

    func testEveryKindOfLastParagraphWithEmptyLinesAfterItComesBackExactly() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "Work")
        for (name, last) in BlankLastLinesTests.endings {
            for n in [0, 1, 2, 5] {
                let doc = Doc(paras: [Para(runs: [Run("first")]), last] + Array(repeating: Para(), count: n))
                let want = BlankLastLinesTests.asFileHoldsIt(doc)
                let what = "\(name) and \(n) empty lines"
                XCTAssertEqual(Doc.parse(doc.markup), doc.tidied, what)
                XCTAssertEqual(through(doc.markup), Yaml.cleanBlock(doc.markup), what)
                XCTAssertEqual(NoteFile(title: "t", format: 2, body: through(doc.markup)).doc, want, what)
                // the whole way: saved, read, saved again as read (as a note opened and left hands it in)
                let note = try s.store.createNote(title: "\(name) \(n)", in: tab)
                s.clock += 3600
                XCTAssertTrue(try s.store.saveNote(note, body: doc.markup, showPictures: false, pictureWidth: 320, keepVersions: 5), what)
                let file = try String(contentsOf: note.appendingPathComponent("note.yaml"), encoding: .utf8)
                for _ in 0..<3 {
                    let read = try s.store.readNote(note).doc
                    XCTAssertEqual(read, want, what)
                    s.clock += 3600
                    XCTAssertFalse(try s.store.saveNote(note, body: read.markup, showPictures: false, pictureWidth: 320, keepVersions: 5), what)
                }
                XCTAssertEqual(try String(contentsOf: note.appendingPathComponent("note.yaml"), encoding: .utf8), file, what)
                XCTAssertEqual(s.store.versions(of: note).count, 0, what)
                // with nothing after it, the note's text is written exactly as before (a table and things side by
                // side always have the paragraph after them, so their text ends with an empty line)
                // (an indented empty line is an empty line in the file, so it ends the text with one too)
                var y = YamlDoc(); y["body"] = .block(doc.markup)
                let before = BlankLastLinesTests.writerOfBefore("body", doc.markup), clean = Yaml.cleanBlock(doc.markup)
                if n == 0, !clean.hasSuffix("\n") { XCTAssertEqual(y.text, before, what) }
                if n == 0, clean.hasSuffix("\n"), !clean.hasSuffix("\n\n") {
                    XCTAssertEqual(y.text, before.replacingOccurrences(of: "body: |2-\n", with: "body: |2+\n"), what)
                }
            }
        }
    }

    /// A note file an earlier copy of the app wrote: read and written again unchanged it is the same bytes, and
    /// handing in the same text (or only another picture setting) is not a change of its text.
    func testAFileWrittenBeforeIsReadAndWrittenAgainByteForByte() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "Work")
        for (name, last) in BlankLastLinesTests.endings {
            let doc = Doc(paras: [Para(runs: [Run("first")]), Para(), last])
            let note = try s.store.createNote(title: name, in: tab)
            let old = NoteFile(id: "ID-\(name.count)", title: name, created: s.clock, modified: s.clock, format: 2, body: doc.markup)
            let bytes = BlankLastLinesTests.fileOfBefore(old)
            XCTAssertTrue(bytes.contains("body: |2-\n"), name)
            try bytes.write(to: note.appendingPathComponent("note.yaml"), atomically: true, encoding: .utf8)
            let read = try s.store.readNote(note)
            // (an earlier copy dropped empty lines at the end: an indented empty line last is not in its file)
            let held = try XCTUnwrap(YamlDoc.parse(BlankLastLinesTests.writerOfBefore("body", doc.markup)).string("body"))
            XCTAssertEqual(read.body, held, name)
            XCTAssertEqual(read.doc, Doc.parse(held), name)
            // what was read, written again: the same bytes
            XCTAssertEqual(read.yaml.text, bytes, name)
            // the same text handed in (a note ending in a table or things side by side comes with the empty
            // paragraph after it, which such a file does not have): nothing written, no earlier version
            s.clock += 3600
            XCTAssertFalse(try s.store.saveNote(note, body: read.doc.markup, showPictures: false, pictureWidth: 320, keepVersions: 5), name)
            XCTAssertEqual(try String(contentsOf: note.appendingPathComponent("note.yaml"), encoding: .utf8), bytes, name)
            // only the pictures switched on: written, but the text did not change, so no earlier version is kept
            s.clock += 3600
            XCTAssertTrue(try s.store.saveNote(note, body: read.doc.markup, showPictures: true, pictureWidth: 320, keepVersions: 5), name)
            XCTAssertEqual(s.store.versions(of: note).count, 0, "\(name): no earlier version for a picture setting")
            XCTAssertEqual(try s.store.readNote(note).doc, read.doc, name)
        }
    }

    /// Files a person wrote by hand: what each form of block reads as, and that it is what it was before Dec 15 2026
    /// whenever the text is the last thing in the file.
    func testHandWrittenBlocksWithEmptyLinesAtTheEnd() {
        let lines = "  abc\n\n  def\n\n\n\n"
        for (mark, want) in [("|2+", "abc\n\ndef\n\n\n\n"), ("|+", "abc\n\ndef\n\n\n\n"),
                             ("|2", "abc\n\ndef"), ("|", "abc\n\ndef"), ("|2-", "abc\n\ndef"), ("|-", "abc\n\ndef")] {
            let file = "title: \"t\"\nbody: \(mark)\n" + lines
            XCTAssertEqual(YamlDoc.parse(file).string("body"), want, mark)
            XCTAssertEqual(BlankLastLinesTests.readerOfBefore(file)["body"], want, "\(mark): read as before")
            // Windows line ends read the same
            XCTAssertEqual(YamlDoc.parse(file.replacingOccurrences(of: "\n", with: "\r\n")).string("body"), want, "\(mark) CR LF")
            // another key after it: a kept block has every line break YAML gives it, the others are as before
            let followed = YamlDoc.parse(file + "after: x\n")
            XCTAssertEqual(followed.string("body"), mark.contains("+") ? "abc\n\ndef\n\n\n\n" : "abc\n\ndef", mark)
            XCTAssertEqual(followed.string("after"), "x", mark)
        }
    }

    /// The text not last in the file (a file put together by hand or by another tool): the note reads the same.
    func testANoteFileWithAnotherKeyAfterTheTextReadsTheSame() {
        for n in 0...3 {
            let body = "abc" + String(repeating: "\n", count: n)
            let written = NoteFile(id: "X", title: "Plan", format: 2, body: body).yaml.text
            let lines = written.components(separatedBy: "\n")
            let at = lines.firstIndex { $0.hasPrefix("title:") }!
            // the title line moved to the very end, after the text
            var moved = lines; let title = moved.remove(at: at)
            let file = moved.joined(separator: "\n") + title + "\n"
            let read = NoteFile(yaml: YamlDoc.parse(file), fallbackTitle: "")
            XCTAssertEqual(read.body, body, "\(n): \(file)")
            XCTAssertEqual(read.title, "Plan", "\(n)")
            XCTAssertEqual(NoteFile(yaml: YamlDoc.parse(written.replacingOccurrences(of: "\n", with: "\r\n")), fallbackTitle: "").body, body, "\(n) CR LF")
        }
    }
}
