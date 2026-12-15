// A notes folder that is not where it was at launch (a disk not plugged in, a folder moved or renamed in the Finder)
// is reported in the window, not quietly replaced by a new empty one: the app remembers the folder it really used
// (`knownNotesFolder`), makes and writes nothing in the old place, runs no backup, and offers Look Again, Choose the
// Folder… and Start New Notes There (asked first).
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class MissingFolderAppTests: XCTestCase {
    private var base: URL!
    private var home: URL { base.appendingPathComponent("Home") }
    private var notes: URL { base.appendingPathComponent("Notes") }
    private var moved: URL { base.appendingPathComponent("Moved") }
    private let fm = FileManager.default

    override func setUp() async throws {
        base = fm.temporaryDirectory.appendingPathComponent("mynotes-missing-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        if let base { try? fm.removeItem(at: base) }
    }

    /// A model on the scratch home, as the app makes it at launch (nothing asked: the answer is `yes`).
    private func model(yes: Bool = true) -> AppModel {
        let m = AppModel(home: home)
        m.confirm = { _, _, _ in yes }
        return m
    }

    /// The first launch with a settings file that names the notes folder and knows no folder yet.
    private func firstLaunch() throws -> AppModel {
        var s = AppSettings(); s.notesFolder = notes.path
        try SettingsStore(home: home).save(s)
        return model()
    }

    /// The notes folder after a first launch, with a note in it, then moved away (as in the Finder).
    @discardableResult
    private func folderMovedAway() throws -> String {
        let first = try firstLaunch()
        first.createNote("Shopping", in: try XCTUnwrap(first.currentTab).id)
        let id = try XCTUnwrap(first.openNoteID)
        XCTAssertTrue(first.leaveEverything())
        try fm.moveItem(at: notes, to: moved)
        return id
    }

    private var isFolderThere: Bool { fm.fileExists(atPath: notes.path) }
    private var savedSettings: AppSettings { SettingsStore(home: home).load() }

    private func wait(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    func testTheFirstLaunchMakesTheNotesFolderAndItsFirstTabAndRemembersIt() throws {
        let m = try firstLaunch()
        XCTAssertNil(m.missingFolder)
        XCTAssertTrue(isFolderThere)
        XCTAssertEqual(m.library.tabs.map(\.title), ["Notes"])
        XCTAssertEqual(m.settings.knownNotesFolder, notes.path)
        XCTAssertEqual(savedSettings.knownNotesFolder, notes.path, "kept in settings.json")
    }

    func testAFolderThatWasMovedAwayIsReportedAndNothingIsMadeOrBackedUpInItsPlace() throws {
        try folderMovedAway()
        // an automatic backup is due
        var s = savedSettings; s.autoBackup = true; s.lastAutoBackup = nil
        try SettingsStore(home: home).save(s)

        let m = model()
        XCTAssertEqual(m.missingFolder.map(\.standardizedFileURL.path), notes.standardizedFileURL.path)
        XCTAssertTrue(m.library.tabs.isEmpty)
        XCTAssertNil(m.currentTab, "so the menus' note commands are off")
        XCTAssertNil(m.openNoteID)
        XCTAssertFalse(isFolderThere, "no new empty folder in the old place")

        m.startAutomaticBackups()
        m.runAutomaticBackupIfDue()
        wait(0.5)
        XCTAssertFalse(fm.fileExists(atPath: m.backupFolder.path), "no backup runs while the folder is missing")
        XCTAssertNil(m.settings.lastAutoBackup)
        m.runAutomaticBackupIfDue(force: true)   // Settings › Backups › Back Up Now
        wait(0.3)
        XCTAssertFalse(fm.fileExists(atPath: m.backupFolder.path))
        XCTAssertEqual(m.problem, AppModel.nothingToBackUp)
        m.problem = nil
        m.backUp(nil)                            // File › Back Up Everything… (off in the menu too)
        XCTAssertEqual(m.problem, AppModel.nothingToBackUp)
        m.problem = nil
        m.restore(base.appendingPathComponent("some.zip"), mode: .whereItWas)
        XCTAssertEqual(m.problem, AppModel.nothingToBackUp)
        m.problem = nil

        // the other ways that write into the notes folder make nothing either
        m.createTab("Work")
        XCTAssertNotNil(m.problem)
        m.problem = nil
        XCTAssertNotNil(m.addColorCode(name: "Urgent", color: "red"))
        XCTAssertFalse(isFolderThere)
        XCTAssertEqual(savedSettings.knownNotesFolder, notes.path, "the folder it knew is still the one it knows")
        XCTAssertTrue(m.leaveEverything())
        XCTAssertFalse(isFolderThere, "not made on quitting either")
    }

    func testLookAgainLoadsTheNotesOnceTheFolderIsBackAndOtherwiseSaysItIsStillMissing() throws {
        let id = try folderMovedAway()
        let m = model()
        XCTAssertNil(m.lookedAgain)

        m.lookAgain()
        XCTAssertNotNil(m.missingFolder, "still reported")
        XCTAssertNotNil(m.lookedAgain, "the line under the buttons says it is still not there")
        XCTAssertFalse(isFolderThere)

        try fm.moveItem(at: moved, to: notes)   // the disk is plugged in again
        m.lookAgain()
        XCTAssertNil(m.missingFolder)
        XCTAssertNil(m.lookedAgain)
        XCTAssertEqual(m.library.tabs.map(\.title), ["Notes"])
        XCTAssertNotNil(m.library.node(id), "its notes are back")
        XCTAssertEqual(m.openNoteID, id, "and the note that was open is open again")
        m.createNote("Errands", in: try XCTUnwrap(m.currentTab).id)
        XCTAssertNotNil(m.openNoteID, "notes can be made again")
    }

    func testChoosingTheFolderWhereItIsNowUsesItAndKnowsIt() throws {
        let id = try folderMovedAway()
        let m = model()
        XCTAssertNotNil(m.missingFolder)
        m.useNotesFolder(moved)   // what Choose the Folder… does with the folder chosen in the panel
        XCTAssertNil(m.missingFolder)
        XCTAssertNotNil(m.library.node(id))
        XCTAssertEqual(savedSettings.notesFolder, moved.path)
        XCTAssertEqual(savedSettings.knownNotesFolder, moved.path)
        XCTAssertFalse(isFolderThere, "nothing was made in the old place")

        XCTAssertTrue(m.leaveEverything())
        let next = model()
        XCTAssertNil(next.missingFolder, "the next launch opens the folder where it is now")
        XCTAssertNotNil(next.library.node(id))
    }

    func testStartNewNotesThereAsksFirstAndThenMakesANewEmptyFolder() throws {
        try folderMovedAway()
        var asked: [String] = []
        let no = model(yes: false)
        no.confirm = { title, text, button in asked = [title, text, button]; return false }
        no.startNewNotesThere()
        XCTAssertEqual(asked, ["Start a new, empty notes folder?",
                               "Only do this if the notes that were there are gone for good. A new empty folder is made at \(notes.path).",
                               "Start New Notes"])
        XCTAssertNotNil(no.missingFolder, "No: still reported")
        XCTAssertFalse(isFolderThere, "No: nothing made")

        no.confirm = { _, _, _ in true }
        no.startNewNotesThere()
        XCTAssertNil(no.missingFolder)
        XCTAssertTrue(isFolderThere)
        XCTAssertEqual(no.library.tabs.map(\.title), ["Notes"], "a new folder starts with one tab, as on the first launch")
        XCTAssertEqual(no.library.all.filter { $0.kind == .note }.count, 0)
        XCTAssertEqual(savedSettings.knownNotesFolder, notes.path)
        XCTAssertTrue(fm.fileExists(atPath: moved.appendingPathComponent("Notes_tab").path), "the moved notes are left as they are")
    }

    func testAnOlderSettingsFileWithoutAKnownFolderTakesTheFolderThereNowAsKnown() throws {
        // a settings.json written before Dec 15 2026: no knownNotesFolder
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try fm.createDirectory(at: notes, withIntermediateDirectories: true)
        let older = #"{ "notesFolder" : "\#(notes.path)", "versionsToKeep" : 7 }"#
        try Data(older.utf8).write(to: home.appendingPathComponent("settings.json"))
        XCTAssertNil(savedSettings.knownNotesFolder)

        let m = model()
        XCTAssertNil(m.missingFolder)
        XCTAssertEqual(m.settings.versionsToKeep, 7)
        XCTAssertEqual(savedSettings.knownNotesFolder, notes.path, "the folder there now is the known one from now on")

        // and with the folder not there, it is made, as it always was (nothing says it was used before)
        XCTAssertTrue(m.leaveEverything())
        try fm.removeItem(at: notes)
        try Data(older.utf8).write(to: home.appendingPathComponent("settings.json"))
        let again = model()
        XCTAssertNil(again.missingFolder)
        XCTAssertTrue(isFolderThere)
    }

    func testTheDevelopmentHookShowsThePaneWithoutTouchingAnyFile() throws {
        let m = try firstLaunch()
        let before = try fm.contentsOfDirectory(atPath: notes.path).sorted()
        m.pretendFolderMissing()
        XCTAssertNotNil(m.missingFolder)
        XCTAssertNil(m.currentTab)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: notes.path).sorted(), before)
        m.lookAgain()   // the folder is there: its notes come back
        XCTAssertNil(m.missingFolder)
        XCTAssertEqual(m.library.tabs.map(\.title), ["Notes"])
    }
}
