// The Dec 13 2026 review, app side: attached files.
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class ReviewDec13FilesAppTests: XCTestCase {
    private var base: URL!
    private var trash: URL!

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-files-\(UUID().uuidString)")
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        let model = AppModel(home: home)
        let trash = base.appendingPathComponent("Trash")
        self.trash = trash
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        model.store.trash = { url in try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)) }
        model.confirm = { _, _, _ in true }
        return model
    }

    override func tearDown() async throws {
        if let base { try? FileManager.default.removeItem(at: base) }
    }

    /// A note with this text, made and saved; the main window then has another note open.
    private func note(_ m: AppModel, _ title: String, _ doc: Doc) throws -> String {
        m.createNote(title, in: try XCTUnwrap(m.currentTab).id)
        let id = try XCTUnwrap(m.openNoteID)
        try m.store.saveNote(try XCTUnwrap(m.library.node(id)).url, body: doc.markup, showPictures: false, pictureWidth: NoteFile.defaultPictureWidth, keepVersions: 5)
        m.reload()
        m.createNote("Somewhere else", in: try XCTUnwrap(m.currentTab).id)
        return id
    }

    /// Found: deleting an attached file of a note that is not the one in the main editor (from the file's own
    /// preview window, say, after another note was opened) took its links out of the note's paragraphs only. A
    /// link or picture in a table's cell or in a column of things side by side stayed in the note while the file
    /// went to the Trash.
    func testDeletingAnAttachedFileOfANoteThatIsNotOpenTakesItsLinksOutOfTablesAndColumnsToo() throws {
        let m = try makeModel()
        let photo = Run("photo.png", link: Doc.attachmentLink("photo.png")), plan = Run("the plan", link: Doc.attachmentLink("plan.docx"))
        func doc(_ with: Bool) -> Doc {
            let line = Para(runs: [Run("see ")] + (with ? [photo] : []) + [Run(" and "), plan])
            let table = Para(kind: .table(NoteTable(widths: [200, 200], heights: [0], rows: [[TableCell(paras: [Para(runs: [Run("in a cell: ")] + (with ? [photo] : []))]), TableCell(paras: [line])]])))
            let side = Para(kind: .columns(SideBySide(widths: [220, 220], columns: [[line], [Para(runs: [Run("beside")]), table, Para()]])))
            return Doc(paras: [line, table, Para(runs: [Run("between")]), side, Para(runs: [Run("the end")])]).tidied
        }
        let id = try note(m, "With files", doc(true))
        let url = try XCTUnwrap(m.library.node(id)).url
        XCTAssertEqual(try m.store.attach(Data([1, 2, 3]), named: "photo.png", to: url), "photo.png")
        XCTAssertEqual(try m.store.attach(Data([4]), named: "plan.docx", to: url), "plan.docx")
        XCTAssertNotEqual(m.openNoteID, id, "another note is the one in the main window")
        XCTAssertEqual(try m.store.readNote(url).doc, doc(true))

        XCTAssertTrue(m.deleteAttachment("photo.png", note: id))
        XCTAssertNil(m.problem)
        // the file is in the Trash, and nothing in the note points at it any more — the other file is untouched
        XCTAssertEqual(m.store.attachments(of: url), ["plan.docx"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trash.path).filter { $0.hasSuffix("photo.png") }.count, 1)
        let now = try m.store.readNote(url).doc
        XCTAssertEqual(now.attachmentNames, ["plan.docx"])
        XCTAssertEqual(now, doc(false))
        XCTAssertFalse(try XCTUnwrap(m.library.node(id)).text.contains("photo.png"), "search no longer finds the link's words")
    }
}
