// A save that fails is tried again by itself, and the note says so: "Not saved yet. Trying again." under its
// title, the message shown for the first failure only, a retry every `retryEvery` seconds and when the app comes
// back to the front. The same for a note in a window of its own. (A save is made to fail as in the Dec 13 review's
// tests: the note's folder loses its write permission.)
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class SaveRetryAppTests: XCTestCase {
    private var base: URL!
    private var windows: [NSWindow] = []
    private var locked: [URL] = []

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-retry-\(UUID().uuidString)")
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
        unlock()
        windows.forEach { $0.close() }; windows = []
        if let base { try? FileManager.default.removeItem(at: base) }
    }

    /// The editor as the app makes it, in a window that is never shown.
    private func editor(_ controller: EditorController, editable: Bool = true) throws -> NoteTextView {
        let scroll = NoteEditorView.makeScrollView(controller: controller, editable: editable)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = scroll
        windows.append(w)
        return try XCTUnwrap(scroll.documentView as? NoteTextView)
    }

    /// A note with this text, made and saved, and open in the main window.
    private func note(_ m: AppModel, _ title: String, _ doc: Doc) throws -> String {
        m.createNote(title, in: try XCTUnwrap(m.currentTab).id)
        let id = try XCTUnwrap(m.openNoteID)
        try m.store.saveNote(try XCTUnwrap(m.library.node(id)).url, body: doc.markup, showPictures: false, pictureWidth: NoteFile.defaultPictureWidth, keepVersions: 5)
        m.reload()
        m.closeNote(); m.open(id)
        return id
    }

    private func ownWindow(_ m: AppModel, _ id: String) throws -> (NoteSession, NSWindow) {
        Windows.orderFront = { _ in }
        addTeardownBlock { @MainActor in Windows.orderFront = { $0.makeKeyAndOrderFront(nil) } }
        Windows.showNote(id, model: m, editing: true)
        let w = try XCTUnwrap(Windows.window(key: Windows.noteKey(id)))
        windows.append(w)
        return (try XCTUnwrap(m.sessions[id]), w)
    }

    private func words(_ lines: String...) -> Doc { Doc(paras: lines.map { Para(runs: [Run($0)]) }) }
    private func onDisk(_ m: AppModel, _ id: String) throws -> Doc { try m.store.readNote(try XCTUnwrap(m.library.node(id)).url).doc }
    private func type(_ text: String, in tv: NoteTextView) {
        tv.setSelectedRange(NSRange(location: tv.string.utf16.count, length: 0))
        tv.insertText(text, replacementRange: tv.selectedRange())
    }
    /// The note's folder can no longer be written in: every save of it fails until `unlock`.
    private func lock(_ m: AppModel, _ id: String) throws {
        let url = try XCTUnwrap(m.library.node(id)).url
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path)
        locked.append(url)
    }
    private func unlock() { for url in locked { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }; locked = [] }
    /// Lets the app run (its timers, its notifications) until `done`, for a few seconds at most.
    private func run(until done: () -> Bool, seconds: Double = 5) {
        let end = Date().addingTimeInterval(seconds)
        while !done() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }

    func testASaveThatFailsLeavesTheNoteNotSavedYetAndTellsThePersonOnlyTheFirstTime() throws {
        let m = try makeModel()
        let tv = try editor(m.editor)
        let id = try note(m, "Plan", words("one"))
        XCTAssertNil(m.saveProblem)
        XCTAssertFalse(m.retrying)
        type(" two", in: tv)
        try lock(m, id)

        XCTAssertFalse(m.saveNow())
        let why = try XCTUnwrap(m.saveProblem, "the note knows it holds words that are not saved")
        XCTAssertEqual(m.problem, why, "the message is shown the first time")
        XCTAssertTrue(m.retrying, "and the app keeps trying")
        XCTAssertTrue(SavedLine.reason(why).hasPrefix(why), "resting the pointer on the line gives the reason")
        XCTAssertEqual(SavedLine.notSaved, "Not saved yet. Trying again.")

        m.problem = nil   // OK pressed
        m.retryUnsaved()
        XCTAssertNil(m.problem, "not shown again for a retry")
        type(" three", in: tv)
        XCTAssertFalse(m.saveNow())
        XCTAssertNil(m.problem, "nor when typing tries again while the trouble lasts")
        XCTAssertNotNil(m.saveProblem)

        // the folder can be written again: the next retry works, and the line says "Saved …" again
        unlock()
        let before = Date()
        m.retryUnsaved()
        XCTAssertNil(m.saveProblem)
        XCTAssertFalse(m.retrying, "nothing left to try")
        XCTAssertNil(m.problem)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(m.savedAt), before.addingTimeInterval(-1))
        XCTAssertEqual(try onDisk(m, id), words("one two three"))

        // a failure after a save has worked is told again
        type(" four", in: tv)
        try lock(m, id)
        XCTAssertFalse(m.saveNow())
        XCTAssertNotNil(m.problem, "a new trouble is shown again")
    }

    func testTheAppTriesAgainByItselfAfterAWhileAndWhenItComesBackToTheFront() throws {
        let m = try makeModel()
        m.retryEvery = 0.2
        let tv = try editor(m.editor)
        let id = try note(m, "Plan", words("one"))
        type(" two", in: tv)
        try lock(m, id)
        XCTAssertFalse(m.saveNow())
        m.problem = nil
        unlock()
        run(until: { m.saveProblem == nil })
        XCTAssertNil(m.saveProblem, "tried again by itself, and it worked")
        XCTAssertFalse(m.retrying)
        XCTAssertEqual(try onDisk(m, id), words("one two"))
        XCTAssertNil(m.problem)

        // when the app comes back to the front (the timer is far off here)
        m.retryEvery = 600
        type(" three", in: tv)
        try lock(m, id)
        XCTAssertFalse(m.saveNow())
        unlock()
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        run(until: { m.saveProblem == nil }, seconds: 2)
        XCTAssertNil(m.saveProblem)
        XCTAssertEqual(try onDisk(m, id), words("one two three"))
    }

    func testANoteInItsOwnWindowSaysNotSavedYetAndIsTriedAgainTheSameWay() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        m.closeNote()
        let (s, _) = try ownWindow(m, id)
        let tv = try editor(s.editor, editable: true)
        type(" two", in: tv)
        try lock(m, id)

        XCTAssertFalse(s.saveNow())
        let why = try XCTUnwrap(s.saveProblem)
        XCTAssertEqual(s.problem, why, "its own window shows the message the first time")
        XCTAssertNil(m.saveProblem, "the main window's note is not the one in trouble")
        XCTAssertTrue(m.retrying)
        s.problem = nil
        m.retryUnsaved()
        XCTAssertNil(s.problem, "not again for a retry")
        XCTAssertNotNil(s.saveProblem)

        unlock()
        m.retryUnsaved()
        XCTAssertNil(s.saveProblem)
        XCTAssertFalse(m.retrying)
        XCTAssertEqual(try onDisk(m, id), words("one two"))
        XCTAssertTrue(s.editing, "still being written in")

        // by itself after a while, as in the main window
        m.retryEvery = 0.2
        type(" three", in: tv)
        try lock(m, id)
        XCTAssertFalse(s.saveNow())
        XCTAssertNotNil(s.problem, "a save has worked since, so this failure is told again")
        s.problem = nil
        unlock()
        run(until: { s.saveProblem == nil })
        XCTAssertNil(s.saveProblem)
        XCTAssertNil(s.problem)
        XCTAssertEqual(try onDisk(m, id), words("one two three"))
    }

    func testNothingIsTriedAgainWhenNothingIsWaiting() throws {
        let m = try makeModel()
        let tv = try editor(m.editor)
        let id = try note(m, "Plan", words("one"))
        m.retryUnsaved()
        XCTAssertNil(m.saveProblem)
        XCTAssertFalse(m.retrying)
        // words typed and not saved yet, but no save has failed: the retry leaves them to the save that typing asks for
        type(" two", in: tv)
        m.retryUnsaved()
        XCTAssertEqual(try onDisk(m, id), words("one"), "a retry only tries again what failed")
        XCTAssertTrue(m.editor.dirty)
        XCTAssertFalse(m.retrying)
        XCTAssertTrue(m.saveNow())
        XCTAssertEqual(try onDisk(m, id), words("one two"))
        XCTAssertFalse(m.retrying)
    }

    func testLeavingANoteThatCannotBeSavedStillAsksAndLeavingItAnywayStopsTheTrying() throws {
        let m = try makeModel()
        let tv = try editor(m.editor)
        let id = try note(m, "Plan", words("one"))
        let other = try note(m, "Other", words("x"))
        m.open(id)
        type(" two", in: tv)
        try lock(m, id)
        XCTAssertFalse(m.saveNow())
        m.problem = nil
        var asked: [String] = []
        m.confirm = { title, _, button in asked.append(title + " | " + button); return false }   // Cancel
        m.open(other)
        XCTAssertEqual(asked, ["“Plan” could not be saved | Leave Anyway"], "the same question as before")
        XCTAssertEqual(m.openNoteID, id)
        XCTAssertNotNil(m.saveProblem)
        XCTAssertTrue(m.retrying)
        XCTAssertNil(m.problem, "one question, no message")
        // Leave Anyway: the words are given up by choice, and there is nothing left to try again
        m.confirm = { _, _, _ in true }
        m.open(other)
        XCTAssertEqual(m.openNoteID, other)
        XCTAssertNil(m.saveProblem)
        XCTAssertFalse(m.retrying)
    }

    func testClosingANotesOwnWindowAnywayStopsTheTrying() throws {
        let m = try makeModel()
        let id = try note(m, "Plan", words("one"))
        m.closeNote()
        let (s, w) = try ownWindow(m, id)
        let tv = try editor(s.editor, editable: true)
        type(" two", in: tv)
        try lock(m, id)
        XCTAssertFalse(s.saveNow())
        XCTAssertTrue(m.retrying)
        m.confirm = { _, _, _ in true }   // Leave Anyway
        XCTAssertEqual(w.delegate?.windowShouldClose?(w), true)
        w.close()
        XCTAssertNil(m.sessions[id])
        XCTAssertFalse(m.retrying)
    }
}
