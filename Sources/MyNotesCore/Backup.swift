// Backup and restore. A backup is an ordinary .zip of the notes folder (or of one tab, directory or note in it) with
// the same folders inside as on disk, so it can also be opened by hand. A small `_backup.yaml` at the top says what
// the backup holds.
//
// Restoring never replaces anything:
//   • "where it was" puts back only what is missing (a note that is still there is left exactly as it is);
//   • "as a copy" brings the backup in beside what is there, under a name with an ending such as "_restore",
//     optionally inside another tab or directory.
import Foundation

public struct BackupInfo: Equatable, Sendable {
    /// What was backed up, as a path inside the notes folder ("" = everything).
    public var scope: String
    public var made: Date?
    /// The exact title of the item backed up (empty for everything).
    public var title: String
    public var notes: Int

    public var isEverything: Bool { scope.isEmpty }
}

public enum RestoreMode: Equatable, Sendable {
    /// Back where it was; only what is missing is put back.
    case whereItWas
    /// Beside what is there, the name ending with `ending`. `into` = a tab or directory to put it in instead of
    /// where it was (only for a backup of a directory or a note).
    case copy(ending: String, into: URL?)
}

public struct RestoreResult: Equatable, Sendable {
    public var notesRestored = 0
    public var notesLeftAlone = 0
    /// The folders made by a copy restore.
    public var made: [URL] = []
}

public enum BackupError: LocalizedError {
    case tool(String)
    case notABackup
    case nothingToBackUp

    public var errorDescription: String? {
        switch self {
        case .tool(let s): return s
        case .notABackup: return "This file isn't a backup made by My Notes, so nothing was restored."
        case .nothingToBackUp: return "There is nothing there to back up."
        }
    }
}

public enum Backup {
    static let manifest = "_backup.yaml"
    private static let fm = FileManager.default

    static let nameStamp: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HHmm"; return f
    }()
    public static let autoPrefix = "My Notes automatic backup "

    /// "My Notes backup 2026-12-07 0942.zip" / "My Notes backup — project 1 2026-12-07 0942.zip".
    public static func suggestedName(title: String?, now: Date = Date()) -> String {
        let what = title.map { " — " + Naming.base($0).replacingOccurrences(of: "_", with: " ") } ?? ""
        return "My Notes backup\(what) \(nameStamp.string(from: now)).zip"
    }

    @discardableResult
    static func run(_ tool: String, _ args: [String], in dir: URL? = nil) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        if let dir { p.currentDirectoryURL = dir }
        let out = Pipe(), err = Pipe(); p.standardOutput = out; p.standardError = err
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let msg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw BackupError.tool(msg.isEmpty ? "The backup tool stopped with an error (\(p.terminationStatus))." : msg)
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    // MARK: - making

    /// Writes a backup of `item` (the notes folder itself, or a tab, directory or note in it) to `zip`.
    public static func make(of item: URL, root: URL, to zip: URL, now: Date = Date()) throws {
        let rootPath = root.standardizedFileURL.path, itemPath = item.standardizedFileURL.path
        guard itemPath == rootPath || itemPath.hasPrefix(rootPath + "/"), fm.fileExists(atPath: itemPath) else { throw BackupError.nothingToBackUp }
        let scope = itemPath == rootPath ? "" : String(itemPath.dropFirst(rootPath.count + 1))
        let store = NotesStore(root: root)
        let lib = store.load()
        let node = lib.all.first { $0.url.standardizedFileURL.path == itemPath }
        var y = YamlDoc()
        y["made_by"] = .string("\(AppVersion.name) \(AppVersion.version)")
        y["made"] = .string(NoteFile.stamp.string(from: now))
        y["scope"] = .string(scope)
        y["title"] = .string(node?.title ?? "")
        y["notes"] = .string(String(scope.isEmpty ? lib.tabs.reduce(0) { $0 + $1.noteCount } : (node?.noteCount ?? 0)))

        let work = fm.temporaryDirectory.appendingPathComponent("mynotes-backup-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let tmpZip = work.appendingPathComponent("backup.zip")
        let manifestFile = work.appendingPathComponent(manifest)
        try Data(y.text.utf8).write(to: manifestFile)

        // the folders go in with their paths inside the notes folder; -y keeps links as links
        var args = ["-r", "-q", "-y", tmpZip.path]
        // "./" in front: a folder whose name starts with "-" must not be read by zip as one of its options
        if scope.isEmpty { args.append(".") } else {
            args.append("./" + scope)
            // the settings files of the folders above it, so their exact titles come back too
            var parts = scope.split(separator: "/").map(String.init); parts.removeLast()
            var path = ""
            for part in parts {
                path += (path.isEmpty ? "" : "/") + part
                for f in [Naming.tabFile, Naming.directoryFile] where fm.fileExists(atPath: root.appendingPathComponent(path).appendingPathComponent(f).path) {
                    args.append("./" + path + "/" + f)
                }
            }
            // and the notes folder's own file, so the colour codes its notes are marked with come back too
            if fm.fileExists(atPath: root.appendingPathComponent(Naming.rootFile).path) { args.append("./" + Naming.rootFile) }
        }
        args += ["-x", "*.DS_Store"]
        try run("/usr/bin/zip", args, in: root)
        try run("/usr/bin/zip", ["-q", "-j", tmpZip.path, manifestFile.path])
        try fm.createDirectory(at: zip.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: zip.path) { try fm.removeItem(at: zip) }
        try fm.moveItem(at: tmpZip, to: zip)
    }

    // MARK: - reading

    /// What a backup holds; throws when the file isn't one of ours.
    public static func info(_ zip: URL) throws -> BackupInfo {
        guard let text = try? run("/usr/bin/unzip", ["-p", zip.path, manifest]), !text.isEmpty else { throw BackupError.notABackup }
        let y = YamlDoc.parse(text)
        guard let scope = y.string("scope"), y.string("made_by") != nil else { throw BackupError.notABackup }
        guard !scope.split(separator: "/").contains(".."), !scope.hasPrefix("/") else { throw BackupError.notABackup }
        return BackupInfo(scope: scope, made: y.string("made").flatMap(NoteFile.stamp.date), title: y.string("title") ?? "",
                          notes: y.string("notes").flatMap(Int.init) ?? 0)
    }

    // MARK: - restoring

    public static func restore(_ zip: URL, into root: URL, mode: RestoreMode) throws -> RestoreResult {
        let info = try info(zip)
        let work = fm.temporaryDirectory.appendingPathComponent("mynotes-restore-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
        try? fm.removeItem(at: work.appendingPathComponent(manifest))
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var result = RestoreResult()
        let store = NotesStore(root: root)
        // the colour codes the backup's notes are marked with: the ones this notes folder doesn't have are added
        // at the end (a name it has keeps the colour it has here)
        let packed = NotesStore(root: work)
        packed.writesIDs = false
        let marked = Set(packed.load().all.compactMap { $0.colorCode.map(ColorCode.key) })
        let codes = packed.colorCodes().filter { marked.contains($0.key) }
        defer { if !codes.isEmpty { try? store.addMissingColorCodes(codes) } }

        switch mode {
        case .whereItWas:
            try merge(work, into: root, store: store, result: &result)

        case .copy(let rawEnding, let into):
            let ending = Naming.base(rawEnding.isEmpty ? "restore" : rawEnding)
            if info.isEverything {
                // every tab comes in as a new tab
                for name in (try fm.contentsOfDirectory(atPath: work.path)).sorted() where isFolder(work.appendingPathComponent(name)) {
                    result.made.append(try bringIn(work.appendingPathComponent(name), to: root, ending: ending, suffix: Naming.tabSuffix, store: store, result: &result))
                }
            } else {
                let source = work.appendingPathComponent(info.scope)
                guard isFolder(source) else { throw BackupError.notABackup }
                let parts = info.scope.split(separator: "/").map(String.init)
                if parts.count == 1 {
                    result.made.append(try bringIn(source, to: root, ending: ending, suffix: Naming.tabSuffix, store: store, result: &result))
                } else {
                    let isNote = store.isNote(source)
                    var parent = into
                    if parent == nil {
                        // where it was: the folders above it are made again when they are gone
                        var above = work, dest = root
                        for part in parts.dropLast() {
                            above.appendPathComponent(part); dest.appendPathComponent(part)
                            if !fm.fileExists(atPath: dest.path) {
                                try fm.createDirectory(at: dest, withIntermediateDirectories: true)
                                for f in [Naming.tabFile, Naming.directoryFile] where fm.fileExists(atPath: above.appendingPathComponent(f).path) {
                                    try? fm.copyItem(at: above.appendingPathComponent(f), to: dest.appendingPathComponent(f))
                                }
                            }
                        }
                        parent = dest
                    }
                    result.made.append(try bringIn(source, to: parent!, ending: ending, suffix: isNote ? Naming.noteSuffix : "", store: store, result: &result))
                }
            }
        }
        return result
    }

    private static func isFolder(_ url: URL) -> Bool {
        var d: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &d) && d.boolValue
    }

    /// Puts back what is missing: folders are walked together; a note or file that is already there is left alone.
    private static func merge(_ from: URL, into dest: URL, store: NotesStore, result: inout RestoreResult) throws {
        for name in (try fm.contentsOfDirectory(atPath: from.path)).sorted() {
            let src = from.appendingPathComponent(name), dst = dest.appendingPathComponent(name)
            if !fm.fileExists(atPath: dst.path) {
                if isFolder(src) { result.notesRestored += countNotes(src, store: store) }
                try fm.moveItem(at: src, to: dst)
            } else if isFolder(src) && isFolder(dst) {
                if store.isNote(dst) || store.isNote(src) { result.notesLeftAlone += max(1, countNotes(src, store: store)) }
                else { try merge(src, into: dst, store: store, result: &result) }
            }
        }
    }

    private static func countNotes(_ folder: URL, store: NotesStore) -> Int {
        if store.isNote(folder) { return 1 }
        return ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).reduce(0) { n, name in
            let u = folder.appendingPathComponent(name)
            return n + (isFolder(u) ? countNotes(u, store: store) : 0)
        }
    }

    /// Moves `source` into `parent` under its own name plus the ending; its title gets the ending too, and every
    /// item in it gets a new id (so the copy and the original are never taken for each other).
    private static func bringIn(_ source: URL, to parent: URL, ending: String, suffix: String, store: NotesStore, result: inout RestoreResult) throws -> URL {
        let oldName = source.lastPathComponent
        let stem = Naming.title(fromFolder: oldName, suffix: suffix).replacingOccurrences(of: " ", with: "_")
        let name = Naming.unique(stem + "_" + ending, suffix: suffix, in: parent)
        let dest = parent.appendingPathComponent(name, isDirectory: true)
        result.notesRestored += countNotes(source, store: store)
        try fm.moveItem(at: source, to: dest)
        freshIDs(dest, store: store)
        // the title says it is the restored one
        let file = store.isNote(dest) ? Naming.noteFile : (suffix == Naming.tabSuffix ? Naming.tabFile : Naming.directoryFile)
        var y = store.readYaml(dest.appendingPathComponent(file))
        let title = y.string("title").flatMap { $0.isEmpty ? nil : $0 } ?? Naming.title(fromFolder: oldName, suffix: suffix)
        var newTitle = title + " " + ending.replacingOccurrences(of: "_", with: " ")
        if suffix == Naming.tabSuffix {
            // tabs need names of their own: a second copy of the same tab is "… restore 2"
            let base = newTitle; var n = 2
            while store.tabNamed(newTitle, except: dest) != nil { newTitle = "\(base) \(n)"; n += 1 }
        } else {
            // and so do directories and notes in one place
            let kind: NodeKind = store.isNote(dest) ? .note : .directory
            let base = newTitle; var n = 2
            while store.sibling(named: newTitle, kind: kind, in: parent, except: dest) != nil { newTitle = "\(base) \(n)"; n += 1 }
        }
        y["title"] = .string(newTitle)
        if y.string("id") == nil { y["id"] = .string(UUID().uuidString) }
        try? store.write(y, to: dest.appendingPathComponent(file))
        return dest
    }

    private static func freshIDs(_ folder: URL, store: NotesStore) {
        for f in [Naming.noteFile, Naming.tabFile, Naming.directoryFile] {
            let file = folder.appendingPathComponent(f)
            guard fm.fileExists(atPath: file.path) else { continue }
            var y = store.readYaml(file); y["id"] = .string(UUID().uuidString)
            try? store.write(y, to: file)
        }
        guard !store.isNote(folder) else { return }
        for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where !name.hasPrefix(".") {
            let u = folder.appendingPathComponent(name)
            if isFolder(u) { freshIDs(u, store: store) }
        }
    }

    // MARK: - automatic backups

    public static func isDue(_ s: AppSettings, now: Date = Date()) -> Bool {
        guard s.autoBackup else { return false }
        guard let last = s.lastAutoBackup else { return true }
        return now.timeIntervalSince(last) >= s.backupEvery.seconds || last > now
    }

    /// The automatic backups in `folder`, newest first.
    public static func automatic(in folder: URL) -> [URL] {
        ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix(autoPrefix) && $0.hasSuffix(".zip") }.sorted(by: >)
            .map { folder.appendingPathComponent($0) }
    }

    /// Writes an automatic backup of everything into `folder` and removes the oldest beyond `keep`. Returns the file.
    @discardableResult
    public static func runAutomatic(root: URL, folder: URL, keep: Int, now: Date = Date()) throws -> URL {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HHmmss"
        let zip = folder.appendingPathComponent(autoPrefix + f.string(from: now) + ".zip")
        try make(of: root, root: root, to: zip, now: now)
        for old in automatic(in: folder).dropFirst(max(1, keep)) { try? fm.removeItem(at: old) }
        return zip
    }
}
