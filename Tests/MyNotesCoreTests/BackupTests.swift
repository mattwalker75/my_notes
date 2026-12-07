import XCTest
@testable import MyNotesCore

final class BackupTests: XCTestCase {
    private func library(_ s: Scratch) throws -> (tab: URL, dir: URL, note: URL) {
        let tab = try s.store.createTab(title: "My work")
        let dir = try s.store.createDirectory(title: "project 1", in: tab)
        let note = try s.store.createNote(title: "Plan: A/B", in: dir)
        try s.store.saveNote(note, body: "the plan", showPictures: false, pictureWidth: 320, keepVersions: 3)
        _ = try s.store.attach(Data([1, 2, 3]), named: "pic.png", to: note)
        let other = try s.store.createTab(title: "Home")
        try s.store.createNote(title: "Garden", in: other)
        return (tab, dir, note)
    }

    func testEverythingComesBackWhereItWasAndNothingIsReplaced() throws {
        let s = try Scratch(); let l = try library(s)
        let zip = s.base.appendingPathComponent("all.zip")
        try Backup.make(of: s.root, root: s.root, to: zip)
        let info = try Backup.info(zip)
        XCTAssertTrue(info.isEverything); XCTAssertEqual(info.notes, 2)
        let before = s.store.load()

        // one note deleted, one changed since the backup
        try s.store.delete(l.note, allowNonEmpty: false)
        let garden = s.root.appendingPathComponent("Home_tab/Garden_note")
        try s.store.saveNote(garden, body: "changed since", showPictures: false, pictureWidth: 320, keepVersions: 0)
        let r = try Backup.restore(zip, into: s.root, mode: .whereItWas)
        XCTAssertEqual(r.notesRestored, 1); XCTAssertEqual(r.notesLeftAlone, 1)
        XCTAssertEqual(try s.store.readNote(l.note).body, "the plan")
        XCTAssertEqual(s.store.attachments(of: l.note), ["pic.png"])
        XCTAssertEqual(try s.store.readNote(garden).body, "changed since", "a note that is there is never replaced")
        XCTAssertEqual(s.store.load().all.map(\.id), before.all.map(\.id), "same ids, same order")

        // onto an empty folder: the whole thing
        let fresh = s.base.appendingPathComponent("Fresh")
        XCTAssertEqual(try Backup.restore(zip, into: fresh, mode: .whereItWas).notesRestored, 2)
        XCTAssertEqual(NotesStore(root: fresh).load().all.map(\.title), before.all.map(\.title))
    }

    func testEverythingAsACopyMakesNewTabsWithTheEnding() throws {
        let s = try Scratch(); _ = try library(s)
        let zip = s.base.appendingPathComponent("all.zip")
        try Backup.make(of: s.root, root: s.root, to: zip)
        let r = try Backup.restore(zip, into: s.root, mode: .copy(ending: "restore", into: nil))
        XCTAssertEqual(r.notesRestored, 2); XCTAssertEqual(r.made.map(\.lastPathComponent).sorted(), ["Home_restore_tab", "My_work_restore_tab"])
        let lib = s.store.load()
        XCTAssertEqual(lib.tabs.map(\.title), ["My work", "Home", "Home restore", "My work restore"])
        XCTAssertEqual(Set(lib.all.map(\.id)).count, lib.all.count, "the copies have their own ids")
        XCTAssertEqual(lib.tabs[3].all.map(\.title), ["My work restore", "project 1", "Plan: A/B"])
        // again: still nothing replaced
        let again = try Backup.restore(zip, into: s.root, mode: .copy(ending: "restore", into: nil))
        XCTAssertEqual(again.made.map(\.lastPathComponent).sorted(), ["Home_restore_2_tab", "My_work_restore_2_tab"])
    }

    func testOneDirectoryOrNoteBackedUpAndRestoredInSeveralWays() throws {
        let s = try Scratch(); let l = try library(s)
        let zip = s.base.appendingPathComponent("dir.zip")
        try Backup.make(of: l.dir, root: s.root, to: zip)
        let info = try Backup.info(zip)
        XCTAssertEqual(info.scope, "My_work_tab/project_1"); XCTAssertEqual(info.title, "project 1"); XCTAssertEqual(info.notes, 1)

        // as a copy beside the original
        var r = try Backup.restore(zip, into: s.root, mode: .copy(ending: "_restore", into: nil))
        XCTAssertEqual(r.made.map(\.lastPathComponent), ["project_1_restore"])
        XCTAssertEqual(s.store.load().tabs[0].children.map(\.title), ["project 1", "project 1 restore"])
        // as a copy in another tab
        let home = s.root.appendingPathComponent("Home_tab")
        r = try Backup.restore(zip, into: s.root, mode: .copy(ending: "old", into: home))
        XCTAssertEqual(r.made.map(\.path), [home.appendingPathComponent("project_1_old").path])
        XCTAssertEqual(s.store.load().tabs[1].children.map(\.title), ["Garden", "project 1 old"])

        // the whole tab is gone: "where it was" makes the tab again, with its exact title
        try s.store.delete(l.tab, allowNonEmpty: true)
        r = try Backup.restore(zip, into: s.root, mode: .whereItWas)
        XCTAssertEqual(r.notesRestored, 1)
        let lib = s.store.load()
        XCTAssertEqual(lib.tabs.map(\.title).sorted(), ["Home", "My work"])
        let work = try XCTUnwrap(lib.tabs.first { $0.title == "My work" })
        XCTAssertEqual(work.all.map(\.title), ["My work", "project 1", "Plan: A/B"])

        // one note
        let noteZip = s.base.appendingPathComponent("note.zip")
        let note = s.root.appendingPathComponent("My_work_tab/project_1/Plan_A_B_note")
        try Backup.make(of: note, root: s.root, to: noteZip)
        r = try Backup.restore(noteZip, into: s.root, mode: .copy(ending: "restore", into: nil))
        XCTAssertEqual(r.made.map(\.lastPathComponent), ["Plan_A_B_restore_note"])
        XCTAssertEqual(try s.store.readNote(r.made[0]).title, "Plan: A/B restore")
        XCTAssertEqual(s.store.attachments(of: r.made[0]), ["pic.png"])
    }

    func testAFileThatIsNotABackupIsRefusedAndNothingChanges() throws {
        let s = try Scratch(); _ = try library(s)
        let junk = s.base.appendingPathComponent("junk.zip"); try Data("not a zip".utf8).write(to: junk)
        XCTAssertThrowsError(try Backup.restore(junk, into: s.root, mode: .whereItWas))
        let plain = s.base.appendingPathComponent("plain.zip")
        try Backup.run("/usr/bin/zip", ["-q", "-j", plain.path, s.root.appendingPathComponent("My_work_tab/_tab.yaml").path])
        XCTAssertThrowsError(try Backup.restore(plain, into: s.root, mode: .whereItWas)) {
            XCTAssertEqual($0.localizedDescription, "This file isn't a backup made by My Notes, so nothing was restored.")
        }
        XCTAssertEqual(s.store.load().tabs.count, 2)
    }

    func testAutomaticBackupsRunWhenDueAndOldOnesGo() throws {
        let s = try Scratch(); _ = try library(s)
        var set = AppSettings()
        XCTAssertFalse(Backup.isDue(set))
        set.autoBackup = true
        XCTAssertTrue(Backup.isDue(set))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        set.lastAutoBackup = now
        XCTAssertFalse(Backup.isDue(set, now: now + 3600)); XCTAssertTrue(Backup.isDue(set, now: now + 90_000))
        set.backupEvery = .week
        XCTAssertFalse(Backup.isDue(set, now: now + 90_000))
        let folder = s.base.appendingPathComponent("Backups")
        try Data().write(to: s.base.appendingPathComponent("unrelated.zip"))
        for i in 0..<4 { try Backup.runAutomatic(root: s.root, folder: folder, keep: 2, now: now + Double(i) * 86_400) }
        let kept = Backup.automatic(in: folder)
        XCTAssertEqual(kept.count, 2)
        XCTAssertTrue(kept[0].lastPathComponent > kept[1].lastPathComponent)
        XCTAssertEqual(try Backup.info(kept[0]).notes, 2)
        XCTAssertEqual(Backup.suggestedName(title: "project 1", now: now).hasPrefix("My Notes backup — project 1 "), true)
    }
}
