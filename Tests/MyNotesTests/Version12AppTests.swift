// One group of tests per thing added or fixed for version 1.2.0 (Dec 12 2026), app side.
import XCTest
import AppKit
import SwiftUI
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class Version12AppTests: XCTestCase {
    private var base: URL!
    private var windows: [NSWindow] = []

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-v12-\(UUID().uuidString)")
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
        if let base { try? FileManager.default.removeItem(at: base) }
        windows.forEach { $0.close() }; windows = []
    }

    /// The editor as the app makes it (its scroll view included), in a window, so there is Undo and a find bar.
    private func editor(_ controller: EditorController) throws -> (NoteTextView, NSScrollView, NSWindow) {
        let scroll = NoteEditorView.makeScrollView(controller: controller)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = scroll
        windows.append(w)
        return (try XCTUnwrap(scroll.documentView as? NoteTextView), scroll, w)
    }

    private func id(_ m: AppModel, _ title: String) throws -> String { try XCTUnwrap(m.library.all.first { $0.title == title }?.id) }
    private func node(_ m: AppModel, _ title: String) throws -> Node { try XCTUnwrap(m.library.all.first { $0.title == title }) }

    // MARK: - Find inside a note (⌘F did nothing in a note: the menus had no Find command)

    func testFindInThisNoteOpensTheFindBarOnTheNotesText() throws {
        let c = EditorController()
        let (tv, scroll, w) = try editor(c)
        c.load(Doc(paras: [Para(runs: [Run("one two one")])]))
        XCTAssertTrue(tv.usesFindBar)
        XCTAssertFalse(scroll.isFindBarVisible)
        XCTAssertTrue(FindInNote.textView(in: w) === tv, "the note's text is found in its window, also before it has the keys")
        FindInNote.run(.showFindInterface, in: tv)
        XCTAssertTrue(scroll.isFindBarVisible, "the Mac's find bar is open over the note")
        XCTAssertEqual(c.currentDoc(), Doc(paras: [Para(runs: [Run("one two one")])]), "and the note is not changed by it")
        FindInNote.run(.hideFindInterface, in: tv)
        XCTAssertFalse(scroll.isFindBarVisible)
        XCTAssertNil(FindInNote.textView(in: nil))
    }

    // MARK: - Speed: a typed name is checked against what the window holds, not the disk

    func testANameIsCheckedWithoutReadingTheNotesFolder() throws {
        let m = try makeModel()
        let tab = try XCTUnwrap(m.currentTab)
        m.createDirectory("project 1", in: tab.id)
        let p1 = try id(m, "project 1")
        m.createNote("Plan", in: p1); m.createNote("Plan", in: tab.id); m.createDirectory("Plan", in: p1)
        XCTAssertNil(m.problem)
        let read = m.store.noteFilesRead
        for typed in ["P", "Pl", "Pla", "Plan", " plan ", "Plans"] {
            _ = m.nameProblem(typed, kind: .note, in: p1); _ = m.nameProblem(typed, kind: .directory, in: tab.id); _ = m.tabNameProblem(typed)
        }
        XCTAssertEqual(m.store.noteFilesRead, read, "typing a name reads nothing")
        XCTAssertEqual(m.nameProblem(" PLAN ", kind: .note, in: p1), "“project 1” already has a note called “Plan”. Two notes in the same place can't have the same name.")
        XCTAssertEqual(m.nameProblem("plan", kind: .directory, in: p1), "“project 1” already has a directory called “Plan”. Two directories in the same place can't have the same name.")
        XCTAssertNil(m.nameProblem("Plan", kind: .directory, in: tab.id), "a directory may share a note's name, and the same name elsewhere is fine")
        let note = try XCTUnwrap(m.library.node(p1)?.children.first { $0.kind == .note })
        XCTAssertNil(m.nameProblem("PLAN", kind: .note, in: p1, except: note.id), "its own name in other capitals")
        XCTAssertNil(m.nameProblem("  ", kind: .note, in: p1))
        XCTAssertEqual(m.tabNameProblem(" \(tab.title.uppercased()) "), "There is already a tab called “\(tab.title)”. Each tab needs a name of its own.")
        XCTAssertNil(m.tabNameProblem(tab.title, except: tab.id))
        // the store still refuses for itself what the window let through (the disk has the last word)
        XCTAssertThrowsError(try m.store.createNote(title: "plan", in: try XCTUnwrap(m.library.node(p1)).url))
    }
}
