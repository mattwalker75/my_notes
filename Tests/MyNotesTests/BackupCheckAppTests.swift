// Backups that are checked, as the app runs them: a good automatic backup is kept in the settings with what its
// check read, and clears any trouble quietly; a failing one keeps why and since when, says so once (and once more
// after a new launch), and Back Up Now always says what happened. Settings › Backups words every state from the
// settings alone (`BackupStatus`). "A disk that is not plugged in" is a path under /Volumes that is not there:
// nothing is ever made there.
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class BackupCheckAppTests: XCTestCase {
    private var base: URL!
    private var home: URL { base.appendingPathComponent("Home") }
    private var notes: URL { base.appendingPathComponent("Notes") }
    private var backups: URL { base.appendingPathComponent("Backups") }
    private var trashed: URL { base.appendingPathComponent("Trash") }
    private let away = "/Volumes/Not plugged in \(UUID().uuidString.prefix(8))/My Notes backups"
    private let fm = FileManager.default

    override func setUp() async throws {
        base = fm.temporaryDirectory.appendingPathComponent("mynotes-backupcheck-\(UUID().uuidString)")
        try fm.createDirectory(at: trashed, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let base { try? fm.removeItem(at: base) }
    }

    /// A model on the scratch home with automatic backups on into `folder`, as at launch (a tab with two notes).
    private func model(folder: String? = nil, edit: (inout AppSettings) -> Void = { _ in }) throws -> AppModel {
        var s = fm.fileExists(atPath: home.appendingPathComponent("settings.json").path) ? SettingsStore(home: home).load() : AppSettings()
        s.notesFolder = notes.path
        s.autoBackup = true
        s.backupFolder = folder ?? backups.path
        edit(&s)
        try SettingsStore(home: home).save(s)
        let m = AppModel(home: home)
        m.confirm = { _, _, _ in true }
        let t = trashed
        m.store.trash = { url in try FileManager.default.moveItem(at: url, to: t.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)) }
        if m.library.all.filter({ $0.kind == .note }).isEmpty, let tab = m.currentTab?.id {
            m.createNote("Shopping", in: tab)
            m.createNote("Garden", in: tab)
            m.saveEverything()
        }
        return m
    }

    private var saved: AppSettings { SettingsStore(home: home).load() }

    /// Runs the backup and waits until it is done (made and checked on another thread).
    private func backUp(_ m: AppModel, force: Bool = false) {
        m.runAutomaticBackupIfDue(force: force)
        let until = Date().addingTimeInterval(20)
        while m.backingUp && Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertFalse(m.backingUp)
    }

    func testAGoodAutomaticBackupIsKeptWithWhatItsCheckReadAndClearsTroubleQuietly() throws {
        let m = try model { s in s.backupTrouble = "Something went wrong before."; s.backupTroubleSince = Date(timeIntervalSinceNow: -7200) }
        let before = Date()
        backUp(m)
        XCTAssertNil(m.problem, "a good one says nothing")
        XCTAssertNil(m.notice)
        XCTAssertEqual(m.automaticBackups.count, 1)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(m.settings.lastAutoBackup), before.addingTimeInterval(-1))
        XCTAssertEqual(m.settings.lastBackupNotes, 2)
        XCTAssertNil(m.settings.backupTrouble); XCTAssertNil(m.settings.backupTroubleSince)
        XCTAssertEqual(saved.lastBackupNotes, 2, "kept in settings.json")
        XCTAssertNil(saved.backupTrouble)
        XCTAssertEqual(BackupStatus(m.settings).state, .good)
        XCTAssertTrue(BackupStatus(m.settings).words.hasSuffix("Checked: all 2 notes in it can be read."), BackupStatus(m.settings).words)

        // not due again yet: nothing runs; Back Up Now always says what happened
        backUp(m)
        XCTAssertEqual(m.automaticBackups.count, 1)
        backUp(m, force: true)
        XCTAssertEqual(m.automaticBackups.count, 2)
        let name = try XCTUnwrap(m.automaticBackups.first).lastPathComponent
        XCTAssertEqual(m.notice, "The backup was saved as “\(name)” and checked: all 2 notes in it can be read.")
    }

    func testAFailingBackupSaysWhyAndSinceWhenOnceAndAgainAfterALaunchOrWhenForcedAndTheNextGoodOneClearsIt() throws {
        let m = try model(folder: away)
        backUp(m)
        let reason = "The folder for backups, “\(away)”, is on the disk “\(URL(fileURLWithPath: away).deletingLastPathComponent().lastPathComponent)”, which is not plugged in. Plug the disk in, or choose another folder for backups."
        XCTAssertEqual(m.problem, "Automatic backups have stopped. \(reason) My Notes tries again every hour; Settings › Backups shows how it stands.")
        XCTAssertEqual(m.settings.backupTrouble, reason)
        let since = try XCTUnwrap(m.settings.backupTroubleSince)
        XCTAssertNil(m.settings.lastAutoBackup, "still due, so it is tried again every hour")
        XCTAssertTrue(Backup.isDue(m.settings))
        XCTAssertFalse(fm.fileExists(atPath: URL(fileURLWithPath: away).deletingLastPathComponent().path), "nothing made under /Volumes")

        // the hourly tries say nothing more, and since when stays the first failure
        m.problem = nil
        for _ in 0..<3 { backUp(m) }
        XCTAssertNil(m.problem)
        XCTAssertEqual(m.settings.backupTroubleSince, since)
        // Back Up Now always says
        backUp(m, force: true)
        XCTAssertEqual(m.problem, reason)
        XCTAssertEqual(m.settings.backupTroubleSince, since)
        m.problem = nil
        XCTAssertEqual(BackupStatus(m.settings).state, .trouble)

        // the app started again while it lasts: said once more
        XCTAssertTrue(m.leaveEverything())
        let again = try model(folder: away)
        XCTAssertEqual(again.settings.backupTrouble, reason, "kept across launches")
        backUp(again)
        XCTAssertNotNil(again.problem)
        again.problem = nil
        backUp(again)
        XCTAssertNil(again.problem)

        // the disk is back (another folder that works): cleared quietly
        again.settings.backupFolder = backups.path
        backUp(again)
        XCTAssertNil(again.problem)
        XCTAssertNil(again.settings.backupTrouble); XCTAssertNil(again.settings.backupTroubleSince)
        XCTAssertEqual(again.settings.lastBackupNotes, 2)
        XCTAssertEqual(again.automaticBackups.count, 1)
    }

    func testANewBackupThatFailsItsCheckIsSetAsideAndTheGoodOnesStay() throws {
        let m = try model { $0.backupsToKeep = 1 }
        backUp(m, force: true)
        let good = m.automaticBackups
        XCTAssertEqual(good.count, 1)
        let lastGood = m.settings.lastAutoBackup
        m.notice = nil
        m.backupBeforeCheck = { zip in let d = try Data(contentsOf: zip); try d.prefix(d.count / 2).write(to: zip) }
        backUp(m, force: true)
        let aside = try fm.contentsOfDirectory(atPath: m.backupFolder.path).filter { $0.hasPrefix(Backup.asidePrefix) }
        XCTAssertEqual(aside.count, 1, "the bad one is set aside in the folder for backups")
        XCTAssertEqual(m.problem, "The new backup could not be read back: the file is damaged, or was not written to the end. It was set aside in the folder for backups as “\(aside.first ?? "?")”, and the backups made before it were kept.")
        XCTAssertEqual(m.automaticBackups, good, "the good one is not pushed out, and the bad one is not counted")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: trashed.path).filter { $0.hasSuffix(".zip") }.count, 0, "nothing goes to the Trash")
        XCTAssertEqual(m.settings.lastAutoBackup, lastGood, "the last good one is still the one kept")
        XCTAssertEqual(m.settings.backupTrouble, m.problem)
        XCTAssertTrue(BackupStatus(m.settings).words.contains("The new backup could not be read back"))
    }

    func testBackupsInsideTheNotesFolderAreTroubleToo() throws {
        let m = try model()
        m.settings.backupFolder = notes.appendingPathComponent("Backups").path
        backUp(m)
        XCTAssertEqual(m.problem.map { $0.hasPrefix("Automatic backups have stopped. Backups can't go inside the notes folder") }, true)
        XCTAssertNotNil(m.settings.backupTrouble)
        m.problem = nil
        backUp(m)
        XCTAssertNil(m.problem, "said once")
    }

    func testNothingRunsWhileTheNotesFolderIsMissing() throws {
        let m = try model()
        XCTAssertTrue(m.leaveEverything())
        try fm.moveItem(at: notes, to: base.appendingPathComponent("Moved"))
        let gone = try model()
        XCTAssertNotNil(gone.missingFolder)
        backUp(gone)
        XCTAssertNil(gone.problem)
        XCTAssertNil(gone.settings.backupTrouble, "a missing notes folder is not trouble with backups")
        XCTAssertFalse(fm.fileExists(atPath: backups.path))
        backUp(gone, force: true)
        XCTAssertEqual(gone.problem, AppModel.nothingToBackUp)
        XCTAssertFalse(fm.fileExists(atPath: backups.path))
        XCTAssertNil(gone.settings.lastAutoBackup)
    }

    func testTheStatusWordsForEveryState() throws {
        let made = Date(timeIntervalSinceReferenceDate: 800_000_000), failed = Date(timeIntervalSinceReferenceDate: 800_086_400)
        let spell: (Date) -> String = { $0 == made ? "3 Dec 2026 at 09:12" : $0 == failed ? "today at 08:00" : "?" }
        var s = AppSettings()
        XCTAssertEqual(BackupStatus(s, spell: spell), BackupStatus(state: .off, words: "Automatic backups are off."))
        s.autoBackup = true
        XCTAssertEqual(BackupStatus(s, spell: spell), BackupStatus(state: .noneYet, words: "No backup has been made yet."))
        s.lastAutoBackup = made
        XCTAssertEqual(BackupStatus(s, spell: spell), BackupStatus(state: .good, words: "Last backup: 3 Dec 2026 at 09:12."), "made before backups were checked")
        for (n, words) in [(0, "it can be read, and it holds no notes"), (1, "the note in it can be read"), (412, "all 412 notes in it can be read")] {
            s.lastBackupNotes = n
            XCTAssertEqual(BackupStatus(s, spell: spell), BackupStatus(state: .good, words: "Last backup: 3 Dec 2026 at 09:12. Checked: \(words)."))
        }
        s.backupTrouble = "The disk is away."; s.backupTroubleSince = failed
        XCTAssertEqual(BackupStatus(s, spell: spell), BackupStatus(state: .trouble, words: "Backups have stopped. The last good one was made 3 Dec 2026 at 09:12. Every try since today at 08:00 has failed. The disk is away. My Notes tries again every hour, and when you press Back Up Now."))
        s.backupTroubleSince = nil
        XCTAssertEqual(BackupStatus(s, spell: spell).words, "Backups have stopped. The last good one was made 3 Dec 2026 at 09:12. The disk is away. My Notes tries again every hour, and when you press Back Up Now.")
        s.lastAutoBackup = nil; s.backupTroubleSince = failed
        XCTAssertEqual(BackupStatus(s, spell: spell).words, "Backups are not working. Every try since today at 08:00 has failed, and no backup has been made yet. The disk is away. My Notes tries again every hour, and when you press Back Up Now.")
        s.autoBackup = false
        XCTAssertEqual(BackupStatus(s, spell: spell).state, .off, "off says off, whatever happened before")

        // the pane's own way of writing dates: relative days, in the middle of a sentence
        let now = Date()
        s = AppSettings(); s.autoBackup = true; s.lastAutoBackup = now; s.lastBackupNotes = 412
        let words = BackupStatus(s).words
        XCTAssertEqual(words, "Last backup: \(BackupStatus.spell(now)). Checked: all 412 notes in it can be read.")
        if Locale.current.language.languageCode == .english { XCTAssertTrue(words.hasPrefix("Last backup: today"), words) }
    }

    func testTheMessageAfterABackupMadeByHand() throws {
        let m = try model { $0.autoBackup = false }
        let dest = base.appendingPathComponent("Chosen/My Notes backup.zip")
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        m.backUp(m.store.root, to: dest)
        let until = Date().addingTimeInterval(20)
        while m.busy != nil && Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertNil(m.problem)
        XCTAssertEqual(m.notice, "The backup was saved as “My Notes backup.zip” and checked: all 2 notes in it can be read.")

        // one note
        let one = base.appendingPathComponent("Chosen/one.zip")
        m.notice = nil
        m.backUp(try XCTUnwrap(m.library.all.first { $0.kind == .note }).url, to: one)
        while m.busy != nil && Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertEqual(m.notice, "The backup was saved as “one.zip” and checked: the note in it can be read.")

        // a backup that does not read back: left where it was put, and said so
        let d = try Data(contentsOf: dest); try d.prefix(d.count - 30).write(to: dest)
        let said = AppModel.backupWords(saved: dest.lastPathComponent, checked: Result { try Backup.check(dest, against: m.store.root) })
        XCTAssertNil(said.notice)
        XCTAssertEqual(said.problem, "The backup was saved as “My Notes backup.zip”, but it could not be read back: the file is damaged, or was not written to the end. Try again, or save it somewhere else.")
        XCTAssertTrue(fm.fileExists(atPath: dest.path))
    }
}
