// One group of tests per thing added or fixed for version 1.2.0 (Dec 12 2026), app side.
import XCTest
import AppKit
import SwiftUI
import PDFKit
@testable import MyNotes
@testable import MyNotesCore

/// A window that may sit off the screen (the Mac otherwise pulls a window back to where it can be seen).
private final class OffScreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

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

    // MARK: - A note reopened at launch starts at its top

    func testANoteShownBeforeItsWindowHasSettledStaysAtItsTop() throws {
        let long = Doc(paras: (1...120).map { Para(runs: [Run("Line \($0) of a note long enough to scroll, with words enough to wrap when the window is narrow.")]) })
        /// As at launch: the note is loaded before there is a view, the view is made, and then the window sizes it in steps.
        func scrolledTo(settling: Bool) throws -> CGFloat {
            let c = EditorController()
            c.load(long)
            let scroll = NoteEditorView.makeScrollView(controller: c)
            let tv = try XCTUnwrap(scroll.documentView as? NoteTextView)
            XCTAssertTrue(c.settling, "a note just shown is settling")
            c.settling = settling
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
            w.isReleasedWhenClosed = false
            windows.append(w)
            w.contentView = scroll
            for size in [NSSize(width: 900, height: 500), NSSize(width: 840, height: 500), NSSize(width: 900, height: 520), NSSize(width: 700, height: 460)] {
                w.setContentSize(size)
                scroll.layoutSubtreeIfNeeded()
                tv.layoutManager?.ensureLayout(for: tv.textContainer!)
                tv.sizeToFit()
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            return scroll.contentView.bounds.origin.y
        }
        // (with `settling` off, these same steps leave the text 18 points down: that is the fault this guards against)
        XCTAssertEqual(try scrolledTo(settling: true), 0, "the note's first line is where it belongs, under its title")
        // once something has been done in the note the Mac's own way is back (the text keeps its place as it re-wraps)
        let c = EditorController()
        let (tv, _, w) = try editor(c)
        c.load(long)
        XCTAssertTrue(c.settling)
        tv.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil,
                                                        characters: "\u{F703}", charactersIgnoringModifiers: "\u{F703}", isARepeat: false, keyCode: 124)))
        XCTAssertFalse(c.settling, "a key pressed in the note ends it")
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

    // MARK: - Numbered lists

    /// What each numbered item of some text shows, in order.
    private func numbers(_ text: NSAttributedString?) -> [String] {
        var out: [String] = []
        guard let text else { return out }
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let cell = (value as? NSTextAttachment)?.attachmentCell as? NumberCell { out.append(cell.label) }
        }
        return out
    }

    func testNumberedItemsShowTheirPlaceAndReadBackTheSame() {
        let doc = Doc(paras: [
            Para(kind: .number, runs: [Run("one")]),
            Para(kind: .number, indent: 1, runs: [Run("sub a")]), Para(kind: .number, indent: 1, runs: [Run("sub "), Run("b", bold: true)]),
            Para(kind: .number, indent: 2, runs: [Run("sub sub i")]), Para(kind: .number, indent: 2), Para(kind: .number, indent: 3, runs: [Run("three in")]),
            Para(kind: .bullet, indent: 1, runs: [Run("a bullet among them")]),
            Para(kind: .number, indent: 1, runs: [Run("starts at a again")]),
            Para(kind: .number, align: .right, runs: [Run("two")]),
            Para(runs: [Run("words")]),
            Para(kind: .number, runs: [Run("one again")]),
            Para(kind: .table(NoteTable(widths: [120, 120], rows: [[
                TableCell(paras: [Para(kind: .number, runs: [Run("cell one")]), Para(kind: .number, runs: [Run("cell two")])], background: "#FFF3B0"),
                TableCell(paras: [Para(kind: .number, runs: [Run("its own one")])])]]))),
            Para(kind: .columns(SideBySide(widths: [150, 150], columns: [[Para(kind: .number, runs: [Run("left")])], [Para(kind: .number, runs: [Run("right")]), Para(kind: .number, runs: [Run("right two")])]]))),
            Para(kind: .number, runs: [Run("after them: one")]),
        ]).tidied
        for standard in [TextStandard(face: "", size: 15), TextStandard(face: "Georgia", size: 13, scale: 1.5)] {
            let shown = RichText.attributed(doc, standard: standard)
            XCTAssertEqual(RichText.doc(from: shown, standard: standard), doc, "what the editor shows reads back as the same text")
            XCTAssertEqual(numbers(shown), ["1.", "a.", "b.", "i.", "ii.", "1.", "a.", "2.", "1.", "1.", "2.", "1.", "1.", "1.", "2.", "1."])
            XCTAssertFalse(shown.string.contains("1."), "a number is drawn, never part of the note's words")
        }
        XCTAssertEqual((1...5).map { RichText.numberLabel($0, indent: 0) }, ["1.", "2.", "3.", "4.", "5."])
        XCTAssertEqual([1, 2, 26, 27, 28, 52, 53, 703].map { RichText.numberLabel($0, indent: 1) }, ["a.", "b.", "z.", "aa.", "ab.", "az.", "ba.", "aaa."])
        XCTAssertEqual([1, 4, 9, 14, 40, 90, 400, 1994, 4000].map { RichText.numberLabel($0, indent: 2) }, ["i.", "iv.", "ix.", "xiv.", "xl.", "xc.", "cd.", "mcmxciv.", "4000."])
        XCTAssertEqual([3, 4, 5, 6].map { RichText.numberLabel(2, indent: $0) }, ["2.", "b.", "ii.", "2."], "further in, the three ways come round again")
    }

    func testTypingANumberedListKeepsItsNumbersRight() throws {
        let c = EditorController()
        let (tv, _, _) = try editor(c)
        c.load(Doc(paras: [Para(runs: [Run("one")]), Para(runs: [Run("two")]), Para(runs: [Run("three")])]))
        func end() -> Int { (tv.string as NSString).length }
        func paragraph(_ words: String) -> NSRange { tv.paragraph(at: (tv.string as NSString).range(of: words).location) }
        tv.setSelectedRange(NSRange(location: 0, length: end()))
        c.toggleNumbers()
        XCTAssertEqual(c.currentDoc().paras.map(\.kind), [.number, .number, .number])
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "2.", "3."])
        XCTAssertEqual(c.state.kind, .number, "the formatting bar's list menu says Numbers")
        XCTAssertEqual(FormatBar.listName(.number), "Numbers")

        // Return at the end goes on with the list; Tab makes the new item a sub-item, numbered a. b.
        tv.setSelectedRange(NSRange(location: end(), length: 0))
        tv.insertNewline(nil); tv.insertText("four", replacementRange: tv.selectedRange())
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "2.", "3.", "4."])
        tv.insertTab(nil)
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "2.", "3.", "a."])
        tv.insertNewline(nil); tv.insertText("five", replacementRange: tv.selectedRange())
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "2.", "3.", "a.", "b."])
        // Shift-Tab brings it back out: it is the fourth of the outer list
        tv.insertBacktab(nil)
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "2.", "3.", "a.", "4."])
        // an item in the middle made a sub-item: the ones after it close up
        tv.setSelectedRange(NSRange(location: paragraph("two").location + 3, length: 0))
        tv.insertTab(nil)
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "a.", "2.", "a.", "3."])
        XCTAssertEqual(c.currentDoc().markup, "1. one\n    1. two\n2. three\n    1. four\n3. five")

        // an item deleted: the rest are counted again; Undo and Redo leave the right numbers too
        let before = c.currentDoc()
        tv.undoManager?.removeAllActions()   // (in a test everything so far counts as one event, so as one step for Undo)
        tv.insertText("", replacementRange: paragraph("three"))
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "a.", "b.", "2."])
        XCTAssertEqual(c.currentDoc().markup, "1. one\n    1. two\n    2. four\n2. five")
        tv.undoManager?.undo()
        XCTAssertEqual(c.currentDoc(), before); XCTAssertEqual(numbers(tv.textStorage), ["1.", "a.", "2.", "a.", "3."])
        tv.undoManager?.redo()
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "a.", "b.", "2."])

        // Return on an empty item steps out and then ends the list; Backspace at an item's start makes it plain words
        tv.setSelectedRange(NSRange(location: NSMaxRange(paragraph("four")) - 1, length: 0))
        tv.insertNewline(nil)
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "a.", "b.", "c.", "2."])
        tv.insertNewline(nil)
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "a.", "b.", "2.", "3."], "the empty sub-item stepped out to the outer list")
        tv.insertNewline(nil)
        XCTAssertEqual(c.currentDoc().markup, "1. one\n    1. two\n    2. four\n\n1. five", "then it ended the list: what follows starts at one again")
        tv.setSelectedRange(NSRange(location: paragraph("five").location + 2, length: 0))
        tv.deleteBackward(nil)
        XCTAssertEqual(c.currentDoc().paras.last, Para(runs: [Run("five")]))

        // the same button again turns the whole list back into words
        tv.setSelectedRange(NSRange(location: 0, length: end()))
        c.toggleNumbers(); c.toggleNumbers()
        XCTAssertFalse(c.currentDoc().paras.contains { $0.kind == .number })
        XCTAssertEqual(numbers(tv.textStorage), [])
    }

    func testALineNumberedByHandLosesItsTypedNumberWhenItBecomesANumberedItem() throws {
        let c = EditorController()
        let (tv, _, _) = try editor(c)
        // as lists were typed before there were numbered lists
        let typed = Doc(paras: [Para(runs: [Run("1. Tell the team")]), Para(runs: [Run("2. "), Run("Back up", bold: true)]), Para(runs: [Run("10. Tag it")]),
                                Para(runs: [Run("2024. was a good year")]), Para(runs: [Run("3.5 litres")]), Para(kind: .bullet, runs: [Run("4. was a bullet")]), Para(runs: [Run("no number")])])
        c.load(typed)
        tv.undoManager?.removeAllActions()
        tv.setSelectedRange(NSRange(location: 0, length: (tv.string as NSString).length))
        c.setList(.number)
        XCTAssertEqual(c.currentDoc().markup, "1. Tell the team\n2. **Back up**\n3. Tag it\n4. 2024. was a good year\n5. 3.5 litres\n6. was a bullet\n7. no number",
                       "the typed numbers are gone and the list has its own; a year and a decimal are left alone")
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "2.", "3.", "4.", "5.", "6.", "7."])
        tv.undoManager?.undo()
        XCTAssertEqual(c.currentDoc(), typed, "one Undo puts the typed list back")
        // an item that is already numbered keeps words that start with a number
        c.load(Doc(paras: [Para(kind: .number, runs: [Run("3. is the answer")])]))
        tv.setSelectedRange(NSRange(location: 3, length: 0))
        c.setList(.number)
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .number, runs: [Run("3. is the answer")])])
        c.setList(.bullet)
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .bullet, runs: [Run("3. is the answer")])], "and other kinds of list never take anything away")
    }

    func testANumberedListCopiedToAnotherAppKeepsItsNumbers() throws {
        let c = EditorController()
        let (tv, _, w) = try editor(c)
        c.load(Doc(paras: [Para(runs: [Run("Steps:")]), Para(kind: .number, runs: [Run("one")]), Para(kind: .number, indent: 1, runs: [Run("sub")]), Para(kind: .number, runs: [Run("two")]),
                           Para(kind: .check(true), runs: [Run("done")]), Para(kind: .check(false), runs: [Run("to do")]), Para(kind: .bullet, runs: [Run("bullet")])]))
        let pb = NSPasteboard.general
        let before = pb.string(forType: .string)
        defer { pb.clearContents(); if let before { pb.setString(before, forType: .string) } }
        tv.setSelectedRange(NSRange(location: 0, length: (tv.string as NSString).length))
        tv.copy(nil)
        XCTAssertEqual(pb.string(forType: .string), "Steps:\n1.\tone\na.\tsub\n2.\ttwo\n☑\tdone\n☐\tto do\n•\tbullet", "what another app gets: the numbers and boxes as characters")
        XCTAssertEqual(NoteTextView.clipboard()?.markup, "Steps:\n1. one\n    1. sub\n2. two\n- [x] done\n- [ ] to do\n- bullet", "what a paste inside the app uses: the note's own form")
        // a selection from an item's first word takes the item's number with it
        let two = (tv.string as NSString).range(of: "two")
        tv.setSelectedRange(two)
        tv.copy(nil)
        XCTAssertEqual(pb.string(forType: .string), "2.\ttwo")
        // plain words are copied as they always were
        tv.setSelectedRange(NSRange(location: 0, length: 5))
        tv.copy(nil)
        XCTAssertEqual(pb.string(forType: .string), "Steps")
        // and pasted back into the note the list is a list, numbered where it lands
        c.load(Doc(paras: [Para(kind: .number, runs: [Run("first")]), Para()]))
        pb.clearContents()
        pb.declareTypes([NoteTextView.markupType], owner: nil); pb.setString("1. pasted\n2. also", forType: NoteTextView.markupType)
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.paste(nil)
        XCTAssertEqual(c.currentDoc().markup, "1. first\n2. pasted\n3. also")
        XCTAssertEqual(numbers(tv.textStorage), ["1.", "2.", "3."])

        // a click on an item's number puts the insertion point at the start of its words
        tv.layoutManager?.ensureLayout(for: tv.textContainer!)
        let para = tv.paragraph(at: (tv.string as NSString).range(of: "pasted").location)
        let glyph = tv.layoutManager!.glyphIndexForCharacter(at: para.location)
        var rect = tv.layoutManager!.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tv.textContainer!)
        rect.origin.x += tv.textContainerOrigin.x; rect.origin.y += tv.textContainerOrigin.y
        let at = tv.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.mouseDown(with: try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: at, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        XCTAssertEqual(tv.selectedRange(), NSRange(location: (tv.string as NSString).range(of: "pasted").location, length: 0))
    }

    // MARK: - Links from one note to another

    func testALinkToAnotherNoteOpensItAndBackReturns() throws {
        let m = try makeModel()
        let (tv, _, _) = try editor(m.editor)
        let work = try XCTUnwrap(m.currentTab)
        m.createDirectory("project 1", in: work.id)
        let p1 = try id(m, "project 1")
        m.createNote("Rollback steps", in: p1)
        m.createNote("Server list", in: p1)
        m.createTab("Home")
        let home = try XCTUnwrap(m.currentTab)
        XCTAssertEqual(home.title, "Home")
        m.createNote("Plan", in: home.id)
        let rollback = try id(m, "Rollback steps"), plan = try id(m, "Plan")
        XCTAssertEqual(m.openNoteID, plan)
        m.expanded = []

        // the notes to choose from: every other note (not the open one); typing finds one by its name
        XCTAssertEqual(Set(m.notesToLink(matching: "").map(\.title)), ["Rollback steps", "Server list"])
        XCTAssertEqual(m.notesToLink(matching: "roll st").map(\.title), ["Rollback steps"])
        XCTAssertEqual(m.notesToLink(matching: "zebra"), [])

        // a link to it in the open note: called what the note is called, kept by the note's id
        tv.insertText("If it goes wrong: ", replacementRange: NSRange(location: 0, length: 0))
        m.editor.insertNoteLink(rollback)
        tv.insertText(" (", replacementRange: tv.selectedRange())
        m.editor.insertNoteLink(rollback, name: "the same, called otherwise")
        tv.insertText(")", replacementRange: tv.selectedRange())
        XCTAssertEqual(m.editor.currentDoc().paras, [Para(runs: [Run("If it goes wrong: "), Run("Rollback steps", link: "note:" + rollback), Run(" ("),
                                                                Run("the same, called otherwise", link: "note:" + rollback), Run(")")])])
        XCTAssertTrue(m.saveNow())
        XCTAssertTrue(try m.store.readNote(try node(m, "Plan").url).body.contains("[Rollback steps](note:\(rollback))"))
        let link = try XCTUnwrap(tv.textStorage?.attribute(.link, at: 20, effectiveRange: nil))
        XCTAssertEqual(m.editor.linkHelp(link), "Opens the note “Rollback steps”", "what resting the pointer on it says")
        XCTAssertNil(m.editor.linkHelp(URL(string: "https://example.com")!))
        XCTAssertEqual(m.editor.linkHelp(RichText.fileURL("a b.png")), "Opens the attached file “a b.png”")

        // clicked: that note opens, in its own tab with its directory opened; Back returns, Forward goes there again
        XCTAssertFalse(m.canGoForward)
        m.follow(try XCTUnwrap(link as? URL))
        XCTAssertNil(m.problem)
        XCTAssertEqual(m.openNoteID, rollback); XCTAssertEqual(m.currentTab?.id, work.id); XCTAssertTrue(m.expanded.contains(p1)); XCTAssertEqual(m.selected, rollback)
        XCTAssertTrue(m.canGoBack); XCTAssertFalse(m.canGoForward)
        m.goBack()
        XCTAssertEqual(m.openNoteID, plan); XCTAssertEqual(m.currentTab?.id, home.id); XCTAssertTrue(m.canGoForward)
        XCTAssertEqual(m.editor.currentDoc().paras.first?.runs.count, 5, "the note is back as it was")
        m.goForward()
        XCTAssertEqual(m.openNoteID, rollback); XCTAssertFalse(m.canGoForward)

        // the note renamed and moved somewhere else: the link still goes to it, and says its name of now
        m.rename(rollback, to: "Undo a release")
        m.move(rollback, into: home.id)
        XCTAssertNil(m.problem)
        m.goBack()
        XCTAssertEqual(m.openNoteID, plan)
        XCTAssertEqual(m.editor.linkHelp(link), "Opens the note “Undo a release”")
        m.follow(try XCTUnwrap(link as? URL))
        XCTAssertEqual(m.openNote?.title, "Undo a release")

        // a copy of the note the link is in: its link goes to the same note
        m.duplicate(plan)
        XCTAssertEqual(m.openNote?.title, "Plan copy")
        XCTAssertEqual(m.editor.currentDoc().linkedNoteIDs, [rollback])

        // the note deleted: the link says so, and nothing else happens
        m.delete(rollback)
        XCTAssertNil(m.noteTitle(rollback))
        let open = m.openNoteID
        m.follow(try XCTUnwrap(link as? URL))
        XCTAssertEqual(m.problem, "The note this link goes to is no longer there. If it was deleted and is still in the Trash, putting it back makes the link work again.")
        XCTAssertEqual(m.openNoteID, open)
        XCTAssertEqual(m.editor.linkHelp(link), "The note this link goes to is no longer there")
        // Back steps over the note that is gone
        m.problem = nil
        m.open(plan)
        while m.canGoBack { let before = m.visitedAt; m.goBack(); if m.visitedAt == before { break } }
        XCTAssertNotEqual(m.openNoteID, rollback); XCTAssertNil(m.problem)
    }

    func testALinkToANoteCanBeCopiedOrDraggedFromTheFolderTree() throws {
        let m = try makeModel()
        let (tv, _, _) = try editor(m.editor)
        let tab = try XCTUnwrap(m.currentTab)
        m.createDirectory("project 1", in: tab.id)
        m.createNote("Rollback [steps]", in: try id(m, "project 1"))
        m.createNote("Plan", in: tab.id)
        let rollback = try id(m, "Rollback [steps]")

        // right-click › Copy Link to This Note, then Paste in a note
        let pb = NSPasteboard.general
        let before = pb.string(forType: .string)
        defer { pb.clearContents(); if let before { pb.setString(before, forType: .string) } }
        m.copyLink(to: rollback)
        XCTAssertEqual(m.notice, "A link to “Rollback [steps]” was copied. Paste it into any note.")
        XCTAssertEqual(pb.string(forType: .string), "Rollback [steps]", "another app gets the note's name")
        tv.insertText("See ", replacementRange: NSRange(location: 0, length: 0))
        tv.paste(nil)
        XCTAssertEqual(m.editor.currentDoc().paras, [Para(runs: [Run("See "), Run("Rollback [steps]", link: "note:" + rollback)])])
        m.copyLink(to: try id(m, "project 1"))
        XCTAssertEqual(pb.string(forType: .string), "Rollback [steps]", "a directory has no link to copy")

        // a row dragged out of the folder tree carries its id: a note is taken (as a link), a directory or tab is not,
        // and ordinary dragged words are none of this
        let drag = NSPasteboard(name: NSPasteboard.Name("mynotes-test-\(UUID().uuidString)"))
        defer { drag.releaseGlobally() }
        func dragged(_ words: String) -> NodeKind? {
            drag.clearContents(); drag.setString(words, forType: .string)
            return tv.treeItem(on: drag)?.kind
        }
        XCTAssertEqual(dragged(rollback), .note)
        XCTAssertEqual(tv.treeItem(on: drag)?.id, rollback)
        XCTAssertEqual(dragged(try id(m, "project 1")), .directory)
        XCTAssertEqual(dragged("tab:" + tab.id), .tab)
        XCTAssertNil(dragged("just some words")); XCTAssertNil(dragged(""))
    }

    // MARK: - Export as PDF

    func testANoteExportsAsAPDFWithItsWordsOnAsManyPagesAsItNeeds() throws {
        let m = try makeModel()
        let tab = try XCTUnwrap(m.currentTab)
        m.createDirectory("project 1", in: tab.id)
        m.createNote("How I do: a deployment / release", in: try id(m, "project 1"))
        let note = try node(m, "How I do: a deployment / release")
        let table = NoteTable(widths: [300, 300, 300], rows: [[TableCell(paras: [Para(runs: [Run("Server")])]), TableCell(paras: [Para(runs: [Run("Status")])], background: "#D3F5DC"), TableCell(paras: [Para(runs: [Run("a wide table")])])]])
        var paras = [Para(runs: [Run("Every release goes out the same way. "), Run("Never skip the backup step", bold: true), Run(".")]),
                     Para(kind: .number, runs: [Run("Copy the build")]), Para(kind: .number, indent: 1, runs: [Run("Check the disk")]), Para(kind: .number, runs: [Run("Restart")]),
                     Para(kind: .check(true), runs: [Run("Tell the team")]), Para(kind: .bullet, runs: [Run("see "), Run("the dashboard", link: "https://example.com")]),
                     Para(kind: .rule), Para(kind: .table(table))]
        try m.store.saveNote(note.url, body: Doc(paras: paras).markup, showPictures: true, pictureWidth: 320, keepVersions: 0)
        let pdf = base.appendingPathComponent("out/one.pdf")
        try FileManager.default.createDirectory(at: pdf.deletingLastPathComponent(), withIntermediateDirectories: true)
        XCTAssertTrue(m.savePDF(note.id, to: pdf))
        XCTAssertEqual(m.notice, "The note was exported as “one.pdf”.")
        let one = try XCTUnwrap(PDFDocument(url: pdf))
        XCTAssertEqual(one.pageCount, 1)
        let words = (one.string ?? "").replacingOccurrences(of: "\n", with: " ")
        for expected in ["How I do: a deployment / release", "project 1", "Every release goes out the same way. Never skip the backup step.", "1.", "Copy the build", "a.", "Check the disk",
                         "2.", "Restart", "Tell the team", "the dashboard", "Server", "a wide table"] {
            XCTAssertTrue(words.contains(expected), "“\(expected)” is on the page: \(words)")
        }
        // the sheet is the Mac's paper, and the note is laid out between its margins (a table wider than that
        // squeezes in: its last column's words are on the page, above)
        let paper = NotePrinter.paper()
        XCTAssertEqual(one.page(at: 0)?.bounds(for: .mediaBox).size, paper.paperSize)
        let page = try XCTUnwrap(m.page(of: note.id))
        XCTAssertEqual(page.view.frame.width, paper.paperSize.width - 2 * NotePrinter.margin)
        XCTAssertEqual(page.view.effectiveAppearance.name, .aqua, "light, whatever look the window has")

        // a long note runs over several pages, each with the note's name and its number at the foot
        for i in 1...160 { paras.append(Para(runs: [Run("Line number \(i) of a long note, so that it needs more than one sheet of paper.")])) }
        try m.store.saveNote(note.url, body: Doc(paras: paras).markup, showPictures: true, pictureWidth: 320, keepVersions: 0)
        let longPDF = base.appendingPathComponent("out/long.pdf")
        XCTAssertTrue(m.savePDF(note.id, to: longPDF))
        let long = try XCTUnwrap(PDFDocument(url: longPDF))
        XCTAssertGreaterThan(long.pageCount, 2)
        XCTAssertTrue(long.string?.contains("Line number 160 of a long note") ?? false)
        let foot = (long.page(at: 1)?.string ?? "").components(separatedBy: .newlines).last { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        XCTAssertTrue(foot.contains("How I do: a deployment / release") && foot.hasSuffix("2"), "the foot of the second sheet: \(foot)")

        XCTAssertEqual(AppModel.fileName(for: "How I do: a deployment / release"), "How I do- a deployment - release")
        XCTAssertEqual(AppModel.fileName(for: "  "), "Note")
        XCTAssertFalse(m.savePDF(tab.id, to: pdf), "only a note is exported")
    }

    // MARK: - Recent notes in the main window

    func testRecentNotesAreTheOnesChangedLastNewestFirst() throws {
        let m = try makeModel()
        let (tv, _, _) = try editor(m.editor)
        let tab = try XCTUnwrap(m.currentTab)
        // three notes made a minute apart, an hour ago
        var clock = Date().addingTimeInterval(-3600)
        m.store.now = { clock }
        m.createDirectory("project 1", in: tab.id)
        for title in ["one", "two", "three"] {
            clock = clock.addingTimeInterval(60)
            m.createNote(title, in: title == "two" ? try id(m, "project 1") : tab.id)
        }
        XCTAssertEqual(m.recentNotes().map(\.title), ["three", "two", "one"], "newest first; directories and tabs are not notes")
        XCTAssertEqual(m.recentNotes(2).map(\.title), ["three", "two"])
        XCTAssertEqual(m.place(of: try id(m, "two")), "\(tab.title) › project 1")
        XCTAssertEqual(m.place(of: try id(m, "one")), tab.title)
        // a note whose words change comes to the top; one that is only looked at does not
        m.store.now = { Date() }
        m.open(try id(m, "two"))
        m.open(try id(m, "one"))
        tv.insertText("changed just now", replacementRange: NSRange(location: 0, length: 0))
        XCTAssertTrue(m.saveNow())
        XCTAssertEqual(m.recentNotes().map(\.title), ["one", "three", "two"])
        // choosing one from the list opens it where it is
        m.showingRecent = true
        m.reveal(try id(m, "two"))
        XCTAssertEqual(m.openNote?.title, "two"); XCTAssertTrue(m.expanded.contains(try id(m, "project 1")))
        // and after the app is opened again the list is the same (it comes from the notes themselves)
        XCTAssertEqual(AppModel(home: m.home).recentNotes().map(\.title), ["one", "three", "two"])
    }

    // MARK: - The arrow keys in the folder tree

    /// "project 1" (holding "inner" and the directory "deeper" with "deepest"), then the notes "first" and "second".
    private func tree(_ m: AppModel) throws {
        let tab = try XCTUnwrap(m.currentTab)
        m.createDirectory("project 1", in: tab.id)
        m.createNote("inner", in: try id(m, "project 1"))
        m.createDirectory("deeper", in: try id(m, "project 1"))
        m.createNote("deepest", in: try id(m, "deeper"))
        m.createNote("first", in: tab.id)
        m.createNote("second", in: tab.id)
        m.closeNote(); m.selected = nil; m.expanded = []
    }

    func testTheArrowKeysMoveThroughTheFolderTree() throws {
        let m = try makeModel()
        try tree(m)
        func selected() -> String? { m.library.node(m.selected)?.title }
        XCTAssertEqual(m.visibleRows.map(\.title), ["project 1", "first", "second"], "what is in a closed directory is not a row")

        // ↓ from nothing starts at the top; a directory is selected, a note is opened as it is reached
        XCTAssertTrue(m.treeKey(.down)); XCTAssertEqual(selected(), "project 1"); XCTAssertNil(m.openNoteID)
        XCTAssertTrue(m.treeKey(.down)); XCTAssertEqual(selected(), "first"); XCTAssertEqual(m.openNote?.title, "first")
        XCTAssertTrue(m.treeKey(.down)); XCTAssertTrue(m.treeKey(.down)); XCTAssertEqual(selected(), "second", "the last row is the end")
        XCTAssertTrue(m.treeKey(.up)); XCTAssertTrue(m.treeKey(.up)); XCTAssertTrue(m.treeKey(.up)); XCTAssertEqual(selected(), "project 1", "and the first row the start")
        XCTAssertEqual(m.openNote?.title, "first", "a directory reached leaves the open note open")

        // → opens a directory, and on an open one goes into it; ← closes it, and from inside goes to the directory around
        XCTAssertTrue(m.treeKey(.right)); XCTAssertTrue(m.expanded.contains(try id(m, "project 1"))); XCTAssertEqual(selected(), "project 1")
        XCTAssertEqual(m.visibleRows.map(\.title), ["project 1", "inner", "deeper", "first", "second"])
        XCTAssertTrue(m.treeKey(.right)); XCTAssertEqual(selected(), "inner"); XCTAssertEqual(m.openNote?.title, "inner")
        XCTAssertFalse(m.treeKey(.right), "→ on a note does nothing")
        XCTAssertTrue(m.treeKey(.down)); XCTAssertEqual(selected(), "deeper")
        XCTAssertTrue(m.treeKey(.open)); XCTAssertTrue(m.expanded.contains(try id(m, "deeper")), "Return opens a directory")
        XCTAssertTrue(m.treeKey(.down)); XCTAssertEqual(selected(), "deepest")
        XCTAssertTrue(m.treeKey(.left)); XCTAssertEqual(selected(), "deeper", "← from a note goes to its directory")
        XCTAssertTrue(m.treeKey(.left)); XCTAssertFalse(m.expanded.contains(try id(m, "deeper")), "← on an open directory closes it")
        XCTAssertTrue(m.treeKey(.left)); XCTAssertEqual(selected(), "project 1")
        XCTAssertTrue(m.treeKey(.open)); XCTAssertFalse(m.expanded.contains(try id(m, "project 1")), "Return closes it again")
        XCTAssertFalse(m.treeKey(.left), "← at the top level of the tab has nowhere to go")
        XCTAssertEqual(selected(), "project 1")

        // ↑ from nothing starts at the bottom; Return on a note keeps it open (and hands the keys to the note)
        m.selected = nil
        XCTAssertTrue(m.treeKey(.up)); XCTAssertEqual(selected(), "second")
        XCTAssertTrue(m.treeKey(.open)); XCTAssertEqual(m.openNote?.title, "second")
        m.selected = nil
        XCTAssertFalse(m.treeKey(.left)); XCTAssertFalse(m.treeKey(.right)); XCTAssertFalse(m.treeKey(.open), "with no row selected only ↑ and ↓ do something")
        // an empty tab has no rows
        m.createTab("Empty")
        XCTAssertEqual(m.visibleRows, []); XCTAssertFalse(m.treeKey(.down)); XCTAssertFalse(m.treeKey(.up))
    }

    /// Real presses and real keys, in a real window: a click on a row gives the tree the keys, and the arrows then
    /// move through it.
    func testAClickInTheFolderTreeGivesItTheKeys() throws {
        let m = try makeModel()
        try tree(m)
        m.expanded = [try id(m, "project 1")]
        let c = FoldersController(model: m)
        // a window that is really there (SwiftUI only answers presses in one that is), kept off the screen so the
        // test doesn't flash up in front of whoever is at the Mac
        let w = OffScreenWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        windows.append(w)
        w.contentViewController = c
        w.setContentSize(NSSize(width: 1100, height: 600))
        w.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        w.orderFrontRegardless()
        func settle(_ seconds: Double = 0.15) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        for _ in 0..<50 where !c.isReady { c.view.layoutSubtreeIfNeeded(); settle(0.05) }
        XCTAssertTrue(c.isReady)
        func selected() -> String? { m.library.node(m.selected)?.title }
        // the rows are 28 points high with a point between them, under the two buttons: project 1, inner, deeper, first, second
        func click(row: Int) {
            let content = try! XCTUnwrap(w.contentView)
            let p = content.convert(NSPoint(x: 120, y: content.bounds.height - (42 + 14 + CGFloat(row) * 29)), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                w.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!)
            }
            settle()
        }
        func key(_ code: UInt16, command: Bool = false) {
            let cg = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
            if command { cg.flags = .maskCommand }
            let e = NSEvent(cgEvent: cg)!
            w.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: e.modifierFlags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                         context: nil, characters: e.characters ?? "", charactersIgnoringModifiers: e.charactersIgnoringModifiers ?? "", isARepeat: false, keyCode: code)!)
            settle()
        }
        m.selected = try id(m, "project 1")
        click(row: 3)
        XCTAssertEqual(selected(), "first", "the click opened the note on that row"); XCTAssertEqual(m.openNote?.title, "first")
        key(125)   // ↓
        XCTAssertEqual(selected(), "second"); XCTAssertEqual(m.openNote?.title, "second")
        key(126); key(126)   // ↑ ↑
        XCTAssertEqual(selected(), "deeper")
        key(124)   // →
        XCTAssertTrue(m.expanded.contains(try id(m, "deeper")))
        key(124)   // → again: into it
        XCTAssertEqual(selected(), "deepest"); XCTAssertEqual(m.openNote?.title, "deepest")
        key(123); key(123)   // ← ←: to its directory, then close it
        XCTAssertEqual(selected(), "deeper"); XCTAssertFalse(m.expanded.contains(try id(m, "deeper")))
        XCTAssertTrue(m.treeHasKeys, "the tree has the keys (File › Delete… and its ⌘⌫ are on)")
        // Delete deletes the selected row (asked first; the test answers yes) — the directory still holds a note, so it is refused
        key(51)
        XCTAssertNotNil(m.problem, "a directory that holds a note is not deleted")
        m.problem = nil
        key(126)   // ↑ to "inner"
        XCTAssertEqual(selected(), "inner")
        key(51)
        XCTAssertNil(m.library.all.first { $0.title == "inner" }, "Delete deleted the note")
    }
}
