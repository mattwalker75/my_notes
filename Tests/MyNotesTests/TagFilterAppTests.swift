// Tags and colour codes as a search option, in the app (Dec 15 2026): the button beside the search box and a click on
// a tag under a note's title show every note with that colour code or tag, from every tab; words typed narrow them;
// Esc, opening a note or choosing another tab puts it away, and the note is never left hidden under the results.
import XCTest
import AppKit
import SwiftUI
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class TagFilterAppTests: XCTestCase {
    private var base: URL!

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-tagfilter-\(UUID().uuidString)")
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

    private func id(_ m: AppModel, _ title: String) throws -> String { try XCTUnwrap(m.library.all.first { $0.title == title }?.id) }

    /// Two tabs with notes marked and tagged; "Plan" (in the first tab) is left open.
    private func fill(_ m: AppModel) throws {
        let work = try XCTUnwrap(m.currentTab).id
        m.createTab("Home")
        let home = try id(m, "Home")
        XCTAssertNil(m.addColorCode(name: "Current work", color: "blue"))
        XCTAssertNil(m.addColorCode(name: "Done", color: "green"))
        m.createNote("Plan", in: work)
        m.createNote("Garage", in: home)
        m.createNote("Budget", in: work)
        m.setColorCode("Current work", note: try id(m, "Plan"))
        m.setColorCode("Current work", note: try id(m, "Garage"))
        m.setColorCode("Done", note: try id(m, "Budget"))
        m.setTags(try id(m, "Plan"), ["deploy", "cars"])
        m.setTags(try id(m, "Garage"), ["Cars"])
        m.setTags(try id(m, "Budget"), ["money"])
        m.reveal(try id(m, "Plan"))
        XCTAssertEqual(m.openNoteID, try id(m, "Plan"))
        XCTAssertFalse(m.isSearching)
    }

    func testChoosingAColourCodeShowsItsNotesFromEveryTabWithNothingTyped() throws {
        let m = try makeModel(); try fill(m)
        let keys = m.focusSearch
        m.showFiltered(.colorCode("Current work"))
        XCTAssertTrue(m.isSearching, "the results show with nothing typed in the search box")
        XCTAssertEqual(Set(m.hits.map(\.title)), ["Plan", "Garage"], "from both tabs")
        XCTAssertEqual(m.hits.first { $0.title == "Garage" }?.place, "Home")
        XCTAssertEqual(m.focusSearch, keys + 1, "the search box takes the keys, so nothing typed goes into the hidden note")
        XCTAssertEqual(m.openNoteID, try id(m, "Plan"), "the open note stays where it was, under the results")

        m.query = "gar"
        XCTAssertEqual(m.hits.map(\.title), ["Garage"], "words typed narrow the notes")
        m.showFiltered(nil)
        XCTAssertEqual(m.hits.map(\.title), ["Garage"], "taken off: the words are searched for as before")
        XCTAssertEqual(m.query, "gar")
    }

    func testClickingATagShowsEveryNoteWithItAndOpeningOnePutsTheSearchAway() throws {
        let m = try makeModel(); try fill(m)
        m.showFiltered(.tag("cars"))
        XCTAssertEqual(Set(m.hits.map(\.title)), ["Plan", "Garage"], "capitals ignored")
        m.query = "something"
        m.reveal(try id(m, "Garage"))
        XCTAssertNil(m.filter)
        XCTAssertEqual(m.query, "")
        XCTAssertFalse(m.isSearching, "the note opened is shown, never left under the results")
        XCTAssertEqual(m.openNoteID, try id(m, "Garage"))
        XCTAssertEqual(m.currentTab?.title, "Home")

        // opened another way (the folder tree, a link): the same
        m.showFiltered(.tag("deploy"))
        m.open(try id(m, "Plan"))
        XCTAssertNil(m.filter)
        XCTAssertFalse(m.isSearching)
    }

    func testEscAndChoosingAnotherTabPutTheFilterAway() throws {
        let m = try makeModel(); try fill(m)
        m.showFiltered(.colorCode("Done")); m.query = "budget"
        m.endSearch()
        XCTAssertNil(m.filter); XCTAssertEqual(m.query, ""); XCTAssertFalse(m.isSearching)

        m.showFiltered(.colorCode("Done"))
        m.selectTab(try id(m, "Home"))
        XCTAssertNil(m.filter)
        XCTAssertFalse(m.isSearching)
    }

    func testTheButtonBesideTheSearchBoxCountsTheTagsAndColourCodesOnNotes() throws {
        let m = try makeModel(); try fill(m)
        m.setTags(try XCTUnwrap(m.currentTab).id, ["a tab's own tag"])
        XCTAssertEqual(m.noteTags, [TagUse(tag: "cars", count: 2), TagUse(tag: "deploy", count: 1), TagUse(tag: "money", count: 1)],
                       "alphabetical; a tab's tag is not among them: the option shows notes")
        XCTAssertEqual(Search.colorCodeCounts(m.library), ["current work": 2, "done": 1])
    }

    func testAColourCodeThatIsRemovedTakesItsFilterWithIt() throws {
        let m = try makeModel(); try fill(m)
        m.showFiltered(.colorCode("Done"))
        m.removeColorCode("Done")
        XCTAssertNil(m.filter, "nothing could be shown for it any more")
        XCTAssertFalse(m.isSearching)
        XCTAssertEqual(m.openNoteID, try id(m, "Plan"))
    }

    func testTheLineUnderTheResultsSaysHowManyNotesAndInWhatOrder() {
        XCTAssertEqual(FilterLine.count(1, words: false), "1 note, the most recently changed first.")
        XCTAssertEqual(FilterLine.count(3, words: true), "3 notes with the words you typed, the most recently changed first.")
        XCTAssertEqual(FilterLine.count(0, words: true), "None of these notes has every word you typed. Clear the search box to see them all.")
        XCTAssertEqual(FilterLine.count(0, words: false), "No note has this any more.")
    }
}
