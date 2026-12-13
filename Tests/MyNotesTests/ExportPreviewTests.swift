// The window that follows Export as PDF… (Dec 13 2026): where it says the file was saved, and its Delete button.
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class ExportPreviewTests: XCTestCase {
    private var base: URL!

    private func makeModel() throws -> (AppModel, URL) {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-export-\(UUID().uuidString)")
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        let model = AppModel(home: home)
        let trash = base.appendingPathComponent("Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        model.store.trash = { url in try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent)) }
        return (model, trash)
    }

    override func tearDown() async throws { if let base { try? FileManager.default.removeItem(at: base) } }

    func testWhereAPDFWasSavedIsSaidTheWayAPersonWould() {
        let home = URL(fileURLWithPath: "/Users/someone")
        func place(_ path: String) -> String { ExportPreview.place(of: URL(fileURLWithPath: path), home: home) }
        XCTAssertEqual(place("/Users/someone/Desktop/Plan.pdf"), "Desktop")
        XCTAssertEqual(place("/Users/someone/Documents/Reports/Plan.pdf"), "Documents › Reports")
        XCTAssertEqual(place("/Users/someone/Plan.pdf"), "your home folder")
        XCTAssertEqual(place("/Users/someone/Documents/Work/2026/Reports/Plan.pdf"), "… › 2026 › Reports", "deep down: only the last two folders")
        XCTAssertEqual(place("/Volumes/Backup/Plan.pdf"), "Volumes › Backup", "outside the home folder")
        XCTAssertEqual(place("/Users/someone-else/Desktop/Plan.pdf"), "… › someone-else › Desktop", "a folder that only starts like the home folder is not in it")
        XCTAssertEqual(place("/Plan.pdf"), "this Mac's disk")
    }

    func testDeletingAnExportedPDFAsksFirstAndSendsItToTheTrashAndLeavesTheNoteAlone() throws {
        let (m, trash) = try makeModel()
        m.createNote("Plan", in: try XCTUnwrap(m.currentTab).id)
        let id = try XCTUnwrap(m.openNoteID)
        let noteFile = try XCTUnwrap(m.library.node(id)).url.appendingPathComponent("note.yaml")
        let pdf = base.appendingPathComponent("out/Plan.pdf")
        try FileManager.default.createDirectory(at: pdf.deletingLastPathComponent(), withIntermediateDirectories: true)
        XCTAssertTrue(m.savePDF(id, to: pdf))
        XCTAssertTrue(FileManager.default.fileExists(atPath: pdf.path))
        let before = try Data(contentsOf: noteFile)

        // asked first: answering Cancel keeps the file
        var asked: [String] = []
        m.confirm = { title, _, _ in asked.append(title); return false }
        XCTAssertFalse(m.deleteExport(pdf))
        XCTAssertEqual(asked, ["Delete “Plan.pdf”?"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: pdf.path))

        // Delete: to the Trash, not gone for good; the note is exactly as it was
        m.confirm = { _, _, _ in true }
        XCTAssertTrue(m.deleteExport(pdf))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pdf.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: trash.appendingPathComponent("Plan.pdf").path))
        XCTAssertEqual(try Data(contentsOf: noteFile), before)
        XCTAssertNotNil(m.library.node(id))
        XCTAssertNil(m.problem)

        // already gone (deleted in the Finder meanwhile): nothing to ask, the window may close
        asked = []
        m.confirm = { title, _, _ in asked.append(title); return true }
        XCTAssertTrue(m.deleteExport(pdf))
        XCTAssertEqual(asked, [])

        // Show in Finder on a file that is no longer there says so instead of opening an empty Finder window
        m.showFileInFinder(pdf)
        XCTAssertEqual(m.problem, "“Plan.pdf” is no longer where it was saved.")
    }

    func testSavingAFileDoesNotAskForTheFindersTags() {
        // one panel for every "save a file" in the app: the exported PDF, a copy of an attached file, a backup
        XCTAssertFalse(AppModel.savePanel().showsTagField)
        XCTAssertTrue(NSSavePanel().showsTagField, "the Mac shows the box unless told not to")
    }
}
