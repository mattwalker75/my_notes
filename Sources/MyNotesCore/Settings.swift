// The app's own folder (settings, the automatic backups unless another folder is chosen) and the settings file.
// The notes themselves are NOT in here: they are in the notes folder the person chooses in Settings.
import Foundation

public enum Home {
    public static let environmentKey = "MYNOTES_HOME"
    public static let folderName = "My Notes"

    /// True inside a test run: the real folders are then never used.
    public static var isTesting: Bool {
        NSClassFromString("XCTestCase") != nil || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private static let testFolder: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-tests-\(ProcessInfo.processInfo.processIdentifier)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// `$MYNOTES_HOME` when set, a temporary folder inside a test run, otherwise ~/Library/Application Support/My Notes.
    public static func folder(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let raw = environment[environmentKey]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty {
            return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath, isDirectory: true)
        }
        if isTesting { return testFolder }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent(folderName, isDirectory: true)
    }

    /// Where notes go until the person chooses another folder: "My Notes" in the home folder (inside the app's own
    /// folder when that was moved with `$MYNOTES_HOME`, or in a test run).
    public static func defaultNotesFolder(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if isTesting || !(environment[environmentKey] ?? "").isEmpty { return folder(environment: environment).appendingPathComponent("Notes", isDirectory: true) }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("My Notes", isDirectory: true)
    }
}

public enum Look: String, Codable, CaseIterable, Sendable { case system, light, dark }

public enum BackupEvery: String, Codable, CaseIterable, Sendable {
    case day, week, month
    public var seconds: TimeInterval {
        switch self { case .day: return 86_400; case .week: return 7 * 86_400; case .month: return 30 * 86_400 }
    }
    public var label: String {
        switch self { case .day: return "Every day"; case .week: return "Every week"; case .month: return "Every month" }
    }
}

/// The keys that open the Quick Note window from any app (Settings › General). One fixed list: each is a key with
/// three modifier keys, so it does not get in the way of what other apps use.
public enum QuickNoteShortcut: String, Codable, CaseIterable, Sendable {
    case off
    case controlOptionCommandN
    case controlOptionCommandQ
    case controlOptionCommandSpace
    case shiftOptionCommandN

    /// As the Mac writes keys in its menus.
    public var label: String {
        switch self {
        case .off: return "Off"
        case .controlOptionCommandN: return "⌃⌥⌘N"
        case .controlOptionCommandQ: return "⌃⌥⌘Q"
        case .controlOptionCommandSpace: return "⌃⌥⌘Space"
        case .shiftOptionCommandN: return "⇧⌥⌘N"
        }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    /// Where the notes are kept; nil = `Home.defaultNotesFolder()`.
    public var notesFolder: String?
    /// The notes folder the app last really used (found there, or made). When `notesFolder` is this folder and it
    /// is not there at launch (a disk not plugged in, a folder moved in the Finder), the window says so and makes
    /// nothing in its place. nil in a settings file from before Dec 15 2026: the folder there now becomes the known one.
    public var knownNotesFolder: String?
    public var look = Look.system
    /// The colour theme's name (Themes.swift in the app); "standard" = the Mac's own colours, light or dark as `look` says.
    public var theme = "standard"
    /// The accent colour's name (Themes.swift in the app).
    public var accent = "yellow"
    /// Tabs and directories that still hold something can be deleted (for removing a lot at once). Off by default.
    public var allowDeletingWithData = false
    /// How many earlier copies of each note are kept.
    public var versionsToKeep = 20
    /// The note is shown as a page on a desk instead of filling the window.
    public var paperView = false
    /// New notes draw their pictures inside the note.
    public var showPicturesInNewNotes = true
    /// The typeface and size text has until another is chosen ("" = the Mac's own typeface).
    public var standardFace = ""
    public var standardSize = 15.0
    /// A faint "End of note" line is drawn under the last line of a note, so blank lines at the end can be seen.
    public var showEndOfNote = true
    /// How large notes are drawn, in percent (100 = actual size). Only the view changes, never the notes.
    public var noteZoom = 100

    /// A small item by the clock in the menu bar: search, recent notes, new note. Off to begin with.
    public var menuBarItem = false

    /// The tab quick notes go in, by its id (so renaming it changes nothing); nil, or a tab that is gone = the tab
    /// named "Quick Notes", made when needed.
    public var quickNoteTab: String?
    /// The keys that open the Quick Note window from any app.
    public var quickNoteShortcut = QuickNoteShortcut.controlOptionCommandN

    public var autoBackup = false
    public var backupEvery = BackupEvery.day
    public var backupsToKeep = 10
    /// Where automatic backups go; nil = "Backups" in the app's own folder.
    public var backupFolder: String?
    /// When the last automatic backup that passed its check was made (before Dec 2026: the last one made).
    public var lastAutoBackup: Date?
    /// How many notes the check of that backup read back; nil for one made before backups were checked.
    public var lastBackupNotes: Int?
    /// Why the last automatic backup did not work, in plain words; nil once one works again.
    public var backupTrouble: String?
    /// When automatic backups started failing (the first try that failed since the last good one).
    public var backupTroubleSince: Date?

    /// What the window was showing, so it opens the same way.
    public var expanded: [String] = []
    public var lastTab: String?
    public var lastNote: String?
    /// How wide the folder tree is, in points, and whether it is closed (the grip on the line beside it, or
    /// View › Hide Folders), so the note can have the whole window.
    public var foldersWidth = 260.0
    public var foldersHidden = false
    /// A directory shows a small dot for each colour code used by a note inside it.
    public var directoryColors = true

    public static let foldersWidthRange = 200.0...420.0
    public static let zoomRange = 50...300
    public static let zoomStep = 10
    public static let versionsRange = 0...1000
    public static let backupsRange = 1...500

    public init() {}

    // a settings file from an older or newer copy of the app still loads: every key is optional
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        notesFolder = try? c.decodeIfPresent(String.self, forKey: .notesFolder)
        knownNotesFolder = try? c.decodeIfPresent(String.self, forKey: .knownNotesFolder)
        look = (try? c.decodeIfPresent(Look.self, forKey: .look)) ?? d.look
        theme = (try? c.decodeIfPresent(String.self, forKey: .theme)) ?? d.theme
        accent = (try? c.decodeIfPresent(String.self, forKey: .accent)) ?? d.accent
        allowDeletingWithData = (try? c.decodeIfPresent(Bool.self, forKey: .allowDeletingWithData)) ?? d.allowDeletingWithData
        versionsToKeep = AppSettings.clamp((try? c.decodeIfPresent(Int.self, forKey: .versionsToKeep)) ?? d.versionsToKeep, AppSettings.versionsRange)
        paperView = (try? c.decodeIfPresent(Bool.self, forKey: .paperView)) ?? d.paperView
        showPicturesInNewNotes = (try? c.decodeIfPresent(Bool.self, forKey: .showPicturesInNewNotes)) ?? d.showPicturesInNewNotes
        standardFace = (try? c.decodeIfPresent(String.self, forKey: .standardFace)) ?? d.standardFace
        standardSize = min(max((try? c.decodeIfPresent(Double.self, forKey: .standardSize)) ?? d.standardSize, 9), 48)
        showEndOfNote = (try? c.decodeIfPresent(Bool.self, forKey: .showEndOfNote)) ?? d.showEndOfNote
        noteZoom = AppSettings.clamp((try? c.decodeIfPresent(Int.self, forKey: .noteZoom)) ?? d.noteZoom, AppSettings.zoomRange)
        menuBarItem = (try? c.decodeIfPresent(Bool.self, forKey: .menuBarItem)) ?? d.menuBarItem
        quickNoteTab = try? c.decodeIfPresent(String.self, forKey: .quickNoteTab)
        quickNoteShortcut = (try? c.decodeIfPresent(QuickNoteShortcut.self, forKey: .quickNoteShortcut)) ?? d.quickNoteShortcut
        autoBackup = (try? c.decodeIfPresent(Bool.self, forKey: .autoBackup)) ?? d.autoBackup
        backupEvery = (try? c.decodeIfPresent(BackupEvery.self, forKey: .backupEvery)) ?? d.backupEvery
        backupsToKeep = AppSettings.clamp((try? c.decodeIfPresent(Int.self, forKey: .backupsToKeep)) ?? d.backupsToKeep, AppSettings.backupsRange)
        backupFolder = try? c.decodeIfPresent(String.self, forKey: .backupFolder)
        lastAutoBackup = try? c.decodeIfPresent(Date.self, forKey: .lastAutoBackup)
        lastBackupNotes = try? c.decodeIfPresent(Int.self, forKey: .lastBackupNotes)
        backupTrouble = try? c.decodeIfPresent(String.self, forKey: .backupTrouble)
        backupTroubleSince = try? c.decodeIfPresent(Date.self, forKey: .backupTroubleSince)
        expanded = (try? c.decodeIfPresent([String].self, forKey: .expanded)) ?? []
        lastTab = try? c.decodeIfPresent(String.self, forKey: .lastTab)
        lastNote = try? c.decodeIfPresent(String.self, forKey: .lastNote)
        foldersWidth = min(max((try? c.decodeIfPresent(Double.self, forKey: .foldersWidth)) ?? d.foldersWidth, AppSettings.foldersWidthRange.lowerBound), AppSettings.foldersWidthRange.upperBound)
        foldersHidden = (try? c.decodeIfPresent(Bool.self, forKey: .foldersHidden)) ?? d.foldersHidden
        directoryColors = (try? c.decodeIfPresent(Bool.self, forKey: .directoryColors)) ?? d.directoryColors
    }

    static func clamp(_ v: Int, _ r: ClosedRange<Int>) -> Int { min(max(v, r.lowerBound), r.upperBound) }

    public func notesURL(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let p = notesFolder, !p.isEmpty { return URL(fileURLWithPath: (p as NSString).expandingTildeInPath, isDirectory: true) }
        return Home.defaultNotesFolder(environment: environment)
    }

    public func backupURL(home: URL) -> URL {
        if let p = backupFolder, !p.isEmpty { return URL(fileURLWithPath: (p as NSString).expandingTildeInPath, isDirectory: true) }
        return home.appendingPathComponent("Backups", isDirectory: true)
    }
}

public enum Paths {
    /// True when `child` is `parent` itself or somewhere inside it (spelled the same way first; see Store's note on paths).
    public static func isInside(_ child: URL, _ parent: URL) -> Bool {
        let c = spelled(child), p = spelled(parent)
        return c.count >= p.count && Array(c.prefix(p.count)) == p
    }

    /// True when both are the same folder (spelled the same way first).
    public static func same(_ a: URL, _ b: URL) -> Bool { spelled(a) == spelled(b) }

    /// A path's parts in one spelling whether or not the folder exists yet: the Mac writes /tmp, /var and /etc with
    /// or without "/private" in front depending on that.
    static func spelled(_ url: URL) -> [String] {
        var parts = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        if parts.count >= 3, parts[1] == "private", ["tmp", "var", "etc"].contains(parts[2]) { parts.remove(at: 1) }
        return parts
    }
}

/// settings.json in the app's own folder.
public struct SettingsStore: Sendable {
    public let home: URL
    public init(home: URL = Home.folder()) { self.home = home }
    public var file: URL { home.appendingPathComponent("settings.json") }

    public func load() -> AppSettings {
        guard let data = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return s
    }

    public func save(_ s: AppSettings) throws {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try e.encode(s).write(to: file, options: .atomic)
    }
}
