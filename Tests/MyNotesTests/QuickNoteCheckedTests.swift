// Quick notes, checked: what the Quick Note window does when the notes folder goes away while the app is running
// (a disk pulled out, the folder moved in the Finder) — the window says why and keeps the words, and the note open
// in the main window is left as it is.
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class QuickNoteCheckedTests: XCTestCase {
    private var base: URL!

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-quicknote-checked-\(UUID().uuidString)")
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        let model = AppModel(home: home)
        model.confirm = { _, _, _ in true }
        // the Quick Note window is made but never put on the screen
        QuickNoteWindow.orderFront = { _ in }
        QuickNoteWindow.draft.text = ""; QuickNoteWindow.draft.problem = nil
        return model
    }

    override func tearDown() async throws {
        QuickNoteWindow.cancel()
        QuickNoteWindow.draft.text = ""; QuickNoteWindow.draft.problem = nil
        QuickNoteWindow.orderFront = { $0.makeKeyAndOrderFront(nil) }
        if let base { try? FileManager.default.removeItem(at: base) }
    }

    func testWhenTheNotesFolderGoesAwayWhileTheAppRunsTheOpenNoteStaysOpenAndTheWordsAreKept() throws {
        let m = try makeModel()
        m.createNote("Plan", in: try XCTUnwrap(m.currentTab).id)
        let open = try XCTUnwrap(m.openNoteID)
        let tab = m.selectedTab
        let tabs = m.library.tabs.map(\.title)
        // the folder goes away after the app started (so the app has not noticed it yet)
        let away = base.appendingPathComponent("Notes moved")
        try FileManager.default.moveItem(at: m.store.root, to: away)

        QuickNoteWindow.show(model: m)
        QuickNoteWindow.draft.text = "Idea\nmore"
        QuickNoteWindow.save(model: m)
        XCTAssertEqual(QuickNoteWindow.draft.text, "Idea\nmore")
        let problem = try XCTUnwrap(QuickNoteWindow.draft.problem)
        XCTAssertTrue(problem.contains("notes folder is not where it was"), problem)
        // nothing in the window changed: the open note, its tab and the tree are as they were
        XCTAssertEqual(m.openNoteID, open)
        XCTAssertEqual(m.settings.lastNote, open)
        XCTAssertEqual(m.selectedTab, tab)
        XCTAssertEqual(m.library.tabs.map(\.title), tabs)
        // and nothing was made where the folder was
        XCTAssertFalse(FileManager.default.fileExists(atPath: m.store.root.path))

        // once the folder is back, the same words are saved
        try FileManager.default.moveItem(at: away, to: m.store.root)
        QuickNoteWindow.save(model: m)
        XCTAssertNil(QuickNoteWindow.draft.problem)
        XCTAssertEqual(m.openNoteID, open)
        XCTAssertEqual(m.library.tabs.first { $0.title == QuickNote.tabTitle }?.children.map(\.title), ["Idea"])
    }
}
