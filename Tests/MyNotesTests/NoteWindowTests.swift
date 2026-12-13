// A note in a window of its own (Dec 13 2026): it opens for reading, Edit makes it a place to write, Done a place
// to read again. It saves by itself, and stays in step with the same note in the main window.
import XCTest
import AppKit
import SwiftUI
import Combine
@testable import MyNotes
@testable import MyNotesCore

/// A window that may sit off the screen (the Mac otherwise pulls a window back to where it can be seen).
private final class OffScreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    /// A button only answers a press in the window in front; a test's window never really is.
    var actsInFront = false
    override var isKeyWindow: Bool { actsInFront || super.isKeyWindow }
    override var isMainWindow: Bool { actsInFront || super.isMainWindow }
}

@MainActor
final class NoteWindowTests: XCTestCase {
    private var base: URL!
    private var windows: [NSWindow] = []
    private var trash: URL!

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-window-\(UUID().uuidString)")
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        let model = AppModel(home: home)
        let trash = base.appendingPathComponent("Trash")
        self.trash = trash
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

    /// A note with this text, made and saved; the main window then has another note open unless `stay`.
    private func note(_ m: AppModel, _ title: String, _ doc: Doc, stay: Bool = false) throws -> String {
        m.createNote(title, in: try XCTUnwrap(m.currentTab).id)
        let id = try XCTUnwrap(m.openNoteID)
        try m.store.saveNote(try XCTUnwrap(m.library.node(id)).url, body: doc.markup, showPictures: false, pictureWidth: NoteFile.defaultPictureWidth, keepVersions: 5)
        m.reload()
        if stay { m.closeNote(); m.open(id) } else { m.createNote("Somewhere else", in: try XCTUnwrap(m.currentTab).id) }
        return id
    }

    private func words(_ lines: String...) -> Doc { Doc(paras: lines.map { Para(runs: [Run($0)]) }) }
    private func onDisk(_ m: AppModel, _ id: String) throws -> Doc { try m.store.readNote(try XCTUnwrap(m.library.node(id)).url).doc }
    private func type(_ text: String, at place: Int? = nil, in tv: NoteTextView) {
        tv.setSelectedRange(NSRange(location: place ?? tv.string.utf16.count, length: 0))
        tv.insertText(text, replacementRange: tv.selectedRange())
    }

    // MARK: - reading, Edit, Done

    func testANoteInItsOwnWindowIsReadUntilEditIsPressedAndThenSavesByItself() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("first line", "second line"))
        let s = try XCTUnwrap(m.session(for: id))
        XCTAssertTrue(m.session(for: id) === s, "one window per note")
        let tv = try editor(s.editor, editable: false)
        XCTAssertFalse(s.editing); XCTAssertFalse(tv.isEditable, "the window opens for reading")
        XCTAssertEqual(s.editor.currentDoc(), words("first line", "second line"))
        // nothing that writes works while it is only read
        s.present(.link); XCTAssertNil(s.sheet)
        s.untickEveryBox(); XCTAssertNil(s.notice)

        XCTAssertTrue(s.setEditing(true))
        XCTAssertTrue(s.editing); XCTAssertTrue(tv.isEditable, "Edit makes it a place to write")
        type(" — changed here", in: tv)
        XCTAssertTrue(s.editor.dirty)
        XCTAssertEqual(try onDisk(m, id), words("first line", "second line"), "not written yet: it saves a moment after typing stops")
        XCTAssertTrue(s.saveNow())
        XCTAssertEqual(try onDisk(m, id), words("first line", "second line — changed here"))
        XCTAssertFalse(s.editor.dirty)
        XCTAssertEqual(m.library.node(id)?.text.contains("changed here"), true, "search and the tree know the new text")
        XCTAssertNotNil(s.savedAt)
        s.present(.link); XCTAssertNotNil(s.sheet, "while writing, the bar's sheets open on this window"); s.sheet = nil

        // Done: saved, read again, and nothing to undo into a note that is only read
        type(" and more", in: tv)
        XCTAssertTrue(s.setEditing(false))
        XCTAssertFalse(s.editing); XCTAssertFalse(tv.isEditable)
        XCTAssertEqual(try onDisk(m, id), words("first line", "second line — changed here and more"), "Done saves what was typed")
        XCTAssertFalse(tv.undoManager?.canUndo ?? false)
    }

    func testItSavesAMomentAfterTypingStopsWithoutBeingAsked() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        let s = try XCTUnwrap(m.session(for: id))
        let tv = try editor(s.editor, editable: false)
        s.setEditing(true)
        type(" two", in: tv)
        RunLoop.main.run(until: Date().addingTimeInterval(1.3))
        XCTAssertEqual(try onDisk(m, id), words("one two"))
        XCTAssertFalse(s.editor.dirty)
    }

    func testClosingTheWindowSavesWhatWasTyped() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        let s = try XCTUnwrap(m.session(for: id))
        let tv = try editor(s.editor, editable: false)
        s.setEditing(true)
        type(" two", in: tv)
        m.endSession(id)
        XCTAssertEqual(try onDisk(m, id), words("one two"))
        XCTAssertNil(m.sessions[id])
        // and so does everything that saves all that is open: quitting, the app going behind another one
        let s2 = try XCTUnwrap(m.session(for: id))
        let tv2 = try editor(s2.editor, editable: false)
        s2.setEditing(true)
        type(" three", in: tv2)
        XCTAssertTrue(m.saveEverything())
        XCTAssertEqual(try onDisk(m, id), words("one two three"))
    }

    func testAWindowThatStopsBeingInFrontSavesAtOnce() throws {
        let m = try makeModel()
        let mainView = try editor(m.editor)
        let id = try note(m, "Plan", words("one"), stay: true)
        let s = try XCTUnwrap(m.session(for: id))
        let own = try editor(s.editor, editable: false)
        s.setEditing(true)
        Windows.watchWindowsInFront(m)
        // typed in the main window, then another window is clicked: saved there and then, and shown in the other
        type(" main", in: mainView)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: mainView.window)
        XCTAssertEqual(try onDisk(m, id), words("one main"))
        XCTAssertEqual(s.editor.currentDoc(), words("one main"), "so typing in its own window starts from what was just typed in the main one")
        type(" own", in: own)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: own.window)
        XCTAssertEqual(try onDisk(m, id), words("one main own"))
        XCTAssertEqual(m.editor.currentDoc(), words("one main own"))
        XCTAssertFalse(m.editor.dirty); XCTAssertFalse(s.editor.dirty)
    }

    // MARK: - the same note in both windows

    func testTheMainWindowAndTheNotesOwnWindowStayInStep() throws {
        let m = try makeModel()
        let mainView = try editor(m.editor)
        let id = try note(m, "Plan", words("first line", "second line", "third line"), stay: true)
        XCTAssertEqual(m.openNoteID, id)
        // typed in the main window and not saved yet: the note's own window still opens on it
        type("!", in: mainView)
        let s = try XCTUnwrap(m.session(for: id))
        let own = try editor(s.editor, editable: false)
        XCTAssertEqual(s.editor.currentDoc(), words("first line", "second line", "third line!"))
        s.setEditing(true)

        // written in its own window → shown in the main one, at the place the main one was at
        mainView.setSelectedRange(NSRange(location: 14, length: 0))
        type("A ", at: 0, in: own)
        XCTAssertTrue(s.saveNow())
        XCTAssertEqual(m.editor.currentDoc(), words("A first line", "second line", "third line!"))
        XCTAssertFalse(m.editor.dirty)
        XCTAssertEqual(mainView.selectedRange().location, 14, "the main window keeps its place")
        XCTAssertEqual(m.openNote?.doc, words("A first line", "second line", "third line!"))

        // written in the main window → shown in its own
        own.setSelectedRange(NSRange(location: 5, length: 0))
        type(" Z", in: mainView)
        XCTAssertTrue(m.saveNow())
        XCTAssertEqual(s.editor.currentDoc(), words("A first line", "second line", "third line! Z"))
        XCTAssertFalse(s.editor.dirty)
        XCTAssertEqual(own.selectedRange().location, 5, "its own window keeps its place")
        XCTAssertEqual(try onDisk(m, id), words("A first line", "second line", "third line! Z"))

        // and on: each side starts from what the other saved, so nothing is lost going back and forth
        type(" Q", in: own)
        XCTAssertTrue(m.saveEverything())
        XCTAssertEqual(try onDisk(m, id), words("A first line", "second line", "third line! Z Q"))
        XCTAssertEqual(m.editor.currentDoc(), s.editor.currentDoc())

        // a note opened in the main window while its own window holds typing that is not saved yet
        m.createNote("Elsewhere", in: try XCTUnwrap(m.currentTab).id)
        type(" R", in: own)
        m.open(id)
        XCTAssertEqual(m.editor.currentDoc(), words("A first line", "second line", "third line! Z Q R"))
    }

    func testTypingThatIsNotSavedYetIsNeverReplacedByWhatAnotherPlaceSaved() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        let s = try XCTUnwrap(m.session(for: id))
        let own = try editor(s.editor, editable: false)
        s.setEditing(true)
        type(" typed here", in: own)
        // the file is written from somewhere else meanwhile (it cannot happen from the app's own windows, which
        // save the moment they stop being in front; an edit from outside the app can)
        try m.store.saveNote(try XCTUnwrap(m.library.node(id)).url, body: words("from outside").markup, showPictures: false, pictureWidth: NoteFile.defaultPictureWidth, keepVersions: 5)
        m.reload()
        XCTAssertEqual(s.editor.currentDoc(), words("one typed here"), "what was typed stays on screen")
        XCTAssertTrue(s.editor.dirty)
        // while it is only read there is nothing typed to protect: it shows what the file says
        XCTAssertTrue(s.setEditing(false))
        try m.store.saveNote(try XCTUnwrap(m.library.node(id)).url, body: words("from outside again").markup, showPictures: false, pictureWidth: NoteFile.defaultPictureWidth, keepVersions: 5)
        m.reload()
        XCTAssertEqual(s.editor.currentDoc(), words("from outside again"))
    }

    func testABoxTickedWhileReadingIsWrittenAndShowsInTheMainWindow() throws {
        let m = try makeModel()
        let mainView = try editor(m.editor)
        let doc = Doc(paras: [Para(kind: .check(false), runs: [Run("back up")]), Para(runs: [Run("words")])])
        let id = try note(m, "List", doc, stay: true)
        let s = try XCTUnwrap(m.session(for: id))
        _ = try editor(s.editor, editable: false)
        s.editor.onTick?(0, true, "back up")
        let want = Doc(paras: [Para(kind: .check(true), runs: [Run("back up")]), Para(runs: [Run("words")])])
        XCTAssertEqual(try onDisk(m, id), want)
        XCTAssertEqual(m.editor.currentDoc(), want)
        XCTAssertEqual(s.editor.currentDoc(), want)
        _ = mainView
    }

    // MARK: - attached files, deleting, links

    func testAnAttachedFileNoLongerLinkedGoesOnlyWhenTheLastPlaceIsDoneWithTheNote() throws {
        let m = try makeModel()
        let mainView = try editor(m.editor)
        let id = try note(m, "Files", words("words"), stay: true)
        let url = try XCTUnwrap(m.library.node(id)).url
        let source = base.appendingPathComponent("report.txt")
        try "a report".write(to: source, atomically: true, encoding: .utf8)
        m.attach([source])
        XCTAssertTrue(m.saveNow())
        XCTAssertEqual(m.store.attachments(of: url), ["report.txt"])

        let s = try XCTUnwrap(m.session(for: id))
        let own = try editor(s.editor, editable: false)
        s.setEditing(true)
        // the link is taken out in the note's own window
        own.setSelectedRange(NSRange(location: 0, length: own.string.utf16.count))
        own.insertText("no link now", replacementRange: own.selectedRange())
        XCTAssertTrue(s.saveNow())
        // the main window leaves the note: the file stays, because its own window can still undo the link back
        m.createNote("Elsewhere", in: try XCTUnwrap(m.currentTab).id)
        XCTAssertEqual(m.store.attachments(of: url), ["report.txt"])
        // Done in its own window: now nobody can bring the link back, and the file goes to the Trash
        XCTAssertTrue(s.setEditing(false))
        XCTAssertEqual(m.store.attachments(of: url), [])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trash.path).filter { $0.hasSuffix("report.txt") }.count, 1, "to the Trash, not deleted for good")
        _ = mainView
    }

    func testFilesAreAttachedToTheNoteInTheWindowTheyAreDroppedOn() throws {
        let m = try makeModel()
        _ = try editor(m.editor)
        let id = try note(m, "Files", words("words"))
        let other = try XCTUnwrap(m.openNoteID)
        XCTAssertNotEqual(other, id)
        let s = try XCTUnwrap(m.session(for: id))
        let own = try editor(s.editor, editable: false)
        let source = base.appendingPathComponent("report.txt")
        try "a report".write(to: source, atomically: true, encoding: .utf8)
        s.attach([source])
        XCTAssertEqual(m.store.attachments(of: try XCTUnwrap(m.library.node(id)).url), [], "nothing is attached to a note that is only being read")
        s.setEditing(true)
        own.setSelectedRange(NSRange(location: 0, length: 0))
        s.attach([source])
        XCTAssertTrue(s.saveNow())
        XCTAssertEqual(m.store.attachments(of: try XCTUnwrap(m.library.node(id)).url), ["report.txt"])
        XCTAssertEqual(m.store.attachments(of: try XCTUnwrap(m.library.node(other)).url), [], "not to the note in the main window")
        XCTAssertEqual(try onDisk(m, id).attachmentNames, ["report.txt"])
    }

    func testANoteThatIsDeletedTakesItsWindowWithIt() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        let s = try XCTUnwrap(m.session(for: id))
        _ = try editor(s.editor, editable: false)
        s.setEditing(true)
        m.delete(id)
        XCTAssertNil(m.library.node(id))
        XCTAssertNil(m.sessions[id])
    }

    func testALinkAddedInANotesOwnWindowCannotGoToThatNoteItself() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        let other = try XCTUnwrap(m.openNoteID)
        let s = try XCTUnwrap(m.session(for: id))
        XCTAssertFalse(m.notesToLink(matching: "", from: s.hostedNoteID).contains { $0.id == id })
        XCTAssertTrue(m.notesToLink(matching: "", from: s.hostedNoteID).contains { $0.id == other })
        XCTAssertTrue(m.notesToLink(matching: "").contains { $0.id == id }, "from the main window, whose note is another one, it can")
    }

    // MARK: - the window itself

    func testTheEditButtonAndTheDoneButtonAreRealButtonsInTheWindow() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("first line", "second line"))
        let s = try XCTUnwrap(m.session(for: id))
        // a window that is really there (SwiftUI only answers presses in one that is), kept off the screen
        let w = OffScreenWindow(contentRect: NSRect(x: 0, y: 0, width: 840, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        windows.append(w)
        w.contentView = NSHostingView(rootView: NoteWindow(session: s).environmentObject(m).font(DS.body))
        w.setContentSize(NSSize(width: 840, height: 600))
        w.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        w.actsInFront = true
        w.orderFrontRegardless()
        func settle(_ seconds: Double = 0.25) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        settle(0.4)
        func find(_ view: NSView) -> NoteTextView? {
            if let tv = view as? NoteTextView { return tv }
            for v in view.subviews { if let found = find(v) { return found } }
            return nil
        }
        let tv = try XCTUnwrap(find(try XCTUnwrap(w.contentView)))
        XCTAssertFalse(tv.isEditable)
        // the button sits at the right end of the strip along the top (36 points high)
        func clickTopRight() {
            let content = try! XCTUnwrap(w.contentView)
            let p = content.convert(NSPoint(x: content.bounds.width - 44, y: content.isFlipped ? 18 : content.bounds.height - 18), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                w.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!)
            }
            settle()
        }
        clickTopRight()
        XCTAssertTrue(s.editing, "a click on Edit starts writing")
        XCTAssertTrue(tv.isEditable)
        XCTAssertTrue(w.firstResponder === tv, "and the insertion point is in the note, ready to type")
        tv.insertText("typed ", replacementRange: NSRange(location: 0, length: 0))
        clickTopRight()
        XCTAssertFalse(s.editing, "a click on Done stops it")
        XCTAssertFalse(tv.isEditable)
        XCTAssertEqual(try onDisk(m, id), words("typed first line", "second line"))
    }

    // MARK: - the formatting bar, now shared by both windows

    func testTheFormattingBarHearsWhenPicturesAreSwitchedOnOrOff() throws {
        let m = try makeModel()
        _ = try editor(m.editor)
        m.createNote("Pictures", in: try XCTUnwrap(m.currentTab).id)
        // the bar watches the editor (not the whole model): its picture button and size control follow this
        var heard = 0
        let watch = m.editor.objectWillChange.sink { heard += 1 }
        let was = m.editor.showPictures
        m.setShowPictures(!was)
        XCTAssertEqual(m.editor.showPictures, !was)
        XCTAssertGreaterThan(heard, 0)
        heard = 0
        m.setPictureWidth(240)
        XCTAssertGreaterThan(heard, 0)
        watch.cancel()
    }
}
