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

    // MARK: - A pasted web address becomes a link

    /// Puts words on the clipboard as another app would, and puts back what was there afterwards.
    private func withClipboard(_ words: String, _ body: () throws -> Void) rethrows {
        let pb = NSPasteboard.general
        let before = pb.string(forType: .string)
        pb.clearContents(); pb.setString(words, forType: .string)
        defer { pb.clearContents(); if let before { pb.setString(before, forType: .string) } }
        try body()
    }

    func testAPastedWebAddressBecomesALink() throws {
        let c = EditorController()
        let (tv, _, _) = try editor(c)
        // an address alone
        c.load(Doc(paras: [Para()]))
        withClipboard("https://example.com/a?b=1&c=2\n") { tv.paste(nil) }
        XCTAssertEqual(c.currentDoc().paras.first, Para(runs: [Run("https://example.com/a?b=1&c=2", link: "https://example.com/a?b=1&c=2")]))
        tv.undoManager?.undo()
        XCTAssertEqual(c.currentDoc(), Doc(paras: [Para()]), "one Undo takes the whole paste back")

        // addresses among other words: each is a link, the words around them and things that only look like one are not
        c.load(Doc(paras: [Para(kind: .bullet, runs: [Run("Read: ")])]))
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        withClipboard("see www.example.com/page. Then (https://two.example/x) and notes.txt and me@example.com") { tv.paste(nil) }
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .bullet, runs: [
            Run("Read: see "), Run("www.example.com/page", link: "https://www.example.com/page"), Run(". Then ("),
            Run("https://two.example/x", link: "https://two.example/x"), Run(") and notes.txt and me@example.com")])])
        tv.insertText(" more", replacementRange: tv.selectedRange())
        XCTAssertEqual(c.currentDoc().paras[0].runs.last, Run(") and notes.txt and me@example.com more"), "what is typed next is not part of a link")

        // words with no address in them come in exactly as before
        c.load(Doc(paras: [Para()]))
        withClipboard("just some words, e.g. these") { tv.paste(nil) }
        XCTAssertEqual(c.currentDoc(), Doc(paras: [Para(runs: [Run("just some words, e.g. these")])]))
    }

    func testAnAddressPastedOverChosenWordsMakesThemTheLink() throws {
        let c = EditorController()
        let (tv, _, _) = try editor(c)
        let before = Doc(paras: [Para(runs: [Run("the "), Run("dashboard", bold: true), Run(" is here")])])
        c.load(before)
        tv.setSelectedRange(NSRange(location: 4, length: 9))
        withClipboard(" https://example.com/d ") { tv.paste(nil) }
        XCTAssertEqual(c.currentDoc().paras, [Para(runs: [Run("the "), Run("dashboard", bold: true, link: "https://example.com/d"), Run(" is here")])], "the words stay, and are the link")
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 13, length: 0))
        tv.undoManager?.undo()
        XCTAssertEqual(c.currentDoc(), before)

        // chosen words that are an address themselves are replaced, as a paste always did
        c.load(Doc(paras: [Para(runs: [Run("old: http://old.example/x")])]))
        tv.setSelectedRange(NSRange(location: 5, length: 20))
        withClipboard("https://new.example/y") { tv.paste(nil) }
        XCTAssertEqual(c.currentDoc().paras, [Para(runs: [Run("old: "), Run("https://new.example/y", link: "https://new.example/y")])])

        // and so are words over more than one line
        c.load(Doc(paras: [Para(runs: [Run("one")]), Para(runs: [Run("two")])]))
        tv.setSelectedRange(NSRange(location: 0, length: 7))
        withClipboard("https://new.example/y") { tv.paste(nil) }
        XCTAssertEqual(c.currentDoc().paras, [Para(runs: [Run("https://new.example/y", link: "https://new.example/y")])])
    }

    // MARK: - Duplicate

    func testDuplicatingANoteOpensTheCopyRightAfterIt() throws {
        let m = try makeModel()
        let tab = try XCTUnwrap(m.currentTab)
        m.createDirectory("project 1", in: tab.id)
        m.createNote("Checklist", in: try id(m, "project 1"))
        let (tv, _, _) = try editor(m.editor)
        m.createNote("Other", in: try id(m, "project 1"))
        m.open(try id(m, "Checklist"))
        tv.insertText("typed and not yet saved", replacementRange: NSRange(location: 0, length: 0))
        m.duplicate(try id(m, "Checklist"))
        XCTAssertNil(m.problem)
        XCTAssertEqual(m.openNote?.title, "Checklist copy", "the copy is the open note")
        XCTAssertEqual(m.openNote?.body, "typed and not yet saved", "with what had just been typed in the original")
        XCTAssertEqual(m.selected, try id(m, "Checklist copy"))
        XCTAssertEqual(try node(m, "project 1").children.map(\.title), ["Checklist", "Checklist copy", "Other"])
        XCTAssertEqual(try m.store.readNote(try node(m, "Checklist").url).body, "typed and not yet saved")
        // a directory: its copy is selected
        m.duplicate(try id(m, "project 1"))
        XCTAssertEqual(m.selected, try id(m, "project 1 copy"))
        XCTAssertEqual(m.library.all.filter { $0.title == "Checklist copy" }.count, 2)
        m.duplicate(tab.id)
        XCTAssertEqual(m.library.tabs.count, 1, "a tab is left alone")
    }

    // MARK: - Untick Every Box

    func testUntickEveryBoxMakesAChecklistReadyAgainInOneUndoStep() throws {
        let m = try makeModel()
        let (tv, _, _) = try editor(m.editor)
        m.createNote("Deployment checklist", in: try XCTUnwrap(m.currentTab).id)
        let table = NoteTable(widths: [120, 120], heights: [], rows: [[TableCell(paras: [Para(kind: .check(true), runs: [Run("in a table")])]), TableCell(paras: [Para(runs: [Run("words")])])]])
        let side = SideBySide(widths: [150, 150], columns: [[Para(kind: .check(true), indent: 1, runs: [Run("in a column")])], [Para(kind: .check(false), runs: [Run("not yet")])]])
        let before = Doc(paras: [
            Para(runs: [Run("Before you start", bold: true)]),
            Para(kind: .check(true), runs: [Run("Tell the team")]), Para(kind: .check(true), indent: 1, runs: [Run("and their "), Run("manager", italic: true)]),
            Para(kind: .check(false), runs: [Run("Back up")]), Para(kind: .bullet, runs: [Run("a bullet")]),
            Para(kind: .table(table)), Para(kind: .columns(side)), Para(kind: .check(true), align: .right, runs: [Run("last")]),
        ]).tidied
        m.editor.load(before)
        tv.setSelectedRange(NSRange(location: 5, length: 3))
        m.untickEveryBox()
        // the same note with every box empty, wherever it is
        func unticked(_ paras: [Para]) -> [Para] {
            paras.map { p in
                var p = p
                switch p.kind {
                case .check: p.kind = .check(false)
                case .table(var t):
                    for r in t.rows.indices { for c in t.rows[r].indices { t.rows[r][c].paras = unticked(t.rows[r][c].paras) } }
                    p.kind = .table(t)
                case .columns(var s): s.columns = s.columns.map(unticked); p.kind = .columns(s)
                default: break
                }
                return p
            }
        }
        let want = Doc(paras: unticked(before.paras))
        XCTAssertNotEqual(want, before)
        XCTAssertEqual(m.editor.currentDoc(), want, "every box is unticked, in the table and the columns too, and nothing else has changed")
        XCTAssertEqual(m.notice, "5 boxes were unticked. Undo (⌘Z) puts the ticks back.")
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 5, length: 3), "the selection is where it was")
        XCTAssertTrue(m.saveNow())
        XCTAssertEqual(try m.store.readNote(try node(m, "Deployment checklist").url).doc, want, "and that is what is saved")
        tv.undoManager?.undo()
        XCTAssertEqual(m.editor.currentDoc(), before, "one Undo puts every tick back")
        tv.undoManager?.redo()
        XCTAssertEqual(m.editor.currentDoc(), want)
        m.untickEveryBox()
        XCTAssertEqual(m.notice, "No boxes are ticked in this note.")
        XCTAssertEqual(m.editor.currentDoc(), want)
    }
}
