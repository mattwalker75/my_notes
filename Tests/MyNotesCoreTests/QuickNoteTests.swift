// Quick notes, the core's part: the name and words made from what was typed, names already taken, the tab they go
// in (made when missing, found again by its id, the fallback when the chosen tab is gone), and the settings.
import XCTest
@testable import MyNotesCore

final class QuickNoteTests: XCTestCase {
    private func split(_ text: String) -> (String, String)? { QuickNote.split(text).map { ($0.title, $0.words) } }

    // MARK: - the name and the words

    func testAShortFirstLineIsTheNameAndTheRestAreTheWords() throws {
        let (title, words) = try XCTUnwrap(split("Call the garage\nAbout the winter tyres.\nAfter Thursday."))
        XCTAssertEqual(title, "Call the garage")
        XCTAssertEqual(words, "About the winter tyres.\nAfter Thursday.")
    }

    func testOneLineOnlyIsTheNameAndTheNoteHasNoWords() throws {
        let (title, words) = try XCTUnwrap(split("  Buy milk  "))
        XCTAssertEqual(title, "Buy milk")
        XCTAssertEqual(words, "")
    }

    func testALongFirstLineIsCutToSixtyCharactersAndAllOfTheTextIsKept() throws {
        let line = String(repeating: "abcdefghi ", count: 8)   // 80 characters
        let (title, words) = try XCTUnwrap(split(line + "\nsecond line"))
        XCTAssertEqual(title, String(line.prefix(60)).trimmingCharacters(in: .whitespaces) + "…")
        XCTAssertEqual(words, line + "\nsecond line")
        // exactly sixty is still the whole name
        let sixty = String(repeating: "é", count: 60)
        XCTAssertEqual(try XCTUnwrap(split(sixty + "\nmore")).0, sixty)
        XCTAssertEqual(try XCTUnwrap(split(sixty + "\nmore")).1, "more")
    }

    func testEmptyLinesBeforeTheFirstWordsAndAfterTheNameDoNotCount() throws {
        let (title, words) = try XCTUnwrap(split("\n\n   \nIdea\n\n\nWrite it down.\n\nTwice.\n\n"))
        XCTAssertEqual(title, "Idea")
        XCTAssertEqual(words, "Write it down.\n\nTwice.")
    }

    func testNothingTypedButSpacesAndEmptyLinesIsNotANote() {
        XCTAssertNil(split(""))
        XCTAssertNil(split(" \n\t\n  "))
    }

    func testTheWordsAreWrittenAsPlainParagraphsExactlyAsTyped() {
        let words = "- not a list\n1. not a number\n\n**not bold**\n    four spaces"
        let doc = QuickNote.doc(words)
        XCTAssertTrue(doc.paras.allSatisfy { $0.kind == .plain })
        XCTAssertEqual(Doc.parse(doc.markup).plainText, words)
        XCTAssertEqual(QuickNote.doc(""), Doc())
    }

    func testANameAlreadyTakenGetsTwoThreeAndSoOn() {
        XCTAssertEqual(QuickNote.freeTitle("Idea", among: []), "Idea")
        XCTAssertEqual(QuickNote.freeTitle("Idea", among: ["idea"]), "Idea 2")
        XCTAssertEqual(QuickNote.freeTitle("Idea", among: ["Idea", "Idea 2", "IDEA 3"]), "Idea 4")
    }

    // MARK: - saving one

    func testTheTabNamedQuickNotesIsMadeWhenMissingAndUsedAgain() throws {
        let s = try Scratch()
        try s.store.createTab(title: "Work")
        let first = try XCTUnwrap(try s.store.addQuickNote("Idea\nWrite it down.", toTab: nil, showPictures: false))
        let second = try XCTUnwrap(try s.store.addQuickNote("Idea", toTab: nil, showPictures: true))
        let lib = s.store.load()
        XCTAssertEqual(s.titles(lib.tabs), ["Work", "Quick Notes"])
        let tab = lib.tabs[1]
        XCTAssertEqual(s.titles(tab.children), ["Idea", "Idea 2"])
        XCTAssertEqual(first.deletingLastPathComponent().standardizedFileURL.path, tab.url.standardizedFileURL.path)
        XCTAssertEqual(try s.store.readNote(first).doc.plainText, "Write it down.")
        XCTAssertEqual(try s.store.readNote(first).format, Doc.currentFormat)
        XCTAssertFalse(try s.store.readNote(first).showPictures)
        XCTAssertTrue(try s.store.readNote(second).showPictures)
        XCTAssertEqual(try s.store.readNote(second).body, "")
    }

    func testTheChosenTabIsFoundByItsIdAfterItIsRenamed() throws {
        let s = try Scratch()
        let url = try s.store.createTab(title: "Inbox")
        let id = try XCTUnwrap(s.store.load().tabs.first?.id)
        try s.store.rename(url, to: "Things to sort")
        try s.store.addQuickNote("Idea", toTab: id, showPictures: false)
        let lib = s.store.load()
        XCTAssertEqual(s.titles(lib.tabs), ["Things to sort"])
        XCTAssertEqual(s.titles(lib.tabs[0].children), ["Idea"])
        XCTAssertEqual(QuickNote.placeName(chosen: id, in: lib), "Things to sort")
    }

    func testWhenTheChosenTabIsGoneTheTabNamedQuickNotesIsUsedOrMade() throws {
        let s = try Scratch()
        let url = try s.store.createTab(title: "Inbox")
        let id = try XCTUnwrap(s.store.load().tabs.first?.id)
        try s.store.delete(url, allowNonEmpty: false)
        XCTAssertEqual(QuickNote.placeName(chosen: id, in: s.store.load()), "Quick Notes")
        try s.store.addQuickNote("Idea", toTab: id, showPictures: false)
        try s.store.addQuickNote("Another", toTab: id, showPictures: false)
        let lib = s.store.load()
        XCTAssertEqual(s.titles(lib.tabs), ["Quick Notes"])
        XCTAssertEqual(s.titles(lib.tabs[0].children), ["Idea", "Another"])
        // a tab already named so (capitals aside) is the one used
        let s2 = try Scratch()
        try s2.store.createTab(title: "quick notes")
        try s2.store.addQuickNote("Idea", toTab: "a tab that is gone", showPictures: false)
        XCTAssertEqual(s2.titles(s2.store.load().tabs), ["quick notes"])
    }

    func testNothingIsMadeForEmptyText() throws {
        let s = try Scratch()
        XCTAssertNil(try s.store.addQuickNote("  \n \n", toTab: nil, showPictures: false))
        XCTAssertTrue(s.store.load().tabs.isEmpty)
    }

    func testAMissingNotesFolderIsNotMadeAgainForAQuickNote() throws {
        let s = try Scratch()
        try FileManager.default.removeItem(at: s.root)
        XCTAssertThrowsError(try s.store.addQuickNote("Idea", toTab: nil, showPictures: false)) { error in
            XCTAssertTrue(error.localizedDescription.contains("not where it was"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: s.root.path))
    }

    // MARK: - settings

    func testTheQuickNoteSettingsAreKeptAndAnOlderSettingsFileGetsTheirDefaults() throws {
        let older = try JSONDecoder().decode(AppSettings.self, from: Data(#"{ "menuBarItem" : true }"#.utf8))
        XCTAssertNil(older.quickNoteTab)
        XCTAssertEqual(older.quickNoteShortcut, .controlOptionCommandN)
        var s = AppSettings(); s.quickNoteTab = "TAB-ID"; s.quickNoteShortcut = .off
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(again.quickNoteTab, "TAB-ID")
        XCTAssertEqual(again.quickNoteShortcut, .off)
        // a shortcut this copy doesn't know (written by a newer one) is the first one again, and the rest still loads
        let newer = try JSONDecoder().decode(AppSettings.self, from: Data(#"{ "quickNoteShortcut" : "hyperN", "quickNoteTab" : "X" }"#.utf8))
        XCTAssertEqual(newer.quickNoteShortcut, .controlOptionCommandN)
        XCTAssertEqual(newer.quickNoteTab, "X")
    }

    func testEveryShortcutHasAName() {
        XCTAssertEqual(QuickNoteShortcut.allCases.map(\.label), ["Off", "⌃⌥⌘N", "⌃⌥⌘Q", "⌃⌥⌘Space", "⇧⌥⌘N"])
    }
}
