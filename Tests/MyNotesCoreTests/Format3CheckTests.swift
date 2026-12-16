// Checks of format 3 made after it was built (Dec 15 2026): saving and restoring between formats 1, 2 and 3 in
// every direction, with words that mean something else in each.
import XCTest
@testable import MyNotesCore

final class Format3CheckTests: XCTestCase {
    private let head = "id: \"C1\"\ntitle: \"Mixed\"\ntags: []\ncreated: \"2026-12-07T15:42:10Z\"\nmodified: \"2026-12-07T15:42:10Z\"\npictures: \"links\"\npicture_width: \"320\"\n"
    /// Words that are marks in some formats: a numbered item from 2 on, a heading and highlighted and struck-through
    /// words from 3 on. Two empty lines at the end, which are part of the note.
    private let lines = ["1. Call the bank", "## Steps", "a ==b== c ~~d~~", "### Sub", "plain", "", ""]

    private func write(_ s: Scratch, format: Int, folder: String) throws -> (URL, String) {
        let tab = try s.store.createTab(title: folder)
        let note = try s.store.createNote(title: "Mixed", in: tab)
        let path = "\(folder)_tab/Mixed_note/note.yaml"
        try (head + (format == 1 ? "" : "format: \"\(format)\"\n") + "body: |2+\n" + lines.dropLast().map { $0.isEmpty ? "\n" : "  " + $0 + "\n" }.joined())
            .write(to: s.root.appendingPathComponent(path), atomically: true, encoding: .utf8)
        return (note, path)
    }

    func testANoteOnlyOpenedAndLeftIsNeverWrittenAgainInAnyFormat() throws {
        for format in 1...3 {
            let s = try Scratch()
            let (note, path) = try write(s, format: format, folder: "F\(format)")
            let file = try s.store.readNote(note)
            XCTAssertEqual(file.format, format)
            XCTAssertEqual(file.body, lines.joined(separator: "\n"), "read exactly, empty lines at the end too")
            let doc = file.doc
            XCTAssertEqual(doc.paras.count, lines.count)
            XCTAssertEqual(doc.paras[0].kind, format >= 2 ? .number : .plain)
            XCTAssertEqual(doc.paras[1].kind, format >= 3 ? .heading(1) : .plain)
            XCTAssertEqual(doc.paras[3].kind, format >= 3 ? .heading(2) : .plain)
            XCTAssertEqual(doc.paras[2].runs.contains { $0.highlight }, format >= 3)
            let before = s.read(path)
            s.clock += 3600
            XCTAssertFalse(try s.store.saveNote(note, body: doc.markup, showPictures: false, pictureWidth: 320, keepVersions: 5), "format \(format)")
            XCTAssertEqual(s.read(path), before, "format \(format): not written again")
            XCTAssertEqual(s.store.versions(of: note).count, 0)
            // a change elsewhere: written as format 3, every old word still a word
            s.clock += 3600
            var changed = doc
            changed.paras[4].runs = [Run("plain, changed")]
            XCTAssertTrue(try s.store.saveNote(note, body: changed.markup, showPictures: false, pictureWidth: 320, keepVersions: 5))
            let now = try s.store.readNote(note)
            XCTAssertEqual(now.format, 3)
            XCTAssertEqual(now.doc, changed, "format \(format): means what it meant")
            XCTAssertEqual(now.doc.plainText, changed.plainText)
        }
    }

    func testRestoringBetweenFormatsBringsBackWhatEachMeant() throws {
        // a format-3 note whose letters are the same as an older version's, but mean something else
        for old in 1...2 {
            let s = try Scratch()
            let (note, _) = try write(s, format: old, folder: "R\(old)")
            let oldDoc = try s.store.readNote(note).doc
            s.clock += 3600
            // the same letters handed in now: marks (a numbered item, headings, highlight)
            let marks = Doc.parse(lines.joined(separator: "\n"))
            XCTAssertNotEqual(marks, oldDoc)
            XCTAssertTrue(try s.store.saveNote(note, body: marks.markup, showPictures: false, pictureWidth: 320, keepVersions: 5), "the same letters mean more now: saved")
            XCTAssertEqual(try s.store.readNote(note).doc, marks)
            let version = try XCTUnwrap(s.store.versions(of: note).first)
            XCTAssertEqual(s.store.readVersion(version).format, old)
            // the old version put back: its words are words again
            s.clock += 3600
            try s.store.restoreVersion(version, of: note, keepVersions: 5)
            XCTAssertEqual(try s.store.readNote(note).doc, oldDoc)
            XCTAssertEqual(try s.store.readNote(note).format, old)
            // and the format-3 one put back over it: marks again
            s.clock += 3600
            let newer = try XCTUnwrap(s.store.versions(of: note).first { s.store.readVersion($0).format == 3 })
            try s.store.restoreVersion(newer, of: note, keepVersions: 5)
            XCTAssertEqual(try s.store.readNote(note).doc, marks)
            XCTAssertEqual(try s.store.readNote(note).format, 3)
        }
    }
}
