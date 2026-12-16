// Backups that are checked: after a backup is made it is opened again and every note in it read back
// (`Backup.check`), and an automatic backup that fails its check never pushes a good one out (`Backup.runAutomatic`).
// The damaged backups here are really damaged: cut short, or with bytes changed inside a stored file.
import XCTest
@testable import MyNotesCore

final class BackupCheckTests: XCTestCase {
    private let fm = FileManager.default

    @discardableResult
    private func library(_ s: Scratch) throws -> (tab: URL, dir: URL, note: URL, garden: URL) {
        let tab = try s.store.createTab(title: "My work")
        let dir = try s.store.createDirectory(title: "project 1", in: tab)
        let note = try s.store.createNote(title: "Plan: A/B", in: dir)
        try s.store.saveNote(note, body: String(repeating: "the plan, step by step. ", count: 200), showPictures: false, pictureWidth: 320, keepVersions: 3)
        _ = try s.store.attach(Data([1, 2, 3]), named: "pic.png", to: note)
        try s.store.createNote(title: "Second thoughts", in: dir)
        let other = try s.store.createTab(title: "Home")
        let garden = try s.store.createNote(title: "Garden", in: other)
        return (tab, dir, note, garden)
    }

    private func zip(_ s: Scratch, _ name: String = "b.zip") -> URL { s.base.appendingPathComponent(name) }

    func testAGoodBackupOfEverythingATabADirectoryOrANotePassesAndCounts() throws {
        let s = try Scratch(); let l = try library(s)
        for (item, notes) in [(s.root, 3), (l.tab, 2), (l.dir, 2), (l.note, 1), (l.garden, 1)] {
            let z = zip(s, "b-\(notes)-\(item.lastPathComponent).zip")
            try Backup.make(of: item, root: s.root, to: z)
            let c = try Backup.check(z, against: s.root)
            XCTAssertEqual(c.notes, notes, item.lastPathComponent)
            XCTAssertEqual(c.expected, notes)
            XCTAssertEqual(try Backup.check(z).notes, notes, "the notes folder is only needed for notes that are odd there too")
        }
        XCTAssertEqual(Backup.readWords(0), "it can be read, and it holds no notes")
        XCTAssertEqual(Backup.readWords(1), "the note in it can be read")
        XCTAssertEqual(Backup.readWords(412), "all 412 notes in it can be read")
    }

    func testNamesWithAccentsEmojiQuotesBracketsWildcardsAndALeadingDashWork() throws {
        let s = try Scratch()
        let odd = ["-Café “quoted” [draft] *?", "Zoë's 🎉 party (2026)", "-n", "a[b]c ? * \"x\""]
        let tab = try s.store.createTab(title: odd[0])
        let dir = try s.store.createDirectory(title: odd[1], in: tab)
        for (i, t) in odd.enumerated() {
            let n = try s.store.createNote(title: t, in: i % 2 == 0 ? tab : dir)
            try s.store.saveNote(n, body: "words of \(t) — ünïcödé ✓", showPictures: false, pictureWidth: 320, keepVersions: 3)
            _ = try s.store.attach(Data(repeating: 7, count: 100), named: "-\(t).png", to: n)
        }
        let z = zip(s)
        try Backup.make(of: s.root, root: s.root, to: z)
        let c = try Backup.check(z, against: s.root)
        XCTAssertEqual(c.notes, 4)
        XCTAssertEqual(c.taken.filter { $0.hasSuffix("/note.yaml") }.count, 4, c.taken.joined(separator: "\n"))
        // and a backup of the directory with the emoji in its name
        let dz = zip(s, "dir.zip")
        try Backup.make(of: dir, root: s.root, to: dz)
        XCTAssertEqual(try Backup.check(dz, against: s.root).notes, 2)
    }

    func testAnAttachedFileOfSomeMegabytesIsNotTakenOutToCheck() throws {
        let s = try Scratch(); let l = try library(s)
        var big = Data(count: 4_000_000)
        big.withUnsafeMutableBytes { p in for i in stride(from: 0, to: p.count, by: 97) { p[i] = UInt8(i % 251) } }
        _ = try s.store.attach(big, named: "holiday.mov", to: l.note)
        let z = zip(s)
        try Backup.make(of: s.root, root: s.root, to: z)
        let c = try Backup.check(z, against: s.root)
        XCTAssertEqual(c.notes, 3)
        XCTAssertFalse(c.taken.isEmpty)
        XCTAssertTrue(c.taken.allSatisfy { $0.hasSuffix(".yaml") }, c.taken.joined(separator: " | "))
        XCTAssertFalse(c.taken.contains { $0.contains("/attachments/") || $0.contains("/versions/") }, "only the small files")
        XCTAssertTrue(c.taken.contains("_backup.yaml"))
        // nothing is left behind in the temporary folder
        let left = try fm.contentsOfDirectory(atPath: fm.temporaryDirectory.path).filter { $0.hasPrefix("mynotes-check-") }
        XCTAssertEqual(left, [])
    }

    func testAZipCutShortFails() throws {
        let s = try Scratch(); try library(s)
        let z = zip(s)
        try Backup.make(of: s.root, root: s.root, to: z)
        let data = try Data(contentsOf: z)
        try data.prefix(data.count * 2 / 3).write(to: z)
        XCTAssertThrowsError(try Backup.check(z, against: s.root)) { e in
            XCTAssertEqual(e.localizedDescription, "The backup could not be read back: the file is damaged, or was not written to the end.")
        }
    }

    func testBytesChangedInsideOneNoteFileFail() throws {
        let s = try Scratch(); try library(s)
        let z = zip(s)
        try Backup.make(of: s.root, root: s.root, to: z)
        try damage(z, file: "./My_work_tab/project_1/Plan_A_B_note/note.yaml")
        XCTAssertThrowsError(try Backup.check(z, against: s.root)) { e in
            guard case BackupError.unreadable(let what) = e else { return XCTFail("\(e)") }
            XCTAssertEqual(what, "the note “Plan: A/B” in it is damaged", "named by its title")
        }
    }

    /// Changes bytes in the middle of one stored file's data inside a zip (found by its local header).
    private func damage(_ zip: URL, file: String) throws {
        var data = try Data(contentsOf: zip)
        var name = Data(file.utf8)
        if data.range(of: name) == nil { name = Data(file.dropFirst(2).utf8) }   // zip may keep "./" off
        let at = try XCTUnwrap(data.range(of: name), "the file is in the zip").lowerBound
        let header = at - 30
        XCTAssertEqual(data[header..<header + 4], Data([0x50, 0x4B, 0x03, 0x04]), "a local header")
        func le16(_ i: Int) -> Int { Int(data[i]) | Int(data[i + 1]) << 8 }
        func le32(_ i: Int) -> Int { le16(i) | le16(i + 2) << 16 }
        let size = le32(header + 18), nameLen = le16(header + 26), extraLen = le16(header + 28)
        XCTAssertGreaterThan(size, 8)
        let start = header + 30 + nameLen + extraLen
        for i in start + size / 2 ..< start + size / 2 + 4 { data[i] ^= 0x5A }
        try data.write(to: zip)
    }

    func testAFileThatIsNotABackupFails() throws {
        let s = try Scratch(); try library(s)
        let junk = zip(s, "junk.zip"); try Data("not a zip at all".utf8).write(to: junk)
        XCTAssertThrowsError(try Backup.check(junk)) { XCTAssertEqual($0.localizedDescription, "The backup could not be read back: it is not a backup made by My Notes.") }
        let plain = zip(s, "plain.zip")
        try Backup.run("/usr/bin/zip", ["-q", "-j", plain.path, s.root.appendingPathComponent("My_work_tab/_tab.yaml").path])
        XCTAssertThrowsError(try Backup.check(plain)) {
            XCTAssertEqual($0.localizedDescription, "The backup could not be read back: the small file in it that says what it holds (_backup.yaml) is missing or damaged.")
        }
        XCTAssertThrowsError(try Backup.check(zip(s, "nowhere.zip"))) { XCTAssertEqual($0.localizedDescription, "The backup could not be read back: the file is not there.") }
    }

    func testANoteThatIsNotUTF8InTheNotesFolderTooIsNotTheBackupsFault() throws {
        let s = try Scratch(); let l = try library(s)
        // written by hand in another encoding: "Café" in Latin-1
        let latin = Data("id: 1234\ntitle: Caf".utf8) + Data([0xE9]) + Data("\nbody: |2-\n  na\u{EF}ve\n".utf8)
        try latin.write(to: l.garden.appendingPathComponent("note.yaml"))
        let z = zip(s)
        try Backup.make(of: s.root, root: s.root, to: z)
        XCTAssertEqual(try Backup.check(z, against: s.root).notes, 3, "odd in the notes folder in the same way: passes")
        // without the notes folder to compare with, the odd note is reported
        XCTAssertThrowsError(try Backup.check(z)) { XCTAssertEqual($0.localizedDescription, "The backup could not be read back: the note “Caf\u{E9}” in it can't be read.") }
        // (the note in the notes folder changed since it was packed: BackupCheckReviewTests, no failure either)
    }

    func testAnEmptyNotesFolderAndATabWithoutNotes() throws {
        let s = try Scratch()
        let z = zip(s)
        try Data().write(to: s.root.appendingPathComponent(".hidden"))   // (zip refuses a folder with nothing at all in it)
        try Backup.make(of: s.root, root: s.root, to: z)
        XCTAssertEqual(try Backup.check(z, against: s.root).notes, 0)
        try s.store.createTab(title: "Notes")
        let z2 = zip(s, "tab.zip")
        try Backup.make(of: s.root, root: s.root, to: z2)
        let c = try Backup.check(z2, against: s.root)
        XCTAssertEqual(c.notes, 0); XCTAssertEqual(c.expected, 0)
    }

    func testACountALittleDifferentPassesButMostNotesMissingFails() throws {
        let s = try Scratch(); let l = try library(s)
        let z = zip(s)
        try Backup.make(of: s.root, root: s.root, to: z)
        // as if one note had gone while the backup was made: _backup.yaml says 4, 3 are in it
        let manifest = s.base.appendingPathComponent("m/_backup.yaml")
        try fm.createDirectory(at: manifest.deletingLastPathComponent(), withIntermediateDirectories: true)
        let said = try Backup.run("/usr/bin/unzip", ["-p", z.path, "_backup.yaml"])
        try Data(said.split(separator: "\n").map { $0.hasPrefix("notes:") ? "notes: 4" : String($0) }.joined(separator: "\n").utf8).write(to: manifest)
        try Backup.run("/usr/bin/zip", ["-q", "-j", z.path, manifest.path])
        XCTAssertEqual(try Backup.check(z, against: s.root).notes, 3, said)
        try Data(said.split(separator: "\n").map { $0.hasPrefix("notes:") ? "notes: 40" : String($0) }.joined(separator: "\n").utf8).write(to: manifest)
        try Backup.run("/usr/bin/zip", ["-q", "-j", z.path, manifest.path])
        XCTAssertThrowsError(try Backup.check(z, against: s.root)) { XCTAssertEqual($0.localizedDescription, "The backup could not be read back: it holds only 3 of the 40 notes it should.") }
        _ = l
    }

    func testAutomaticBackupsRemoveTheOldestOnlyAfterAGoodCheck() throws {
        let s = try Scratch(); try library(s)
        let folder = s.base.appendingPathComponent("Backups")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func aside() -> [String] { ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(Backup.asidePrefix) }.sorted() }
        for i in 0..<2 {
            let made = try Backup.runAutomatic(root: s.root, folder: folder, keep: 2, now: now + Double(i) * 86_400)
            XCTAssertEqual(made.notes, 3)
        }
        let good = Backup.automatic(in: folder)
        XCTAssertEqual(good.count, 2)

        // a third one is damaged between making and checking: it is set aside under another name, both good ones stay
        var damaged: URL?
        XCTAssertThrowsError(try Backup.runAutomatic(root: s.root, folder: folder, keep: 2, now: now + 2 * 86_400,
                                                     beforeCheck: { damaged = $0; try self.damage($0, file: "./Home_tab/Garden_note/note.yaml") })) { e in
            guard case BackupError.failedCheck(let what, let left) = e else { return XCTFail("\(e)") }
            XCTAssertEqual(what, "the note “Garden” in it is damaged")
            XCTAssertEqual(left, Backup.asidePrefix + (damaged?.lastPathComponent ?? "?"))
            XCTAssertEqual(Backup.reason(for: e, folder: folder), "The new backup could not be read back: the note “Garden” in it is damaged. It was set aside in the folder for backups as “\(left ?? "?")”, and the backups made before it were kept.")
        }
        XCTAssertEqual(Backup.automatic(in: folder), good, "every good one is still there, and the bad one isn't counted")
        XCTAssertEqual(aside(), [Backup.asidePrefix + (try XCTUnwrap(damaged).lastPathComponent)])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: s.trashed.path), [], "nothing goes to the Trash")

        // two more that are cut short: however often the check fails, only the newest one set aside is kept (a
        // check that failed every hour would otherwise fill the disk with backups that can't be read)
        for day in [3.0, 4.0] {
            XCTAssertThrowsError(try Backup.runAutomatic(root: s.root, folder: folder, keep: 2, now: now + day * 86_400,
                                                         beforeCheck: { damaged = $0; let d = try Data(contentsOf: $0); try d.prefix(d.count / 2).write(to: $0) }))
            XCTAssertEqual(Backup.automatic(in: folder), good)
            XCTAssertEqual(aside(), [Backup.asidePrefix + (try XCTUnwrap(damaged).lastPathComponent)], "one file set aside: the newest")
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path).count, 3, "two good backups and one set aside, nothing else")

        // the next good one pushes the oldest out, and the one set aside goes with the trouble
        let next = try Backup.runAutomatic(root: s.root, folder: folder, keep: 2, now: now + 5 * 86_400)
        XCTAssertEqual(Backup.automatic(in: folder), [next.file, good[0]])
        XCTAssertEqual(aside(), [])

        // two in the same second (Back Up Now pressed twice): the second never replaces the first, even when it fails
        let same = now + 6 * 86_400
        let first = try Backup.runAutomatic(root: s.root, folder: folder, keep: 5, now: same)
        XCTAssertThrowsError(try Backup.runAutomatic(root: s.root, folder: folder, keep: 5, now: same,
                                                     beforeCheck: { let d = try Data(contentsOf: $0); try d.prefix(d.count / 2).write(to: $0) }))
        XCTAssertNoThrow(try Backup.check(first.file))
        let second = try Backup.runAutomatic(root: s.root, folder: folder, keep: 5, now: same)
        XCTAssertNotEqual(second.file, first.file)
        XCTAssertEqual(Array(Backup.automatic(in: folder).prefix(2)), [second.file, first.file], "the later one counts as the newer")
    }

    /// Making a backup only reads the notes folder. (It used to load it with a store that writes the id a folder
    /// made by hand lacks: from a background thread, into the folder being packed.)
    func testMakingABackupWritesNothingIntoTheNotesFolder() throws {
        let s = try Scratch(); try library(s)
        // a tab and a note made by hand, with no ids and no settings file of their own
        let loose = s.root.appendingPathComponent("By_hand_tab/Loose_note")
        try fm.createDirectory(at: loose, withIntermediateDirectories: true)
        try Data("title: \"Loose\"\nbody: |2-\n  written by hand\n".utf8).write(to: loose.appendingPathComponent("note.yaml"))
        func everything() throws -> [String: Data] {
            var out: [String: Data] = [:]
            let walk = try XCTUnwrap(fm.enumerator(at: s.root, includingPropertiesForKeys: [.isRegularFileKey]))
            for case let u as URL in walk where (try u.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true {
                out[String(u.standardizedFileURL.path.dropFirst(s.root.standardizedFileURL.path.count))] = try Data(contentsOf: u)
            }
            return out
        }
        let before = try everything()
        XCTAssertNil(before["/By_hand_tab/_tab.yaml"], "the folder made by hand has no settings file yet")
        try Backup.make(of: s.root, root: s.root, to: zip(s))
        XCTAssertEqual(try everything(), before, "not one file of the notes folder was made or changed")
        XCTAssertEqual(try Backup.check(zip(s), against: s.root).notes, 4, "and the note made by hand is in the backup")
    }

    func testTheUsualReasonsAreSaidInPlainWords() throws {
        let s = try Scratch(); try library(s)
        // a disk that is not plugged in: said so, and nothing is made under /Volumes
        let away = URL(fileURLWithPath: "/Volumes/No such disk \(UUID().uuidString.prefix(8))/My Notes backups")
        XCTAssertNotNil(Backup.missingDisk(for: away))
        XCTAssertNil(Backup.missingDisk(for: s.base))
        XCTAssertNil(Backup.missingDisk(for: URL(fileURLWithPath: "/Volumes")))
        XCTAssertThrowsError(try Backup.runAutomatic(root: s.root, folder: away, keep: 2)) { e in
            let disk = away.deletingLastPathComponent().lastPathComponent
            XCTAssertEqual(Backup.reason(for: e, folder: away), "The folder for backups, “\(away.path)”, is on the disk “\(disk)”, which is not plugged in. Plug the disk in, or choose another folder for backups.")
        }
        XCTAssertFalse(fm.fileExists(atPath: away.deletingLastPathComponent().path))

        // a folder My Notes may not write in
        let locked = s.base.appendingPathComponent("Locked")
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        XCTAssertThrowsError(try Backup.runAutomatic(root: s.root, folder: locked, keep: 2)) {
            XCTAssertEqual(Backup.reason(for: $0, folder: locked), "My Notes is not allowed to write in the folder for backups, “\(locked.path)”. Choose another folder for backups.")
        }
        XCTAssertThrowsError(try Backup.runAutomatic(root: s.root, folder: locked.appendingPathComponent("Inner"), keep: 2)) {
            XCTAssertTrue(Backup.reason(for: $0, folder: locked).hasPrefix("My Notes is not allowed to write"))
        }
        // a full disk, as the system says it
        let full = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))])
        XCTAssertEqual(Backup.reason(for: full, folder: s.base), "There is not enough room on the disk to make the backup (the folder for backups is “\(s.base.path)”). Make some room, or choose another folder for backups.")
        XCTAssertEqual(Backup.reason(for: CocoaError(.fileWriteOutOfSpace), folder: s.base).hasPrefix("There is not enough room on the disk"), true)
        // anything else: a plain first sentence, then the system's own words
        let other = NSError(domain: "Elsewhere", code: 7, userInfo: [NSLocalizedDescriptionKey: "Something odd happened."])
        XCTAssertEqual(Backup.reason(for: other, folder: s.base), "The backup could not be made. Something odd happened.")
        XCTAssertEqual(BackupError.folderNotThere("/x").localizedDescription, "The folder for backups, “/x”, is not there and could not be made. Choose another folder for backups.")
    }

    func testOlderSettingsFilesStillReadAndTheNewOnesRoundTrip() throws {
        let older = #"{ "autoBackup" : true, "lastAutoBackup" : 800000000, "backupsToKeep" : 5 }"#
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(older.utf8))
        XCTAssertTrue(s.autoBackup); XCTAssertEqual(s.backupsToKeep, 5)
        XCTAssertEqual(s.lastAutoBackup, Date(timeIntervalSinceReferenceDate: 800_000_000))
        XCTAssertNil(s.lastBackupNotes); XCTAssertNil(s.backupTrouble); XCTAssertNil(s.backupTroubleSince)
        XCTAssertEqual(BackupStatus(s, spell: { _ in "then" }).words, "Last backup: then.", "made before backups were checked")

        var t = s
        t.lastBackupNotes = 412; t.backupTrouble = "The disk is away."; t.backupTroubleSince = Date(timeIntervalSinceReferenceDate: 800_003_600)
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(back, t)
        // a value of the wrong kind is left out, not a reason to lose the whole file
        let wrong = #"{ "lastBackupNotes" : "many", "backupTrouble" : 3, "versionsToKeep" : 7 }"#
        let w = try JSONDecoder().decode(AppSettings.self, from: Data(wrong.utf8))
        XCTAssertNil(w.lastBackupNotes); XCTAssertNil(w.backupTrouble); XCTAssertEqual(w.versionsToKeep, 7)
    }
}
