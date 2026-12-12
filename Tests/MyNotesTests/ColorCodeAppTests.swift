// Colour codes in the app (Dec 11 2026): marking a note, what a directory's row shows, the list in Settings.
import XCTest
import AppKit
import SwiftUI
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class ColorCodeAppTests: XCTestCase {
    private var base: URL!
    private var asked: [String] = []

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-colours-\(UUID().uuidString)")
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        let model = AppModel(home: home)
        let trash = base.appendingPathComponent("Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        model.store.trash = { url in try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)) }
        model.confirm = { [weak self] title, _, _ in self?.asked.append(title); return true }
        return model
    }

    override func tearDown() async throws { if let base { try? FileManager.default.removeItem(at: base) }; asked = [] }

    /// The editor's text view, so typing is real typing.
    private func textView(_ controller: EditorController) -> NoteTextView {
        let storage = NSTextStorage(), layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 500, height: CGFloat.greatestFiniteMagnitude))
        layout.addTextContainer(container)
        let tv = NoteTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 400), textContainer: container)
        tv.controller = controller; tv.delegate = controller; tv.isRichText = true; tv.allowsUndo = true
        controller.adopt(tv)
        return tv
    }

    private func id(_ m: AppModel, _ title: String) throws -> String { try XCTUnwrap(m.library.all.first { $0.title == title }?.id) }
    private func node(_ m: AppModel, _ title: String) throws -> Node { try XCTUnwrap(m.library.all.first { $0.title == title }) }

    /// "project 1" › "deployment information" › two notes, and "Server list" beside the sub-directory.
    private func fill(_ m: AppModel) throws {
        let tab = try XCTUnwrap(m.currentTab)
        m.createDirectory("project 1", in: tab.id)
        m.createDirectory("deployment information", in: try id(m, "project 1"))
        m.createNote("How I do a deployment", in: try id(m, "deployment information"))
        m.createNote("Rollback steps", in: try id(m, "deployment information"))
        m.createNote("Server list", in: try id(m, "project 1"))
    }

    func testMarkingANoteColoursItsRowAndGivesItsDirectoriesTheirDots() throws {
        let m = try makeModel(); try fill(m)
        XCTAssertNil(m.addColorCode(name: "Waiting on someone", color: "orange"))
        XCTAssertNil(m.addColorCode(name: "Current work", color: "blue"))
        XCTAssertEqual(m.nextColorCodeColor, "purple", "a new one starts with the first colour no other has")

        m.setColorCode("Current work", note: try id(m, "How I do a deployment"))
        m.setColorCode("Waiting on someone", note: try id(m, "Server list"))
        XCTAssertNil(m.problem)
        XCTAssertEqual(m.colorCode(of: try node(m, "How I do a deployment"))?.color, "blue")
        XCTAssertNil(m.colorCode(of: try node(m, "Rollback steps")))
        // a directory has no colour of its own; its dots are the colours inside it, in the list's order
        XCTAssertNil(m.colorCode(of: try node(m, "project 1")))
        XCTAssertEqual(m.colorCodes(in: try node(m, "project 1")).map(\.name), ["Waiting on someone", "Current work"])
        XCTAssertEqual(m.colorCodes(in: try node(m, "deployment information")).map(\.name), ["Current work"])
        XCTAssertEqual(m.colorCodes(in: try XCTUnwrap(m.currentTab)).map(\.name), ["Waiting on someone", "Current work"])
        XCTAssertEqual(m.notesMarked("current work"), 1)
        XCTAssertEqual(TreeRow.help(try node(m, "project 1"), code: nil, inside: m.colorCodes(in: try node(m, "project 1"))),
                       "project 1 — notes in here are marked: Waiting on someone, Current work")
        XCTAssertEqual(TreeRow.help(try node(m, "Server list"), code: m.colorCode(of: try node(m, "Server list")), inside: []), "Server list — colour code: Waiting on someone")

        // the note moves: the dots move with it, by themselves
        m.move(try id(m, "How I do a deployment"), into: try XCTUnwrap(m.currentTab).id)
        XCTAssertNil(m.problem)
        XCTAssertEqual(m.colorCodes(in: try node(m, "deployment information")), [])
        XCTAssertEqual(m.colorCodes(in: try node(m, "project 1")).map(\.name), ["Waiting on someone"])

        // No Colour
        m.setColorCode(nil, note: try id(m, "Server list"))
        XCTAssertNil(m.colorCode(of: try node(m, "Server list")))
        XCTAssertEqual(m.colorCodes(in: try node(m, "project 1")), [])
        // and the same after the app is opened again
        let again = AppModel(home: m.home)
        XCTAssertEqual(again.colorCodes.map(\.name), ["Waiting on someone", "Current work"])
        XCTAssertEqual(again.colorCode(of: try node(again, "How I do a deployment"))?.name, "Current work")
    }

    func testTheOpenNoteKeepsItsColourCodeWhileItIsTypedIn() throws {
        let m = try makeModel(); try fill(m)
        m.addColorCode(name: "Current work", color: "blue")
        let deploy = try id(m, "How I do a deployment")
        let tv = textView(m.editor)
        m.open(deploy)
        tv.insertText("typed before", replacementRange: NSRange(location: 0, length: 0))
        m.setColorCode("Current work", note: deploy)
        XCTAssertEqual(m.openNote?.colorCode, "Current work")
        XCTAssertEqual(m.openNote?.body, "typed before", "what was typed was saved first, not lost")
        tv.insertText(" and after", replacementRange: NSRange(location: 12, length: 0))
        XCTAssertTrue(m.saveNow())
        let file = try m.store.readNote(try node(m, "How I do a deployment").url)
        XCTAssertEqual(file.body, "typed before and after"); XCTAssertEqual(file.colorCode, "Current work")
        // renamed in Settings while the note is open
        XCTAssertNil(m.renameColorCode("Current work", to: "Doing now"))
        XCTAssertEqual(m.openNote?.colorCode, "Doing now")
        XCTAssertEqual(m.colorCode(of: try node(m, "How I do a deployment"))?.name, "Doing now")
    }

    func testTheListInSettingsRefusesANameTwiceAndAsksBeforeRemovingOneInUse() throws {
        let m = try makeModel(); try fill(m)
        XCTAssertNil(m.addColorCode(name: "Current work", color: "blue"))
        XCTAssertNil(m.addColorCode(name: "Done", color: "green"))
        let taken = "There is already a colour code called “Current work”. Each one needs a name of its own."
        XCTAssertEqual(m.addColorCode(name: "current WORK", color: "red"), taken)
        XCTAssertEqual(m.colorCodeNameProblem(" current work "), taken, "said while it is typed")
        XCTAssertNil(m.colorCodeNameProblem("Current Work", except: "Current work"), "its own name in other capitals is fine")
        XCTAssertNil(m.colorCodeNameProblem(""))
        XCTAssertEqual(m.renameColorCode("Done", to: "Current work"), taken)
        XCTAssertEqual(m.colorCodes.map(\.name), ["Current work", "Done"])

        m.setColor("#FF8800", ofColorCode: "Done")
        XCTAssertEqual(m.colorCodes.last, ColorCode(name: "Done", color: "#FF8800"))

        // one no note has goes without a question; one in use is asked about first
        m.removeColorCode("Done")
        XCTAssertEqual(asked, []); XCTAssertEqual(m.colorCodes.map(\.name), ["Current work"])
        m.setColorCode("Current work", note: try id(m, "Server list"))
        m.confirm = { [weak self] title, _, _ in self?.asked.append(title); return false }
        m.removeColorCode("Current work")
        XCTAssertEqual(asked, ["Remove the colour code “Current work”?"])
        XCTAssertEqual(m.colorCodes.map(\.name), ["Current work"], "Cancel: nothing is removed")
        m.confirm = { _, _, _ in true }
        m.removeColorCode("Current work")
        XCTAssertEqual(m.colorCodes, [])
        XCTAssertNil(try node(m, "Server list").colorCode)
        XCTAssertNil(m.problem)
    }

    func testAColourOfYourOwnIsWrittenAsItsNumberAndReadBackTheSame() {
        XCTAssertEqual(CodeColor.hex(NSColor(srgbRed: 1, green: 0.5333, blue: 0, alpha: 1)), "#FF8800")
        XCTAssertEqual(CodeColor.hex(CodeColor.base("#12ABEF")), "#12ABEF")
        XCTAssertEqual(CodeColor.hex(CodeColor.base("blue")), CodeColor.hex(Accent.blue.base))
        XCTAssertEqual(CodeColor.hex(CodeColor.base("no such colour")), CodeColor.hex(Accent.graphite.base))
        XCTAssertEqual(ColorCode.colors.sorted(), Accent.allCases.map(\.rawValue).sorted(), "every colour the list can name is one the app can draw")
        XCTAssertEqual(CodeColor.label("teal"), "Teal"); XCTAssertEqual(CodeColor.label("#12ABEF"), "A colour of your own")
        // the tinted row: deeper for the open note, the usual highlight for a note without a colour code
        XCTAssertNotEqual(TreeRow.ground(on: true, hover: false, tint: .blue, scheme: .light), TreeRow.ground(on: false, hover: false, tint: .blue, scheme: .light))
        XCTAssertEqual(TreeRow.ground(on: false, hover: false, tint: nil, scheme: .light), Color.clear)
    }

    func testAnOlderSettingsFileStillLoadsAndTheDirectoryDotsAreOnToBeginWith() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{\"accent\":\"blue\"}".utf8))
        XCTAssertTrue(old.directoryColors); XCTAssertEqual(old.accent, "blue")
        var s = AppSettings(); s.directoryColors = false
        XCTAssertFalse(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)).directoryColors)
    }
}
