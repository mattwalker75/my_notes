// Quick notes, the app's part: saving from the Quick Note window into the tab of Settings › General, the note open
// in the main window left as it is (and saved first), the window keeping or emptying its words, what it says when
// it can't save, and its keys. (The shortcut for the whole system can't be pressed from a test: GlobalShortcut is
// kept small for that reason.)
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class QuickNoteAppTests: XCTestCase {
    private var base: URL!
    private var windows: [NSWindow] = []
    private var locked: [URL] = []

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-quicknote-\(UUID().uuidString)")
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        let model = AppModel(home: home)
        let trash = base.appendingPathComponent("Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        model.store.trash = { url in try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)) }
        model.confirm = { _, _, _ in true }
        // the Quick Note window is made but never put on the screen
        QuickNoteWindow.orderFront = { _ in }
        QuickNoteWindow.draft.text = ""; QuickNoteWindow.draft.problem = nil
        return model
    }

    override func tearDown() async throws {
        for url in locked { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
        locked = []
        QuickNoteWindow.cancel()
        QuickNoteWindow.draft.text = ""; QuickNoteWindow.draft.problem = nil
        QuickNoteWindow.orderFront = { $0.makeKeyAndOrderFront(nil) }
        windows.forEach { $0.close() }; windows = []
        if let base { try? FileManager.default.removeItem(at: base) }
    }

    /// The editor as the app makes it, in a window that is never shown.
    private func editor(_ controller: EditorController) throws -> NoteTextView {
        let scroll = NoteEditorView.makeScrollView(controller: controller, editable: true)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = scroll
        windows.append(w)
        return try XCTUnwrap(scroll.documentView as? NoteTextView)
    }

    private func quickNotesTab(_ m: AppModel) -> Node? { m.library.tabs.first { $0.title == QuickNote.tabTitle } }

    func testAQuickNoteIsSavedInTheTabNamedQuickNotesAndTheTreeShowsIt() throws {
        let m = try makeModel()
        XCTAssertEqual(m.quickNotePlace, "Quick Notes")
        XCTAssertNil(m.saveQuickNote("\n\nCall the garage\nAbout the winter tyres."))
        let tab = try XCTUnwrap(quickNotesTab(m))
        XCTAssertEqual(tab.children.map(\.title), ["Call the garage"])
        let note = try XCTUnwrap(tab.children.first)
        XCTAssertEqual(note.text, "About the winter tyres.")
        XCTAssertEqual(try m.store.readNote(note.url).doc.plainText, "About the winter tyres.")
        // a second one with the same first line gets a name of its own, in the same tab
        XCTAssertNil(m.saveQuickNote("call the garage"))
        XCTAssertEqual(try XCTUnwrap(quickNotesTab(m)).children.map(\.title), ["Call the garage", "call the garage 2"])
        XCTAssertEqual(m.library.tabs.filter { $0.title == QuickNote.tabTitle }.count, 1)
    }

    func testTheOpenNoteIsLeftAsItIsAndWhatWasTypedInItIsSavedFirst() throws {
        let m = try makeModel()
        let tv = try editor(m.editor)
        m.createNote("Plan", in: try XCTUnwrap(m.currentTab).id)
        let id = try XCTUnwrap(m.openNoteID)
        let tab = m.selectedTab
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.insertText("Typed and not saved yet", replacementRange: tv.selectedRange())
        XCTAssertTrue(m.editor.dirty)
        XCTAssertNil(m.saveQuickNote("Idea"))
        XCTAssertEqual(m.openNoteID, id)
        XCTAssertEqual(m.selectedTab, tab)
        XCTAssertEqual(tv.string, "Typed and not saved yet")
        XCTAssertFalse(m.editor.dirty)
        XCTAssertEqual(try m.store.readNote(try XCTUnwrap(m.library.node(id)).url).doc.plainText, "Typed and not saved yet")
        XCTAssertNotNil(quickNotesTab(m)?.children.first { $0.title == "Idea" })
    }

    func testTheChosenTabIsUsedAndWhenItIsDeletedTheTabNamedQuickNotesIsMadeAgain() throws {
        let m = try makeModel()
        m.createTab("Inbox")
        let inbox = try XCTUnwrap(m.library.tabs.first { $0.title == "Inbox" })
        m.settings.quickNoteTab = inbox.id
        XCTAssertEqual(SettingsStore(home: m.home).load().quickNoteTab, inbox.id)
        XCTAssertEqual(m.quickNotePlace, "Inbox")
        XCTAssertNil(m.saveQuickNote("First"))
        XCTAssertEqual(m.library.node(inbox.id)?.children.map(\.title), ["First"])
        XCTAssertNil(quickNotesTab(m))

        m.settings.allowDeletingWithData = true
        m.delete(inbox.id)
        XCTAssertNil(m.library.node(inbox.id))
        XCTAssertEqual(m.quickNotePlace, "Quick Notes")
        XCTAssertNil(m.saveQuickNote("Second"))
        XCTAssertEqual(quickNotesTab(m)?.children.map(\.title), ["Second"])
    }

    func testNothingIsMadeWhenNothingWasTyped() throws {
        let m = try makeModel()
        let before = m.library
        QuickNoteWindow.show(model: m)
        QuickNoteWindow.draft.text = "  \n\n "
        QuickNoteWindow.save(model: m)
        XCTAssertEqual(m.library, before)
        XCTAssertNil(QuickNoteWindow.draft.problem)
        XCTAssertNil(m.saveQuickNote(""))
        XCTAssertEqual(m.store.load().tabs.map(\.title), before.tabs.map(\.title))
    }

    func testSaveEmptiesTheWindowAndCancelKeepsTheWordsForNextTime() throws {
        let m = try makeModel()
        QuickNoteWindow.show(model: m)
        XCTAssertNotNil(QuickNoteWindow.window)
        QuickNoteWindow.draft.text = "Half a thought"
        QuickNoteWindow.cancel()
        QuickNoteWindow.show(model: m)
        XCTAssertEqual(QuickNoteWindow.draft.text, "Half a thought")
        XCTAssertNil(quickNotesTab(m))
        QuickNoteWindow.save(model: m)
        XCTAssertEqual(QuickNoteWindow.draft.text, "")
        XCTAssertFalse(QuickNoteWindow.isShowing)
        XCTAssertEqual(quickNotesTab(m)?.children.map(\.title), ["Half a thought"])
    }

    func testAMissingNotesFolderIsSaidInTheWindowAndTheWordsAreKept() throws {
        let m = try makeModel()
        m.pretendFolderMissing()
        QuickNoteWindow.show(model: m)
        QuickNoteWindow.draft.text = "Idea"
        QuickNoteWindow.save(model: m)
        XCTAssertEqual(QuickNoteWindow.draft.text, "Idea")
        XCTAssertTrue(QuickNoteWindow.draft.problem?.contains("notes folder is not where it was") ?? false)
        XCTAssertNil(m.store.load().tabs.first { $0.title == QuickNote.tabTitle })
    }

    func testATabThatCannotBeWrittenInIsSaidInTheWindowAndTheWordsAreKept() throws {
        let m = try makeModel()
        let tab = try XCTUnwrap(m.currentTab)
        m.settings.quickNoteTab = tab.id
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: tab.url.path)
        locked.append(tab.url)
        QuickNoteWindow.show(model: m)
        QuickNoteWindow.draft.text = "Idea\nmore"
        QuickNoteWindow.save(model: m)
        XCTAssertEqual(QuickNoteWindow.draft.text, "Idea\nmore")
        let problem = try XCTUnwrap(QuickNoteWindow.draft.problem)
        XCTAssertTrue(problem.hasPrefix("The note could not be saved."), problem)
        // and once it can be written again, the same words are saved
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tab.url.path)
        QuickNoteWindow.save(model: m)
        XCTAssertNil(QuickNoteWindow.draft.problem)
        XCTAssertEqual(m.library.node(tab.id)?.children.map(\.title), ["Idea"])
    }

    func testEscAndCommandReturnBelongToTheWindowAndEveryOtherKeyToTheText() {
        XCTAssertTrue(QuickNotePanel.handles(keyCode: QuickNotePanel.escape, modifiers: [], composing: false))
        XCTAssertFalse(QuickNotePanel.handles(keyCode: QuickNotePanel.escape, modifiers: [], composing: true))
        XCTAssertTrue(QuickNotePanel.handles(keyCode: QuickNotePanel.returnKey, modifiers: .command, composing: false))
        XCTAssertTrue(QuickNotePanel.handles(keyCode: QuickNotePanel.enterKey, modifiers: [.command, .numericPad], composing: false))
        XCTAssertFalse(QuickNotePanel.handles(keyCode: QuickNotePanel.returnKey, modifiers: [], composing: false))
        XCTAssertFalse(QuickNotePanel.handles(keyCode: QuickNotePanel.returnKey, modifiers: [.command, .shift], composing: false))
        XCTAssertFalse(QuickNotePanel.handles(keyCode: 45 /* N */, modifiers: .command, composing: false))
    }

    func testTheWindowIsMadeAgainForAnotherModelAndSaysWhereTheNoteGoes() throws {
        let m = try makeModel()
        QuickNoteWindow.show(model: m)
        let first = try XCTUnwrap(QuickNoteWindow.window)
        XCTAssertEqual(first.title, "Quick Note")
        XCTAssertTrue(first.level == .floating)
        XCTAssertFalse((first as? NSPanel)?.hidesOnDeactivate ?? true)
        let other = AppModel(home: base.appendingPathComponent("Home"))
        QuickNoteWindow.show(model: other)
        XCTAssertFalse(QuickNoteWindow.window === first)
    }
}
