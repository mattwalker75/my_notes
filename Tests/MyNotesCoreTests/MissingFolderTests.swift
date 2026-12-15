// The core's part of reporting a notes folder that is not where it was: the known folder in the settings, a store
// that may not make its folder again, and one spelling of a path for comparing.
import XCTest
@testable import MyNotesCore

final class MissingFolderTests: XCTestCase {
    func testTheKnownNotesFolderIsKeptInTheSettingsAndAbsentInAnOlderFile() throws {
        let older = try JSONDecoder().decode(AppSettings.self, from: Data(#"{ "notesFolder" : "/Volumes/Backup/My Notes" }"#.utf8))
        XCTAssertNil(older.knownNotesFolder)
        var s = AppSettings(); s.knownNotesFolder = "/Volumes/Backup/My Notes"
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(again.knownNotesFolder, "/Volumes/Backup/My Notes")
    }

    func testAStoreThatMayNotMakeItsFolderWritesNothingWhileItIsMissing() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-missing-core-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("Notes")
        let store = NotesStore(root: root)
        store.mayMakeFolder = false
        XCTAssertThrowsError(try store.prepare())
        XCTAssertThrowsError(try store.createTab(title: "Work"))
        XCTAssertThrowsError(try store.addColorCode(ColorCode(name: "Urgent", color: "red")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        // once the folder is there again, it is used as it is
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        XCTAssertNoThrow(try store.createTab(title: "Work"))
    }

    func testTheSameFolderIsKnownWhateverWayItsPathIsSpelled() {
        XCTAssertTrue(Paths.same(URL(fileURLWithPath: "/tmp/x/Notes"), URL(fileURLWithPath: "/private/tmp/x/Notes/")))
        XCTAssertTrue(Paths.same(URL(fileURLWithPath: "/tmp/x/a/../Notes"), URL(fileURLWithPath: "/tmp/x/Notes")))
        XCTAssertFalse(Paths.same(URL(fileURLWithPath: "/tmp/x/Notes"), URL(fileURLWithPath: "/tmp/x/Notes 2")))
    }
}
