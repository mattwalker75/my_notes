// The review of Dec 13 2026, app side: the note windows and the app's model. One test per finding that was fixed.
// (The other findings of that review have their tests in the ReviewDec13…Tests files beside this one and in the core's.)
import XCTest
import AppKit
import SwiftUI
import Combine
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class ReviewDec13AppTests: XCTestCase {
    private var base: URL!
    private var windows: [NSWindow] = []
    private var locked: [URL] = []

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-review13-\(UUID().uuidString)")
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
        for url in locked { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
        locked = []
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

    /// A note with this text, made and saved. The main window then has another note open, unless `stay`.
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
    /// The note's folder can no longer be written in: every save of it fails until `unlock`.
    private func lock(_ m: AppModel, _ id: String) throws {
        let url = try XCTUnwrap(m.library.node(id)).url
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path)
        locked.append(url)
    }
    private func unlock() { for url in locked { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }; locked = [] }

    // MARK: - a note in a window of its own

    /// Found: after its own save the window looked at the file again, saw a text without the empty last line (a
    /// file never keeps blank lines at its end) and put that in place of what was on screen: a Return typed at
    /// the end of the note was taken away again 0.8 s later, with the insertion point and Undo.
    func testAnEmptyLineTypedAtTheEndOfANoteInItsOwnWindowStaysWhenTheNoteSavesItself() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("abc"))
        let s = try XCTUnwrap(m.session(for: id))
        let tv = try editor(s.editor, editable: false)
        s.setEditing(true)
        type("\n", in: tv)
        XCTAssertEqual(tv.string, "abc\n")
        XCTAssertTrue(s.saveNow())
        XCTAssertEqual(tv.string, "abc\n", "the new line is still there after the save")
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 4, length: 0), "and the insertion point is still on it")
        // …also when something else makes the window look at its file again (a tag set from the folder tree)
        m.setTags(id, ["x"])
        XCTAssertEqual(tv.string, "abc\n")
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 4, length: 0))
        // several empty lines, and a line that holds only spaces
        type("\n   \n", in: tv)
        XCTAssertTrue(s.saveNow())
        XCTAssertEqual(tv.string, "abc\n\n   \n")
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 9, length: 0))
        // typing carries on where the person is
        type("def", in: tv)
        XCTAssertTrue(s.saveNow())
        XCTAssertEqual(try onDisk(m, id).paras.map { $0.runs.map(\.text).joined() }, ["abc", "", "   ", "def"])
        XCTAssertEqual(tv.string, "abc\n\n   \ndef")
        // what really was written somewhere else is still shown
        try m.store.saveNote(try XCTUnwrap(m.library.node(id)).url, body: words("from outside").markup, showPictures: false, pictureWidth: NoteFile.defaultPictureWidth, keepVersions: 5)
        m.reload()
        XCTAssertEqual(tv.string, "from outside")
    }

    /// Found: changing the notes folder in Settings left such windows open on notes of the old folder; what was
    /// typed in them afterwards was dropped without a word.
    func testChangingTheNotesFolderSavesAndClosesNotesOpenInTheirOwnWindows() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        let oldRoot = m.store.root
        let oldNote = try XCTUnwrap(m.library.node(id)).url
        let s = try XCTUnwrap(m.session(for: id))
        let tv = try editor(s.editor, editable: false)
        s.setEditing(true)
        type(" two", in: tv)
        m.useNotesFolder(base.appendingPathComponent("Other notes"))
        XCTAssertEqual(try NotesStore(root: oldRoot).readNote(oldNote).doc, words("one two"), "what was typed went into the folder that was left")
        XCTAssertTrue(m.sessions.isEmpty, "and no window stays open on a note of the old folder")
        XCTAssertNil(m.library.node(id))
    }

    // MARK: - a note that cannot be saved

    /// Found: opening another note (or another tab, or closing the note) after a save had failed went ahead and
    /// put the other note in the editor: the words that could not be written were then nowhere.
    func testANoteThatCannotBeSavedIsNotLeftWithoutAsking() throws {
        let m = try makeModel()
        let tv = try editor(m.editor)
        let tab = try XCTUnwrap(m.currentTab).id
        m.createNote("B", in: tab)
        let b = try XCTUnwrap(m.openNoteID)
        m.createNote("A", in: tab)
        let a = try XCTUnwrap(m.openNoteID)
        m.createTab("Second")
        let second = try XCTUnwrap(m.library.tabs.first { $0.title == "Second" }).id
        m.selectTab(tab); m.open(a)
        type("words that matter", in: tv)
        try lock(m, a)
        var asked: [String] = []
        m.confirm = { title, _, button in asked.append(title + " | " + button); return false }   // Cancel: stay on the note

        m.open(b)
        XCTAssertEqual(m.openNoteID, a, "still on the note")
        XCTAssertEqual(tv.string, "words that matter", "with the words in it")
        XCTAssertTrue(m.editor.dirty, "and they are still waiting to be saved")
        XCTAssertEqual(asked, ["“A” could not be saved | Leave Anyway"])
        m.selectTab(second)
        XCTAssertEqual(m.selectedTab, tab, "another tab is not shown either")
        XCTAssertEqual(m.openNoteID, a)
        m.closeNote()
        XCTAssertEqual(m.openNoteID, a)
        m.useNotesFolder(base.appendingPathComponent("Other notes"))
        XCTAssertEqual(m.openNoteID, a, "nor is the notes folder changed")
        XCTAssertEqual(tv.string, "words that matter")
        XCTAssertEqual(asked.count, 4, "asked each time")

        // once it can be written again, leaving just works and the words are in the file
        unlock()
        asked = []
        m.open(b)
        XCTAssertEqual(m.openNoteID, b)
        XCTAssertEqual(asked, [])
        XCTAssertEqual(try onDisk(m, a), words("words that matter"))

        // Leave Anyway gives the words up, by choice, and is not asked about twice
        m.open(a)
        type(" and more", in: tv)
        try lock(m, a)
        m.confirm = { title, _, _ in asked.append(title); return true }
        m.selectTab(second)
        XCTAssertEqual(m.selectedTab, second)
        XCTAssertNil(m.openNoteID)
        XCTAssertEqual(asked, ["“A” could not be saved"])
        unlock()
        XCTAssertEqual(try onDisk(m, a), words("words that matter"), "the file keeps what was last saved")
    }

    // MARK: - what is showing

    /// Found: with search results showing, a note opened from the folder tree (a click, the arrow keys, New Note,
    /// Duplicate) was opened underneath them, out of sight, and typing went into it.
    func testOpeningANoteWhileSearchResultsShowPutsTheSearchAway() throws {
        let m = try makeModel()
        _ = try editor(m.editor)
        let a = try note(m, "Alpha", words("word one"))
        let b = try note(m, "Beta", words("word two"))
        m.open(a)
        m.query = "word"
        XCTAssertTrue(m.isSearching)
        m.open(b)
        XCTAssertEqual(m.openNoteID, b)
        XCTAssertFalse(m.isSearching, "the note is shown, not hidden under the results")
        // the note that is already open, clicked again in the tree
        m.query = "word"
        m.open(b)
        XCTAssertFalse(m.isSearching)
        // a new note
        m.query = "word"
        m.createNote("Gamma", in: try XCTUnwrap(m.currentTab).id)
        XCTAssertFalse(m.isSearching)
        XCTAssertEqual(m.openNote?.title, "Gamma")
    }

    /// Found: a tab remembered the note that was open when it was left, and reopened it even after the note had
    /// been moved to another tab: the tab strip showed one tab and the note pane a note from another.
    func testATabDoesNotReopenANoteThatWasMovedToAnotherTab() throws {
        let m = try makeModel()
        _ = try editor(m.editor)
        let one = try XCTUnwrap(m.currentTab).id
        m.createNote("A", in: one)
        let a = try XCTUnwrap(m.openNoteID)
        m.createTab("Two")
        let two = try XCTUnwrap(m.library.tabs.first { $0.title == "Two" }).id
        // tab One remembers A as the note it had open
        m.selectTab(two); m.selectTab(one)
        XCTAssertEqual(m.openNoteID, a)
        m.move(a, into: two)
        XCTAssertEqual(m.library.tab(containing: a)?.id, two)
        // its new tab shows it (it is still the open note)…
        m.selectTab(two)
        XCTAssertEqual(m.openNoteID, a)
        // …and its old tab does not, though that tab remembered it
        m.selectTab(one)
        XCTAssertNil(m.openNoteID, "the tab it was moved out of shows no note")
        XCTAssertNil(m.selected)
        // a tab still remembers a note of its own, and each tab its own
        m.createNote("Stays", in: one)
        let stays = try XCTUnwrap(m.openNoteID)
        m.selectTab(two)
        XCTAssertEqual(m.openNoteID, a)
        m.selectTab(one)
        XCTAssertEqual(m.openNoteID, stays)
    }

    // MARK: - the windows themselves (made as the app makes them, but never put on the screen)

    /// A note's own window through `Windows.showNote`, kept off the screen.
    private func ownWindow(_ m: AppModel, _ id: String, editing: Bool = false) throws -> (NoteSession, NSWindow) {
        Windows.orderFront = { _ in }
        addTeardownBlock { @MainActor in Windows.orderFront = { $0.makeKeyAndOrderFront(nil) } }
        Windows.showNote(id, model: m, editing: editing)
        let w = try XCTUnwrap(Windows.window(key: Windows.noteKey(id)))
        windows.append(w)
        return (try XCTUnwrap(m.sessions[id]), w)
    }

    /// Found: the window kept the note's old name in its title bar (and in the Window menu) after a rename.
    func testANotesOwnWindowIsNamedAfterTheNoteAlsoAfterARename() throws {
        let m = try makeModel()
        let id = try note(m, "Alpha", words("one"))
        let (_, w) = try ownWindow(m, id)
        XCTAssertEqual(w.title, "Alpha")
        m.rename(id, to: "Beta")
        XCTAssertEqual(w.title, "Beta")
        XCTAssertTrue(Windows.window(key: Windows.noteKey(id)) === w, "the same window: nothing was closed and opened again")
    }

    /// Found: what a closing window left behind was cleared a moment later, so the same note opened again straight
    /// away got the old, closed window back and then lost its session: a window the app no longer saved.
    func testANoteOpenedAgainStraightAfterItsWindowClosedGetsAWindowTheAppKnows() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        let (first, w1) = try ownWindow(m, id, editing: true)
        w1.close()
        XCTAssertNil(m.sessions[id], "closing ends the note's time in that window at once")
        XCTAssertNil(Windows.window(key: Windows.noteKey(id)))
        let (second, w2) = try ownWindow(m, id, editing: true)
        XCTAssertFalse(w2 === w1); XCTAssertFalse(second === first)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertTrue(m.sessions[id] === second, "and the new window still has its session a moment later")
        // what is typed in it is saved by everything that saves all that is open
        let tv = try editor(second.editor, editable: true)
        type(" two", in: tv)
        XCTAssertTrue(m.saveEverything())
        XCTAssertEqual(try onDisk(m, id), words("one two"))
    }

    /// Found: closing a note's own window when its words could not be saved closed it all the same; the words
    /// were gone and the message about it was shown on nothing.
    func testANotesOwnWindowThatCannotSaveAsksBeforeItClosesOrTheAppQuits() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        let (s, w) = try ownWindow(m, id, editing: true)
        let tv = try editor(s.editor, editable: true)
        type(" two", in: tv)
        try lock(m, id)
        var asked: [String] = []
        m.confirm = { title, _, button in asked.append(title + " | " + button); return false }   // Cancel: keep it open
        XCTAssertEqual(w.delegate?.windowShouldClose?(w), false, "the red button does not close it")
        XCTAssertEqual(asked, ["“Plan” could not be saved | Leave Anyway"])
        XCTAssertTrue(m.sessions[id] === s)
        XCTAssertEqual(tv.string, "one two"); XCTAssertTrue(s.editor.dirty)
        XCTAssertNil(s.problem, "one question, not a question and a message")
        // quitting is refused in the same way, and so is changing the notes folder
        XCTAssertFalse(m.leaveEverything())
        m.useNotesFolder(base.appendingPathComponent("Other notes"))
        XCTAssertTrue(m.sessions[id] === s)
        XCTAssertEqual(asked.count, 3)
        // once the words can be written, the window closes and they are in the file
        unlock()
        asked = []
        XCTAssertEqual(w.delegate?.windowShouldClose?(w), true)
        XCTAssertEqual(asked, [])
        w.close()
        XCTAssertNil(m.sessions[id])
        XCTAssertEqual(try onDisk(m, id), words("one two"))
        // Leave Anyway closes it and gives the words up, by choice
        let (s2, w2) = try ownWindow(m, id, editing: true)
        let tv2 = try editor(s2.editor, editable: true)
        type(" three", in: tv2)
        try lock(m, id)
        m.confirm = { _, _, _ in true }
        XCTAssertEqual(w2.delegate?.windowShouldClose?(w2), true)
        w2.close()
        unlock()
        XCTAssertEqual(try onDisk(m, id), words("one two"))
        // a note that is only being read is never asked about
        let (s3, w3) = try ownWindow(m, id)
        XCTAssertFalse(s3.editing)
        m.confirm = { _, _, _ in XCTFail("nothing to ask"); return false }
        XCTAssertEqual(w3.delegate?.windowShouldClose?(w3), true)
        XCTAssertTrue(m.leaveEverything())
    }

    /// Found: Duplicate, Export and Print in the File menu went by the main window's note alone: greyed out with
    /// a note's own window in front and nothing open in the main window, and Duplicate copied the wrong note.
    func testTheFileMenusNoteCommandsAreOnWheneverANoteIsOpenAnywhere() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        m.closeNote()
        XCTAssertFalse(m.anyNoteOpen)
        var heard = 0
        let watch = m.objectWillChange.sink { heard += 1 }
        let s = try XCTUnwrap(m.session(for: id))
        XCTAssertTrue(m.anyNoteOpen, "a note in a window of its own counts")
        XCTAssertGreaterThan(heard, 0, "and the menus hear of it")
        heard = 0
        m.endSession(id)
        XCTAssertFalse(m.anyNoteOpen)
        XCTAssertGreaterThan(heard, 0)
        watch.cancel()
        _ = s
    }

    // MARK: - found when the fixes were checked

    /// Checked: the question is a window of its own, and while it is up it is the window in front. The note's
    /// window behind it stopped being that, saved again (the app saves a window the moment it stops being in
    /// front), failed again and said so: after the question came a message about the same thing.
    func testTheQuestionAboutANoteThatCannotBeSavedIsTheOnlyThingShown() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        let (s, w) = try ownWindow(m, id, editing: true)
        let tv = try editor(s.editor, editable: true)
        type(" two", in: tv)
        try lock(m, id)
        var asked = 0
        // as the real question does: its window takes the keys from the window it is asked about
        m.confirm = { _, _, _ in asked += 1; NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: w); return false }
        XCTAssertEqual(w.delegate?.windowShouldClose?(w), false)
        XCTAssertEqual(asked, 1)
        XCTAssertNil(s.problem, "one question, and no message after it")
        unlock(); w.close()
        XCTAssertEqual(try onDisk(m, id), words("one two"))

        // the same in the main window, when another note is clicked
        let mainText = try editor(m.editor)
        let a = try note(m, "A", words("a"), stay: true)
        let b = try note(m, "B", words("b"), stay: true)
        m.open(a)
        XCTAssertNil(m.problem)
        type(" more", in: mainText)
        try lock(m, a)
        m.confirm = { _, _, _ in asked += 1; NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: mainText.window); return false }
        m.open(b)
        XCTAssertEqual(m.openNoteID, a)
        XCTAssertEqual(asked, 2)
        XCTAssertNil(m.problem, "one question, and no message after it")
    }

    /// Checked: a link to a note in another tab (or Back, a recent note, a search result) showed that other tab
    /// first and only then tried to leave the note that could not be saved. With Cancel the note stayed open, but
    /// under the other tab: the tab strip showed one tab and the note pane a note from another.
    func testANoteThatCannotBeSavedKeepsItsOwnTabWhenSomethingLeadsToAnotherTab() throws {
        let m = try makeModel()
        let tv = try editor(m.editor)
        let one = try XCTUnwrap(m.currentTab).id
        m.createNote("A", in: one)
        let a = try XCTUnwrap(m.openNoteID)
        m.createTab("Two")
        let two = try XCTUnwrap(m.library.tabs.first { $0.title == "Two" }).id
        m.createNote("B", in: two)
        let b = try XCTUnwrap(m.openNoteID)
        m.selectTab(one)
        XCTAssertEqual(m.openNoteID, a)
        type("words that matter", in: tv)
        try lock(m, a)
        var asked = 0
        m.confirm = { _, _, _ in asked += 1; return false }   // Cancel: stay on the note
        m.reveal(b)
        XCTAssertEqual(m.openNoteID, a)
        XCTAssertEqual(m.selectedTab, one, "the tab shown is still the one the note is in")
        XCTAssertEqual(asked, 1)
        // Leave Anyway: asked once, and the other note is shown in its own tab
        m.confirm = { _, _, _ in asked += 1; return true }
        m.reveal(b)
        XCTAssertEqual(asked, 2)
        XCTAssertEqual(m.openNoteID, b)
        XCTAssertEqual(m.selectedTab, two)
    }

    /// Checked: quitting (or changing the notes folder) left the main window's note first, which removes the
    /// attached files its text no longer links to, and only then asked about a window of its own that could not
    /// save. With Cancel nothing was left after all, but the files were gone: an Undo brought back a link to a
    /// file that was in the Trash.
    func testQuittingThatIsCalledOffLeavesTheAttachedFilesOfTheMainWindowsNoteAlone() throws {
        let m = try makeModel()
        _ = try editor(m.editor)
        let other = try note(m, "Other", words("one"))
        let url = try XCTUnwrap(m.openNoteNode).url
        let src = base.appendingPathComponent("file.txt")
        try "x".write(to: src, atomically: true, encoding: .utf8)
        m.attach([src]); XCTAssertTrue(m.saveNow())
        XCTAssertTrue(m.editor.removeLinks(toFile: "file.txt"))   // the link is taken out; an Undo can bring it back
        let (s, _) = try ownWindow(m, other, editing: true)
        let tv = try editor(s.editor, editable: true)
        type(" two", in: tv)
        try lock(m, other)
        m.confirm = { _, _, _ in false }   // Cancel: don't quit
        XCTAssertFalse(m.leaveEverything())
        XCTAssertEqual(m.store.attachments(of: url), ["file.txt"], "the main window's note was not left, so its file stays")
        m.useNotesFolder(base.appendingPathComponent("Other notes"))
        XCTAssertEqual(m.store.attachments(of: url), ["file.txt"])
        // once nothing calls it off, leaving does remove it
        unlock()
        XCTAssertTrue(m.leaveEverything())
        XCTAssertEqual(m.store.attachments(of: url), [])
    }
}
