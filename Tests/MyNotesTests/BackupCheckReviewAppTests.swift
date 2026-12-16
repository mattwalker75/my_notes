// Backups that are checked, from the review of the first build, as the app runs them: choosing another folder for
// backups while they are failing tries that folder at once.
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class BackupCheckReviewAppTests: XCTestCase {
    private var base: URL!
    private var home: URL { base.appendingPathComponent("Home") }
    private var notes: URL { base.appendingPathComponent("Notes") }
    private var backups: URL { base.appendingPathComponent("Backups") }
    private let away = "/Volumes/Not plugged in \(UUID().uuidString.prefix(8))/My Notes backups"
    private let fm = FileManager.default

    override func setUp() async throws {
        base = fm.temporaryDirectory.appendingPathComponent("mynotes-backupreview-\(UUID().uuidString)")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let base { try? fm.removeItem(at: base) }
    }

    private func model(folder: String) throws -> AppModel {
        var s = AppSettings()
        s.notesFolder = notes.path; s.autoBackup = true; s.backupFolder = folder
        try SettingsStore(home: home).save(s)
        let m = AppModel(home: home)
        m.confirm = { _, _, _ in true }
        if let tab = m.currentTab?.id { m.createNote("Shopping", in: tab); m.saveEverything() }
        return m
    }

    private func wait(_ m: AppModel) {
        let until = Date().addingTimeInterval(20)
        while m.backingUp && Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertFalse(m.backingUp)
    }

    func testAnotherFolderChosenWhileBackupsAreFailingIsTriedAtOnce() throws {
        let m = try model(folder: away)
        m.runAutomaticBackupIfDue(); wait(m)
        XCTAssertEqual(BackupStatus(m.settings).state, .trouble)
        XCTAssertTrue(BackupStatus(m.settings).words.contains(away))
        m.problem = nil

        // another folder that is also no good: Settings says why about that one, not the one left
        let locked = base.appendingPathComponent("Locked")
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        m.useBackupFolder(locked); wait(m)
        XCTAssertEqual(m.settings.backupFolder, locked.path)
        XCTAssertEqual(BackupStatus(m.settings).state, .trouble)
        XCTAssertFalse(BackupStatus(m.settings).words.contains(away), BackupStatus(m.settings).words)
        XCTAssertTrue(BackupStatus(m.settings).words.contains(locked.path), BackupStatus(m.settings).words)

        // a folder that works: the trouble is gone at once, quietly
        m.useBackupFolder(backups); wait(m)
        XCTAssertEqual(BackupStatus(m.settings).state, .good, BackupStatus(m.settings).words)
        XCTAssertNil(m.problem)
        XCTAssertEqual(m.automaticBackups.count, 1)

        // with no trouble, choosing a folder makes no backup by itself
        let other = base.appendingPathComponent("Other")
        m.useBackupFolder(other); wait(m)
        XCTAssertFalse(fm.fileExists(atPath: other.path))
        // and one inside the notes folder is still refused
        m.useBackupFolder(notes.appendingPathComponent("Backups"))
        XCTAssertEqual(m.settings.backupFolder, other.path)
        XCTAssertEqual(m.problem.map { $0.hasPrefix("Backups can't go inside the notes folder") }, true)
    }
}
