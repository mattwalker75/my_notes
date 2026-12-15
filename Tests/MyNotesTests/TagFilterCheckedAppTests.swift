// Tags and colour codes as a search option, checked in the app (Dec 15 2026): cases found when it was tried.
import XCTest
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class TagFilterCheckedAppTests: XCTestCase {
    private var base: URL!

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-tagfilter-checked-\(UUID().uuidString)")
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

    override func tearDown() async throws { if let base { try? FileManager.default.removeItem(at: base) } }

    /// Found: with a colour code chosen, changing the notes folder in Settings left the results saying "Notes marked
    /// Current work" for a colour code the new folder doesn't have, the button lit with nothing ticked in its menu.
    /// A colour code that is gone takes its filter with it however it went.
    func testAColourCodeFilterIsTakenOffWhenTheNotesFolderChangedHasNoSuchColourCode() throws {
        let m = try makeModel()
        XCTAssertNil(m.addColorCode(name: "Current work", color: "blue"))
        m.createNote("Plan", in: try XCTUnwrap(m.currentTab).id)
        let plan = try XCTUnwrap(m.library.all.first { $0.title == "Plan" }).id
        m.setColorCode("Current work", note: plan)
        m.showFiltered(.colorCode("Current work"))
        XCTAssertEqual(m.hits.map(\.title), ["Plan"])

        m.useNotesFolder(base.appendingPathComponent("Other notes"))
        XCTAssertNil(m.filter, "the new notes folder has no such colour code")
        XCTAssertFalse(m.isSearching)
    }
}
