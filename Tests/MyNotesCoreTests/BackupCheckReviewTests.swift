// Backups that are checked, from the review of the first build: a directory may be called "attachments" or
// "versions" and its notes are still read back, and a note removed while the backup is being made is no reason
// for the backup to fail.
import XCTest
@testable import MyNotesCore

final class BackupCheckReviewTests: XCTestCase {
    private let fm = FileManager.default

    func testNotesInADirectoryCalledAttachmentsOrVersionsAreReadBack() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "Work")
        let a = try s.store.createDirectory(title: "attachments", in: tab)
        let v = try s.store.createDirectory(title: "versions", in: a)
        for (i, parent) in [a, a, v, v, tab].enumerated() {
            let n = try s.store.createNote(title: "Note \(i)", in: parent)
            try s.store.saveNote(n, body: "words \(i)", showPictures: false, pictureWidth: 320, keepVersions: 3)
            try s.store.saveNote(n, body: "more words \(i)", showPictures: false, pictureWidth: 320, keepVersions: 3)
            _ = try s.store.attach(Data(repeating: 9, count: 400), named: "note.yaml", to: n)   // an attached file with a note file's name
        }
        for (item, notes) in [(s.root, 5), (a, 4), (v, 2)] {
            let z = s.base.appendingPathComponent("\(notes).zip")
            try Backup.make(of: item, root: s.root, to: z)
            let c = try Backup.check(z, against: s.root)
            XCTAssertEqual(c.notes, notes, item.lastPathComponent)
            XCTAssertEqual(c.taken.filter { $0.hasSuffix("/note.yaml") }.count, notes, c.taken.joined(separator: "\n"))
            XCTAssertFalse(c.taken.contains { $0.contains("_note/attachments/") || $0.contains("_note/versions/") }, c.taken.joined(separator: "\n"))
        }
    }

    func testANoteRemovedWhileTheBackupIsBeingMadeIsNoFailure() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "Work")
        let big = try s.store.createNote(title: "Film", in: tab)
        var data = Data(count: 120_000_000)
        data.withUnsafeMutableBytes { p in arc4random_buf(p.baseAddress!, p.count) }   // slow to pack: time to remove a note meanwhile
        _ = try s.store.attach(data, named: "film.mov", to: big)
        var others: [URL] = []
        for i in 0..<10 { others.append(try s.store.createNote(title: "Z\(i)", in: tab)) }
        let gone = others[5], trash = s.store.trash
        let z = s.base.appendingPathComponent("b.zip")
        let done = expectation(description: "removed")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { try? trash(gone); done.fulfill() }
        XCTAssertNoThrow(try Backup.make(of: s.root, root: s.root, to: z))
        wait(for: [done], timeout: 10)
        XCTAssertFalse(fm.fileExists(atPath: gone.path))
        let c = try Backup.check(z, against: s.root)
        XCTAssertGreaterThanOrEqual(c.notes, 10)

        // a file that can't be read is still a failure
        let locked = others[2].appendingPathComponent("note.yaml")
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path) }
        XCTAssertThrowsError(try Backup.make(of: s.root, root: s.root, to: s.base.appendingPathComponent("c.zip")))
    }

    func testMissingNotesAreSaidRightForNoneAndOne() throws {
        let s = try Scratch()
        try s.store.createTab(title: "Empty")
        let z = s.base.appendingPathComponent("b.zip")
        try Backup.make(of: s.root, root: s.root, to: z)
        let said = try Backup.run("/usr/bin/unzip", ["-p", z.path, "_backup.yaml"])
        let manifest = s.base.appendingPathComponent("m/_backup.yaml")
        try fm.createDirectory(at: manifest.deletingLastPathComponent(), withIntermediateDirectories: true)
        for (count, words) in [(1, "the note it should hold is not in it"), (7, "none of the 7 notes it should hold are in it")] {
            try Data(said.split(separator: "\n").map { $0.hasPrefix("notes:") ? "notes: \(count)" : String($0) }.joined(separator: "\n").utf8).write(to: manifest)
            try Backup.run("/usr/bin/zip", ["-q", "-j", z.path, manifest.path])
            XCTAssertThrowsError(try Backup.check(z, against: s.root)) { XCTAssertEqual($0.localizedDescription, "The backup could not be read back: \(words).") }
        }
    }
}

final class BackupCheckReviewTrashTests: XCTestCase {
    /// A new backup that fails its check: the words say where it is and what it is called now (it is set aside
    /// in the folder for backups, not put in the Trash), or that it could not be kept.
    func testABadBackupIsSaidToBeSetAsideInTheFolder() throws {
        let s = try Scratch()
        try s.store.createNote(title: "Plan", in: try s.store.createTab(title: "Work"))
        let folder = s.base.appendingPathComponent("Backups")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertThrowsError(try Backup.runAutomatic(root: s.root, folder: folder, keep: 2, now: now,
                                                     beforeCheck: { let d = try Data(contentsOf: $0); try d.prefix(d.count / 2).write(to: $0) })) { e in
            let left = try? FileManager.default.contentsOfDirectory(atPath: folder.path).first { $0.hasPrefix("Could not be read back - ") }
            XCTAssertNotNil(left)
            XCTAssertEqual(Backup.reason(for: e, folder: folder), "The new backup could not be read back: the file is damaged, or was not written to the end. It was set aside in the folder for backups as “\(left ?? "")”, and the backups made before it were kept.")
        }
        XCTAssertEqual(Backup.automatic(in: folder), [], "it is not counted as a backup")
        XCTAssertEqual(BackupError.failedCheck("the file is damaged, or was not written to the end", leftAs: nil).localizedDescription,
                       "The new backup could not be read back: the file is damaged, or was not written to the end. It was removed, and the backups made before it were kept.")
    }

    /// The hint under the buttons never says "0 are in the folder" about a disk that is not plugged in, while the
    /// line above says a good one was made there.
    func testTheHintCountsOnlyWhatCanBeSeen() {
        XCTAssertEqual(BackupStatus.hint(inFolder: 0), "Made while the app is open, when one is due. 0 are in the folder; the oldest are removed beyond the number kept. A good folder is one on another disk or in a cloud folder.")
        XCTAssertEqual(BackupStatus.hint(inFolder: 1), "Made while the app is open, when one is due. 1 is in the folder; the oldest are removed beyond the number kept. A good folder is one on another disk or in a cloud folder.")
        XCTAssertEqual(BackupStatus.hint(inFolder: nil), "Made while the app is open, when one is due. The oldest are removed beyond the number kept. A good folder is one on another disk or in a cloud folder.")
    }

    /// What is damaged is said by the note's title, not by where its file is inside the backup.
    func testADamagedFileIsNamedByItsNotesTitle() {
        let title: (String) -> String? = { $0 == "Work_tab/Plan_A_B_note" ? "Plan: A/B" : nil }
        XCTAssertEqual(Backup.damaged("Work_tab/Plan_A_B_note/note.yaml", title: title), "the note “Plan: A/B” in it is damaged")
        XCTAssertEqual(Backup.damaged("Work_tab/Plan_A_B_note/attachments/pic.png", title: title), "the file “pic.png” attached to the note “Plan: A/B” in it is damaged")
        XCTAssertEqual(Backup.damaged("Work_tab/Plan_A_B_note/versions/2026-12-03 0912.yaml", title: title), "an earlier version of the note “Plan: A/B” in it is damaged")
        XCTAssertEqual(Backup.damaged("Home_tab/Gone_note/note.yaml", title: title), "the note “Gone” in it is damaged", "not in the notes folder: as its folder says it")
        XCTAssertEqual(Backup.damaged("Work_tab/_tab.yaml", title: title), "the file “Work_tab/_tab.yaml” in it is damaged")
        XCTAssertEqual(Backup.damaged("_backup.yaml", title: title), "the file “_backup.yaml” in it is damaged")
        XCTAssertEqual(Backup.damage(in: "    testing: Work_tab/Plan_A_B_note/attachments/pic.png  bad CRC 1a2b3c4d  (should be 5e6f7a8b)", title: title),
                       "the file “pic.png” attached to the note “Plan: A/B” in it is damaged")
    }

    /// A note written by hand in another encoding, changed or removed in the notes folder after it was packed (it
    /// was saved while the backup was being made): the backup holds it exactly as it was, which the zip's own test
    /// proves, so that is no failure of the backup.
    func testAnOddNoteChangedOrRemovedAfterItWasPackedIsNoFailure() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "Work")
        let odd = try s.store.createNote(title: "Garden", in: tab)
        try s.store.createNote(title: "Plan", in: tab)
        let latin = Data("id: 1234\ntitle: Caf".utf8) + Data([0xE9]) + Data("\nbody: |2-\n  na\u{EF}ve\n".utf8)
        try latin.write(to: odd.appendingPathComponent("note.yaml"))
        let z = s.base.appendingPathComponent("b.zip")
        try Backup.make(of: s.root, root: s.root, to: z)
        XCTAssertEqual(try Backup.check(z, against: s.root).notes, 2)
        // saved again by My Notes (as UTF-8) between packing and checking
        try Data("id: 1234\ntitle: Caf\u{E9}\nbody: |2-\n  na\u{EF}ve\n".utf8).write(to: odd.appendingPathComponent("note.yaml"))
        XCTAssertEqual(try Backup.check(z, against: s.root).notes, 2, "changed since it was packed")
        // moved to the Trash between packing and checking
        try s.store.trash(odd)
        XCTAssertEqual(try Backup.check(z, against: s.root).notes, 2, "gone since it was packed")
        // without the notes folder to compare with it is still said
        XCTAssertThrowsError(try Backup.check(z))
    }
}
