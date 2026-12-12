// Colour codes (Dec 11 2026): a colour with a name of the person's own that a note can be marked with. The list is
// kept in the notes folder's own file, a note names its colour code in plain words, and a directory has none of its
// own — it shows the colours of the notes inside it.
import XCTest
@testable import MyNotesCore

final class ColorCodeTests: XCTestCase {
    private func library(_ s: Scratch) throws -> (tab: URL, p1: URL, info: URL, deploy: URL, rollback: URL, servers: URL) {
        let tab = try s.store.createTab(title: "My work")
        let p1 = try s.store.createDirectory(title: "project 1", in: tab)
        let info = try s.store.createDirectory(title: "deployment information", in: p1)
        let deploy = try s.store.createNote(title: "How I do a deployment", in: info)
        let rollback = try s.store.createNote(title: "Rollback steps", in: info)
        let servers = try s.store.createNote(title: "Server list", in: p1)
        return (tab, p1, info, deploy, rollback, servers)
    }

    func testAColourCodeIsKeptInPlainWordsAndADirectoryShowsWhatIsInsideIt() throws {
        let s = try Scratch(); let l = try library(s)
        try s.store.addColorCode(ColorCode(name: "Current work", color: "blue"))
        try s.store.addColorCode(ColorCode(name: " Waiting on someone ", color: "Orange"))
        XCTAssertTrue(s.read("_my_notes.yaml").contains("order:\n  - \"My_work_tab\"\ncolor_codes:\n  - \"blue: Current work\"\n  - \"orange: Waiting on someone\"\n"), s.read("_my_notes.yaml"))

        try s.store.saveNote(l.deploy, body: "Every release", showPictures: false, pictureWidth: 320, keepVersions: 5)
        let before = try s.store.readNote(l.deploy)
        s.clock = s.clock.addingTimeInterval(3600)
        try s.store.setColorCode("Current work", of: l.deploy)
        try s.store.setColorCode("Waiting on someone", of: l.servers)
        let path = "My_work_tab/project_1/deployment_information/How_I_do_a_deployment_note/note.yaml"
        XCTAssertTrue(s.read(path).contains("tags: []\ncolor_code: \"Current work\"\ncreated: "), s.read(path))
        var after = try s.store.readNote(l.deploy)
        XCTAssertEqual(after.colorCode, "Current work")
        after.colorCode = nil
        XCTAssertEqual(after, before, "only that line changed: the text and the dates are as they were")
        XCTAssertTrue(s.store.versions(of: l.deploy).isEmpty, "and marking a note is not a change of its text")

        let lib = s.store.load()
        XCTAssertEqual(lib.colorCodes, [ColorCode(name: "Current work", color: "blue"), ColorCode(name: "Waiting on someone", color: "orange")])
        func node(_ title: String) throws -> Node { try XCTUnwrap(lib.all.first { $0.title == title }) }
        XCTAssertEqual(lib.colorCode(named: try node("How I do a deployment").colorCode)?.color, "blue")
        XCTAssertNil(try node("Rollback steps").colorCode)
        // a directory has none of its own: it shows those of the notes inside it, sub-directories included
        XCTAssertNil(try node("project 1").colorCode)
        XCTAssertEqual(try node("deployment information").colorCodeKeys, ["current work"])
        XCTAssertEqual(try node("project 1").colorCodeKeys, ["current work", "waiting on someone"])
        XCTAssertEqual(lib.tabs[0].colorCodeKeys, ["current work", "waiting on someone"])
        XCTAssertThrowsError(try s.store.setColorCode("Current work", of: l.p1), "a directory can't be given one")

        // typing in the note afterwards keeps its colour code, and so does an earlier version of it
        s.clock = s.clock.addingTimeInterval(3600)
        try s.store.saveNote(l.deploy, body: "Every release, twice", showPictures: false, pictureWidth: 320, keepVersions: 5)
        XCTAssertEqual(try s.store.readNote(l.deploy).colorCode, "Current work")
        XCTAssertEqual(try s.store.readNote(l.deploy).body, "Every release, twice")

        // taken off again: the line is gone and the file is as a note without one always was
        try s.store.setColorCode(nil, of: l.deploy)
        XCTAssertFalse(s.read(path).contains("color_code"))
        XCTAssertEqual(s.store.load().all.first { $0.title == "project 1" }?.colorCodeKeys, ["waiting on someone"])
    }

    func testEachColourCodeNeedsANameOfItsOwnAndRenamingOneKeepsItsNotesColoured() throws {
        let s = try Scratch(); let l = try library(s)
        try s.store.addColorCode(ColorCode(name: "Current work", color: "blue"))
        try s.store.addColorCode(ColorCode(name: "Done", color: "green"))
        for same in ["Current work", " current WORK "] {
            XCTAssertThrowsError(try s.store.addColorCode(ColorCode(name: same, color: "red"))) {
                XCTAssertEqual($0 as? StoreError, .colorCodeNameTaken("Current work"))
                XCTAssertEqual($0.localizedDescription, "There is already a colour code called “Current work”. Each one needs a name of its own.")
            }
        }
        XCTAssertThrowsError(try s.store.addColorCode(ColorCode(name: "   ", color: "red")))
        XCTAssertThrowsError(try s.store.renameColorCode("Done", to: "current work")) { XCTAssertEqual($0 as? StoreError, .colorCodeNameTaken("Current work")) }
        XCTAssertThrowsError(try s.store.renameColorCode("Done", to: " "))
        XCTAssertEqual(s.store.colorCodes().map(\.name), ["Current work", "Done"], "nothing was added or renamed")

        try s.store.saveNote(l.deploy, body: "the text", showPictures: false, pictureWidth: 320, keepVersions: 5)
        try s.store.setColorCode("Current work", of: l.deploy)
        try s.store.setColorCode("Done", of: l.servers)
        let before = try s.store.readNote(l.deploy)
        try s.store.renameColorCode("current work", to: "Doing now")
        XCTAssertEqual(s.store.colorCodes(), [ColorCode(name: "Doing now", color: "blue"), ColorCode(name: "Done", color: "green")], "the same place in the list, the same colour")
        var after = try s.store.readNote(l.deploy)
        XCTAssertEqual(after.colorCode, "Doing now", "the note was written with the new name")
        after.colorCode = before.colorCode
        XCTAssertEqual(after, before)
        XCTAssertEqual(try s.store.readNote(l.servers).colorCode, "Done")
        // only its capitals changed: still the same code, written the new way
        try s.store.renameColorCode("Doing now", to: "DOING NOW")
        XCTAssertEqual(try s.store.readNote(l.deploy).colorCode, "DOING NOW")
        try s.store.setColor("#12abef", ofColorCode: "doing now")
        XCTAssertEqual(s.store.colorCodes().first, ColorCode(name: "DOING NOW", color: "#12ABEF"))
        XCTAssertTrue(s.read("_my_notes.yaml").contains("  - \"#12ABEF: DOING NOW\"\n"))
    }

    func testRemovingAColourCodeOnlyTakesTheColourOffItsNotes() throws {
        let s = try Scratch(); let l = try library(s)
        try s.store.addColorCode(ColorCode(name: "Current work", color: "blue"))
        try s.store.addColorCode(ColorCode(name: "Done", color: "green"))
        try s.store.saveNote(l.deploy, body: "the text", showPictures: true, pictureWidth: 200, keepVersions: 5)
        try s.store.setTags(["deploy"], of: l.deploy)
        try s.store.setColorCode("Current work", of: l.deploy)
        try s.store.setColorCode("Current work", of: l.rollback)
        try s.store.setColorCode("Done", of: l.servers)
        var before = try s.store.readNote(l.deploy)
        try s.store.removeColorCode("CURRENT WORK")
        XCTAssertEqual(s.store.colorCodes().map(\.name), ["Done"])
        before.colorCode = nil
        XCTAssertEqual(try s.store.readNote(l.deploy), before, "the note itself is not changed")
        XCTAssertNil(try s.store.readNote(l.rollback).colorCode)
        XCTAssertEqual(try s.store.readNote(l.servers).colorCode, "Done", "notes with another colour code keep it")
        XCTAssertEqual(s.store.load().tabs[0].colorCodeKeys, ["done"])
        // the last one removed: the list's line goes, the tabs' order stays
        try s.store.removeColorCode("Done")
        XCTAssertEqual(s.read("_my_notes.yaml"), "order:\n  - \"My_work_tab\"\n")
    }

    func testFilesFromBeforeColourCodesAndListsTypedByHandStillRead() throws {
        let s = try Scratch(); let l = try library(s)
        // a note written before there were colour codes has none, and saving it adds nothing about them
        XCTAssertNil(try s.store.readNote(l.deploy).colorCode)
        try s.store.saveNote(l.deploy, body: "text", showPictures: false, pictureWidth: 320, keepVersions: 0)
        XCTAssertFalse(s.read("My_work_tab/project_1/deployment_information/How_I_do_a_deployment_note/note.yaml").contains("color"))
        XCTAssertEqual(s.store.colorCodes(), [])

        // typed by hand: plain values, a colour in capitals, a line with no colour, a colour the app doesn't know,
        // a name with a colon in it, and the same name twice
        try "order: [My_work_tab]\ncolor_codes:\n  - Blue: Current work\n  - Reference\n  - magenta: Odd one\n  - \"#12abef: Ratio 2:1\"\n  - red: current WORK\n  - \"\"\n"
            .write(to: s.root.appendingPathComponent("_my_notes.yaml"), atomically: true, encoding: .utf8)
        XCTAssertEqual(s.store.colorCodes(), [
            ColorCode(name: "Current work", color: "blue"), ColorCode(name: "Reference", color: "graphite"),
            ColorCode(name: "magenta: Odd one", color: "graphite"), ColorCode(name: "Ratio 2:1", color: "#12ABEF"),
        ])
        XCTAssertEqual(s.store.load().tabs.map(\.title), ["My work"], "the tabs are still read")

        // a note marked with a name the list doesn't have keeps the line in its file; it is simply shown without a colour
        try s.store.setColorCode("Gone since", of: l.servers)
        let lib = s.store.load()
        XCTAssertEqual(lib.all.first { $0.title == "Server list" }?.colorCode, "Gone since")
        XCTAssertNil(lib.colorCode(named: "Gone since"))
        XCTAssertNotNil(lib.colorCode(named: "  REFERENCE "))
    }

    /// The Dec 7 2026 review's rule: a note file that did not read as ordinary text is never written over without
    /// keeping it as it was found, and never by something done to many notes at once.
    func testANoteFileThatIsNotOrdinaryTextIsKeptAsFound() throws {
        let s = try Scratch(); let l = try library(s)
        try s.store.addColorCode(ColorCode(name: "Current work", color: "blue"))
        let file = l.deploy.appendingPathComponent(Naming.noteFile)
        let foreign = try XCTUnwrap("id: \"A1\"\ntitle: \"Café plan\"\ncolor_code: \"Current work\"\nbody: |2-\n  crème brûlée\n".data(using: .windowsCP1252))
        try foreign.write(to: file)
        // removing or renaming the colour code leaves such a file exactly as it is
        try s.store.renameColorCode("Current work", to: "Doing now")
        try s.store.removeColorCode("Doing now")
        XCTAssertEqual(try Data(contentsOf: file), foreign)
        // marking that one note is the person's own change to it: the file as found is kept first
        try s.store.addColorCode(ColorCode(name: "Done", color: "green"))
        try s.store.setColorCode("Done", of: l.deploy)
        let kept = try FileManager.default.contentsOfDirectory(atPath: l.deploy.appendingPathComponent(Naming.versions).path).filter { $0.hasSuffix("_as-found.yaml") }
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(try Data(contentsOf: l.deploy.appendingPathComponent(Naming.versions).appendingPathComponent(kept[0])), foreign)
        let note = try s.store.readNote(l.deploy)
        XCTAssertEqual(note.colorCode, "Done"); XCTAssertEqual(note.title, "Café plan"); XCTAssertEqual(note.body, "crème brûlée"); XCTAssertEqual(note.id, "A1")
    }

    func testABackupBringsTheColourCodesItsNotesAreMarkedWith() throws {
        let s = try Scratch(); let l = try library(s)
        try s.store.addColorCode(ColorCode(name: "Current work", color: "blue"))
        try s.store.addColorCode(ColorCode(name: "Done", color: "green"))
        try s.store.addColorCode(ColorCode(name: "Never used", color: "red"))
        try s.store.setColorCode("Current work", of: l.deploy)
        try s.store.setColorCode("Done", of: l.servers)
        let all = s.base.appendingPathComponent("all.zip"), one = s.base.appendingPathComponent("one.zip")
        try Backup.make(of: s.root, root: s.root, to: all)
        try Backup.make(of: l.info, root: s.root, to: one)

        // onto an empty folder: everything, the list as it was
        let fresh = s.base.appendingPathComponent("Fresh")
        _ = try Backup.restore(all, into: fresh, mode: .whereItWas)
        XCTAssertEqual(NotesStore(root: fresh).load().colorCodes.map(\.name), ["Current work", "Done", "Never used"])

        // one directory into another notes folder, which has a "current work" of its own in another colour: that one
        // keeps its colour (nothing is replaced), and the restored note is shown in it
        let other = s.base.appendingPathComponent("Other")
        let otherStore = NotesStore(root: other)
        let tab = try otherStore.createTab(title: "Home")
        try otherStore.addColorCode(ColorCode(name: "current work", color: "pink"))
        _ = try Backup.restore(one, into: other, mode: .copy(ending: "restore", into: tab))
        XCTAssertEqual(otherStore.colorCodes(), [ColorCode(name: "current work", color: "pink")])
        _ = try Backup.restore(all, into: other, mode: .copy(ending: "restore", into: nil))
        XCTAssertEqual(otherStore.colorCodes(), [ColorCode(name: "current work", color: "pink"), ColorCode(name: "Done", color: "green")],
                       "the one it didn't have is added; one no note is marked with is not")
        let lib = otherStore.load()
        XCTAssertEqual(lib.all.filter { $0.title.hasPrefix("How I do a deployment") }.compactMap { lib.colorCode(named: $0.colorCode)?.color }, ["pink", "pink"])
        XCTAssertEqual(lib.tabs.map(\.title), ["Home", "My work restore"])
    }
}
