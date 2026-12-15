// Empty lines at the end of a note, app side (Matt, Dec 15 2026: "when you press Enter and just leave the blank line
// at the bottom of the note, it will end up disappearing if I click to another note and go back"). What is on screen
// is what is saved: the main window, a note in a window of its own, and the two on one note.
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class BlankLastLinesAppTests: XCTestCase {
    private var base: URL!
    private var windows: [NSWindow] = []

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-blank-\(UUID().uuidString)")
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        let model = AppModel(home: home)
        let trash = base.appendingPathComponent("Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        model.store.trash = { url in try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)) }
        model.confirm = { _, _, _ in true }
        return model
    }

    override func tearDown() async throws {
        windows.forEach { $0.close() }; windows = []
        if let base { try? FileManager.default.removeItem(at: base) }
    }

    /// The editor as the app makes it, in a window (so there is Undo).
    private func editor(_ controller: EditorController, editable: Bool = true) throws -> NoteTextView {
        let scroll = NoteEditorView.makeScrollView(controller: controller, editable: editable)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = scroll
        windows.append(w)
        return try XCTUnwrap(scroll.documentView as? NoteTextView)
    }

    /// A note with this text, made and saved; the main window then has another note open.
    private func note(_ m: AppModel, _ title: String, _ doc: Doc) throws -> (id: String, other: String) {
        let tab = try XCTUnwrap(m.currentTab).id
        m.createNote(title, in: tab)
        let id = try XCTUnwrap(m.openNoteID)
        try m.store.saveNote(try XCTUnwrap(m.library.node(id)).url, body: doc.markup, showPictures: false, pictureWidth: NoteFile.defaultPictureWidth, keepVersions: 5)
        m.reload()
        m.createNote("Somewhere else than \(title)", in: tab)
        return (id, try XCTUnwrap(m.openNoteID))
    }

    private func words(_ lines: String...) -> Doc { Doc(paras: lines.map { Para(runs: [Run($0)]) }) }
    private func url(_ m: AppModel, _ id: String) throws -> URL { try XCTUnwrap(m.library.node(id)).url }
    private func fileText(_ m: AppModel, _ id: String) throws -> String {
        try String(contentsOf: try url(m, id).appendingPathComponent("note.yaml"), encoding: .utf8)
    }
    private func type(_ text: String, at place: Int? = nil, in tv: NoteTextView) {
        tv.setSelectedRange(NSRange(location: place ?? tv.string.utf16.count, length: 0))
        tv.insertText(text, replacementRange: tv.selectedRange())
    }

    // MARK: - the main window

    func testAnEmptyLineLeftAtTheEndOfANoteIsStillThereWhenTheNoteIsOpenedAgain() throws {
        let m = try makeModel()
        let tv = try editor(m.editor)
        let (id, other) = try note(m, "Plan", words("abc"))
        m.open(id)
        XCTAssertEqual(tv.string, "abc")
        // Return at the end, another note, back again: one, two, three empty lines
        for n in 1...3 {
            type("\n", in: tv)
            m.open(other)
            m.open(id)
            XCTAssertEqual(tv.string, "abc" + String(repeating: "\n", count: n), "\(n) empty lines at the end")
            XCTAssertEqual(m.editor.currentDoc().paras.count, 1 + n)
            XCTAssertEqual(try m.store.readNote(try url(m, id)).doc.paras.count, 1 + n)
        }
        // taking them away again is kept too
        tv.setSelectedRange(NSRange(location: tv.string.utf16.count, length: 0))
        tv.deleteBackward(nil); tv.deleteBackward(nil)
        m.open(other)
        m.open(id)
        XCTAssertEqual(tv.string, "abc\n")
        tv.setSelectedRange(NSRange(location: tv.string.utf16.count, length: 0))
        tv.deleteBackward(nil)
        m.open(other)
        m.open(id)
        XCTAssertEqual(tv.string, "abc")
        let written = try fileText(m, id)
        XCTAssertTrue(written.hasSuffix("body: |2-\n  abc\n"), "written exactly as before: \(written)")
    }

    /// Opening a note that ends with empty lines and leaving it writes nothing, and keeps no earlier version.
    func testOpeningAndLeavingANoteThatEndsWithEmptyLinesWritesNothing() throws {
        let m = try makeModel()
        _ = try editor(m.editor)
        var table = words("above"); table.paras.append(Para(kind: .table(NoteTable(rows: 2, columns: 2))))
        for doc in [words("abc", "", ""), table] {
            let (id, other) = try note(m, "Plan \(m.library.all.count)", doc)
            let file = try fileText(m, id)
            let versions = m.store.versions(of: try url(m, id)).count
            for _ in 0..<3 {
                m.open(id)
                XCTAssertEqual(m.editor.currentDoc(), doc.tidied)
                m.open(other)
            }
            XCTAssertEqual(try fileText(m, id), file, "nothing written")
            XCTAssertEqual(m.store.versions(of: try url(m, id)).count, versions, "no earlier version kept")
        }
    }

    /// A note ending in a table always has a paragraph after it to click into: that is not one more empty line
    /// each time the note is changed, left and opened again.
    func testANoteEndingInATableDoesNotGainAnEmptyLineEachTimeItIsOpened() throws {
        let m = try makeModel()
        let tv = try editor(m.editor)
        var doc = words("above"); doc.paras.append(Para(kind: .table(NoteTable(rows: 2, columns: 2))))
        let (id, other) = try note(m, "Plan", doc)
        for n in 1...3 {
            m.open(id)
            type("x", at: 0, in: tv)
            m.open(other)
            m.open(id)
            XCTAssertEqual(m.editor.currentDoc().paras.count, 3, "above, the table, the paragraph after it")
            XCTAssertEqual(m.editor.currentDoc().paras[0].text, String(repeating: "x", count: n) + "above")
            m.open(other)
        }
    }

    // MARK: - a note in a window of its own

    func testAnEmptyLineLeftAtTheEndOfANoteInItsOwnWindowIsThereWhenTheWindowIsOpenedAgain() throws {
        let m = try makeModel()
        let (id, _) = try note(m, "Plan", words("abc"))
        for n in 1...3 {
            let s = try XCTUnwrap(m.session(for: id))
            let tv = try editor(s.editor, editable: false)
            XCTAssertEqual(tv.string, "abc" + String(repeating: "\n", count: n - 1))
            s.setEditing(true)
            type("\n", in: tv)
            m.endSession(id)
            let again = try XCTUnwrap(m.session(for: id))
            let shown = try editor(again.editor, editable: false)
            XCTAssertEqual(shown.string, "abc" + String(repeating: "\n", count: n), "\(n) empty lines at the end")
            m.endSession(id)
        }
        // and the main window shows them too
        let tv = try editor(m.editor)
        m.open(id)
        XCTAssertEqual(tv.string, "abc\n\n\n")
    }

    /// The main window and the note's own window on one note: empty lines typed at the end in one are shown in the
    /// other, and the one they were typed in keeps its text (its insertion point and Undo) through its own save.
    func testTwoWindowsOnOneNoteStayInStepAboutEmptyLinesAtTheEnd() throws {
        let m = try makeModel()
        let (id, other) = try note(m, "Plan", words("abc"))
        let main = try editor(m.editor)
        m.open(id)
        let s = try XCTUnwrap(m.session(for: id))
        let own = try editor(s.editor, editable: false)
        s.setEditing(true)

        // typed in the note's own window
        type("\n\n", in: own)
        XCTAssertTrue(s.saveNow())
        XCTAssertEqual(main.string, "abc\n\n", "the main window shows them")
        XCTAssertEqual(own.string, "abc\n\n")
        XCTAssertEqual(own.selectedRange(), NSRange(location: 5, length: 0), "the insertion point is where it was")
        XCTAssertTrue(own.undoManager?.canUndo ?? false, "and the text was not put in again: Undo is still there")
        m.setTags(id, ["x"])   // something else makes the window look at its file again
        XCTAssertEqual(own.string, "abc\n\n")
        XCTAssertEqual(own.selectedRange(), NSRange(location: 5, length: 0))
        XCTAssertTrue(own.undoManager?.canUndo ?? false)
        XCTAssertEqual(try m.store.readNote(try url(m, id)).body, "abc\n\n")

        // typed in the main window (the own window is only read meanwhile)
        s.setEditing(false)
        type("\n", in: main)
        XCTAssertTrue(m.saveNow())
        XCTAssertEqual(own.string, "abc\n\n\n", "the note's own window shows it")
        XCTAssertEqual(main.string, "abc\n\n\n")
        XCTAssertEqual(main.selectedRange(), NSRange(location: 6, length: 0))
        XCTAssertTrue(main.undoManager?.canUndo ?? false)
        m.open(other)
        m.open(id)
        XCTAssertEqual(main.string, "abc\n\n\n")
    }

    // MARK: - a second look (Dec 15 2026)

    /// Every kind of last paragraph, with and without empty lines after it: the editor shows what the file holds,
    /// and a note changed, left and opened again keeps the same number of paragraphs each time.
    func testEveryKindOfLastParagraphKeepsItsEmptyLinesThroughTheEditor() throws {
        let m = try makeModel()
        let tv = try editor(m.editor)
        let endings: [(String, Para)] = [
            ("words", Para(runs: [Run("abc")])), ("a list item", Para(kind: .bullet, runs: [Run("milk")])),
            ("an empty list item", Para(kind: .bullet)), ("a box", Para(kind: .check(true), runs: [Run("done")])),
            ("an empty box", Para(kind: .check(false))), ("a numbered item", Para(kind: .number, runs: [Run("one")])),
            ("a table", Para(kind: .table(NoteTable(rows: 2, columns: 2)))),
            ("things side by side", Para(kind: .columns(SideBySide(columns: 2)))),
            ("a line across the page", Para(kind: .rule)), ("a centred empty line", Para(align: .center)),
            ("an indented line", Para(indent: 1, runs: [Run("in")])),
        ]
        for (name, last) in endings {
            for n in [0, 1, 2] {
                let doc = Doc(paras: [Para(runs: [Run("first")]), last] + Array(repeating: Para(), count: n))
                let (id, other) = try note(m, "\(name) \(n)", doc)
                m.open(id)
                // (an empty last line has no letter to carry its centring: the editor has always read it back as
                // a plain empty line)
                var shown = doc.tidied
                if n == 0, last.align == .center { shown.paras[shown.paras.count - 1] = Para() }
                XCTAssertEqual(m.editor.currentDoc(), shown, "\(name), \(n)")
                for round in 1...2 {
                    type("x", at: 0, in: tv)
                    m.open(other)
                    m.open(id)
                    var want = shown
                    want.paras[0].runs = [Run(String(repeating: "x", count: round) + "first")]
                    XCTAssertEqual(m.editor.currentDoc(), want, "\(name), \(n), round \(round)")
                    XCTAssertEqual(try m.store.readNote(try url(m, id)).doc, want, "\(name), \(n), round \(round)")
                }
                m.open(other)
            }
        }
    }

    /// A note an earlier copy of the app wrote that ends in a table has no empty line after the table in its file.
    /// A letter typed and taken away again, in the main window or in the note's own window, leaves it unwritten and
    /// keeps no earlier version.
    func testANoteWrittenBeforeThatEndsInATableIsNotWrittenForATextThatIsTheSame() throws {
        Windows.orderFront = { _ in }
        addTeardownBlock { @MainActor in Windows.orderFront = { $0.makeKeyAndOrderFront(nil) } }
        let m = try makeModel()
        let tv = try editor(m.editor)
        var doc = words("above"); doc.paras.append(Para(kind: .table(NoteTable(rows: 2, columns: 2))))
        let (id, other) = try note(m, "Plan", doc)
        let file = try url(m, id).appendingPathComponent("note.yaml")
        let before = try fileText(m, id).replacingOccurrences(of: "body: |2+\n", with: "body: |2-\n")
        XCTAssertTrue(before.hasSuffix("  {/table}\n"), before)
        try before.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertFalse(try m.store.readNote(try url(m, id)).body.hasSuffix("\n"))
        m.reload()
        // the main window
        m.open(id)
        XCTAssertEqual(m.editor.currentDoc(), doc.tidied)
        type("x", at: 0, in: tv)
        tv.setSelectedRange(NSRange(location: 1, length: 0)); tv.deleteBackward(nil)
        XCTAssertEqual(m.editor.currentDoc(), doc.tidied)
        m.open(other)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), before, "nothing written")
        XCTAssertEqual(m.store.versions(of: try url(m, id)).count, 0, "no earlier version kept")
        // the note's own window
        let s = try XCTUnwrap(m.session(for: id))
        let own = try editor(s.editor, editable: false)
        XCTAssertTrue(s.setEditing(true))
        type("x", at: 0, in: own)
        own.setSelectedRange(NSRange(location: 1, length: 0)); own.deleteBackward(nil)
        m.endSession(id)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), before, "nothing written")
        XCTAssertEqual(m.store.versions(of: try url(m, id)).count, 0, "no earlier version kept")
    }
}
