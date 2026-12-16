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

/// What the check of a backup found (`Backup.check`).
public struct BackupCheck: Equatable, Sendable {
    /// The notes read back from it.
    public var notes: Int
    /// How many notes its `_backup.yaml` says it holds (counted while it was being made).
    public var expected: Int
    /// The files taken out of it to read them, as paths inside it: only the small settings and note files, never
    /// attached files or earlier versions.
    public var taken: [String]
}

/// An automatic backup that was made and checked (`Backup.runAutomatic`).
public struct AutomaticBackup: Equatable, Sendable {
    public var file: URL
    /// The notes its check read back.
    public var notes: Int
}

public enum BackupError: LocalizedError {
    case tool(String)
    case notABackup
    case nothingToBackUp
    /// The backup could not be read back; the words end the sentence "The backup could not be read back: …".
    case unreadable(String)
    /// An automatic backup made by this run could not be read back (the words are those of `unreadable`). It was
    /// set aside in the folder for backups under the name given; nil: it could not be kept there and was removed.
    case failedCheck(String, leftAs: String?)
    /// The folder for automatic backups is on a disk that is not plugged in.
    case diskMissing(disk: String, folder: String)
    /// The folder for automatic backups is not there and could not be made.
    case folderNotThere(String)
    /// The disk that holds the folder for backups is full.
    case noRoom(String)
    /// My Notes may not write in the folder for backups.
    case notAllowed(String)

    public var errorDescription: String? {
        switch self {
        case .tool(let s): return s
        case .notABackup: return "This file isn't a backup made by My Notes, so nothing was restored."
        case .nothingToBackUp: return "There is nothing there to back up."
        case .unreadable(let what): return "The backup could not be read back: \(what)."
        case .failedCheck(let what, let name):
            guard let name else { return "The new backup could not be read back: \(what). It was removed, and the backups made before it were kept." }
            return "The new backup could not be read back: \(what). It was set aside in the folder for backups as “\(name)”, and the backups made before it were kept."
        case .diskMissing(let disk, let folder): return "The folder for backups, “\(folder)”, is on the disk “\(disk)”, which is not plugged in. Plug the disk in, or choose another folder for backups."
        case .folderNotThere(let folder): return "The folder for backups, “\(folder)”, is not there and could not be made. Choose another folder for backups."
        case .noRoom(let folder): return "There is not enough room on the disk to make the backup (the folder for backups is “\(folder)”). Make some room, or choose another folder for backups."
        case .notAllowed(let folder): return "My Notes is not allowed to write in the folder for backups, “\(folder)”. Choose another folder for backups."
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
        let r = try call(tool, args, in: dir)
        guard r.status == 0 else {
            let msg = r.err.trimmingCharacters(in: .whitespacesAndNewlines)
            throw BackupError.tool(msg.isEmpty ? "The backup tool stopped with an error (\(r.status))." : msg)
        }
        return r.out
    }

    /// Runs a tool and gives back how it ended and what it said, whatever that was.
    static func call(_ tool: String, _ args: [String], in dir: URL? = nil) throws -> (status: Int32, out: String, err: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        if let dir { p.currentDirectoryURL = dir }
        let out = Pipe(), err = Pipe(); p.standardOutput = out; p.standardError = err
        try p.run()
        // (both pipes are read at once: a tool that fills one while the other is waited on would never end)
        final class Box: @unchecked Sendable { var data = Data() }
        let errBox = Box(), group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async { errBox.data = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self), String(decoding: errBox.data, as: UTF8.self))
    }

    // MARK: - making

    /// Writes a backup of `item` (the notes folder itself, or a tab, directory or note in it) to `zip`.
    public static func make(of item: URL, root: URL, to zip: URL, now: Date = Date()) throws {
        let rootPath = root.standardizedFileURL.path, itemPath = item.standardizedFileURL.path
        guard itemPath == rootPath || itemPath.hasPrefix(rootPath + "/"), fm.fileExists(atPath: itemPath) else { throw BackupError.nothingToBackUp }
        let scope = itemPath == rootPath ? "" : String(itemPath.dropFirst(rootPath.count + 1))
        // (only read: making a backup writes nothing into the notes folder, not even the id a folder made by hand lacks)
        let store = NotesStore(root: root)
        store.writesIDs = false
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
        // a file that went while zip was at work (a note moved to the Trash, a file being saved in its place) is
        // no reason to fail: what is there is packed whole. Any other trouble is (a file that can't be read, say).
        let packed = try call("/usr/bin/zip", args, in: root)
        if packed.status != 0 && !(packed.status == 18 && onlyGone(packed.out + "\n" + packed.err)) {
            let msg = packed.err.trimmingCharacters(in: .whitespacesAndNewlines)
            throw BackupError.tool(msg.isEmpty ? "The backup tool stopped with an error (\(packed.status))." : msg)
        }
        try run("/usr/bin/zip", ["-q", "-j", tmpZip.path, manifestFile.path])
        try fm.createDirectory(at: zip.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: zip.path) { try fm.removeItem(at: zip) }
        try fm.moveItem(at: tmpZip, to: zip)
    }

    /// Everything zip said is that a file it had found was gone when it came to pack it.
    static func onlyGone(_ said: String) -> Bool {
        let lines = said.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return !lines.isEmpty && lines.allSatisfy { $0.hasPrefix("zip warning:") && $0.hasSuffix("No such file or directory") }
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

    // MARK: - checking

    /// Opens a backup again and reads it back: the zip's own test for every file in it (attached files too), its
    /// `_backup.yaml`, and every note in it read as a note. Only the small settings and note files are taken out to
    /// read them (into a temporary folder that is removed again), never attached files or earlier versions, so a
    /// notes folder with gigabytes of pictures is checked in moments. Nothing is written anywhere else.
    ///
    /// `root`: the notes folder the backup was made from. A note that does not read in the backup although the zip's
    /// own test passed was packed as it was in the notes folder (a file written by hand in another encoding, say):
    /// not the backup's fault, so it passes; without `root` it is said. `root` also gives a damaged note's title. A count a little different from `_backup.yaml` (a note added or removed while the backup was being
    /// made) passes too; fewer than half of the notes it should hold does not.
    ///
    /// Throws `BackupError.unreadable` with one plain sentence when the backup can't be read back.
    @discardableResult
    public static func check(_ zip: URL, against root: URL? = nil) throws -> BackupCheck {
        // a zip starts with "PK"; anything else is no backup at all
        let head = (try? FileHandle(forReadingFrom: zip)).map { h in defer { try? h.close() }; return (try? h.read(upToCount: 2)) ?? Data() } ?? Data()
        guard head == Data("PK".utf8) else {
            throw BackupError.unreadable(fm.fileExists(atPath: zip.path) ? "it is not a backup made by My Notes" : "the file is not there")
        }
        let test: (status: Int32, out: String, err: String)
        do { test = try call("/usr/bin/unzip", ["-tq", zip.path]) } catch { throw BackupError.unreadable("the tool that reads zip files could not be started (\(error.localizedDescription))") }
        guard test.status == 0 else {
            // a note is named by its title, as the notes folder has it (else as its folder's name says it)
            throw BackupError.unreadable(damage(in: test.out + "\n" + test.err, title: { folder in
                guard let root, let text = try? String(contentsOf: root.appendingPathComponent(folder).appendingPathComponent(Naming.noteFile), encoding: .utf8) else { return nil }
                return YamlDoc.parse(text).string("title")
            }))
        }
        let info: BackupInfo
        do { info = try self.info(zip) } catch { throw BackupError.unreadable("the small file in it that says what it holds (\(manifest)) is missing or damaged") }

        let work = fm.temporaryDirectory.appendingPathComponent("mynotes-check-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        // only the small files, by their names (the patterns are unzip's own: "*" also matches "/"); the names of
        // the notes never go on the command line, so no name can be taken for an option or a pattern
        let wanted = [manifest, Naming.rootFile, "*/" + Naming.tabFile, "*/" + Naming.directoryFile, "*/" + Naming.noteFile]
        // (a note's own attached files and versions; a directory may itself be called "attachments")
        let left = ["*" + Naming.noteSuffix + "/" + Naming.attachments + "/*", "*" + Naming.noteSuffix + "/" + Naming.versions + "/*"]
        let out = try call("/usr/bin/unzip", ["-qq", "-o", zip.path] + wanted + ["-x"] + left + ["-d", work.path])
        // 11 = a pattern matched nothing (a backup of one note has no _directory.yaml, say)
        guard out.status == 0 || out.status == 11 else {
            let words = (out.err + out.out).trimmingCharacters(in: .whitespacesAndNewlines)
            throw BackupError.unreadable("its files could not be taken out to be read" + (words.isEmpty ? "" : " (\(words))"))
        }
        var taken: [String] = []
        let workPath = work.resolvingSymlinksInPath().path
        if let walk = fm.enumerator(at: work, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let u as URL in walk where (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                taken.append(String(u.resolvingSymlinksInPath().path.dropFirst(workPath.count + 1)))
            }
        }

        let packed = NotesStore(root: work)
        packed.writesIDs = false
        packed.mayMakeFolder = false
        let notes = packed.load().all.filter { $0.kind == .note }
        for note in notes {
            let file = note.url.appendingPathComponent(Naming.noteFile)
            guard !reads(file, store: packed) else { continue }
            // the zip's own test has shown these are the very bytes that were packed, so the note was odd in the
            // notes folder too when it was packed: not the backup's fault, whether it still is, or was changed or
            // removed there since (saved again while the backup was being made, say). Only a backup checked
            // without its notes folder says so.
            if root != nil { continue }
            throw BackupError.unreadable("the note “\(note.title)” in it can't be read")
        }
        if info.notes > 0 && notes.count * 2 < info.notes {
            throw BackupError.unreadable(notes.isEmpty ? (info.notes == 1 ? "the note it should hold is not in it" : "none of the \(info.notes) notes it should hold are in it")
                                                         : "it holds only \(notes.count) of the \(info.notes) notes it should")
        }
        return BackupCheck(notes: notes.count, expected: info.notes, taken: taken.sorted())
    }

    /// A note file reads as a note: it is ordinary UTF-8 text with something in it.
    private static func reads(_ file: URL, store: NotesStore) -> Bool {
        let (y, sound) = store.read(file)
        return sound && !y.entries.isEmpty
    }

    /// What `unzip -t` found wrong, as the end of a sentence (the first damaged file named when it says which: a
    /// note by its title, which `title` finds from the note's folder inside the backup when it can).
    static func damage(in said: String, title: (String) -> String? = { _ in nil }) -> String {
        for line in said.split(whereSeparator: \.isNewline) {
            let l = line.trimmingCharacters(in: .whitespaces)
            var name: Substring?
            // "Work_tab/Plan_note/note.yaml  bad CRC 1a2b3c4d  (should be 5e6f7a8b)" (after "testing:" without -q)
            if let r = l.range(of: "  bad CRC ") {
                name = l[..<r.lowerBound]
                if name!.hasPrefix("testing:") { name = name!.dropFirst("testing:".count) }
            }
            // "error:  invalid compressed data to inflate Work_tab/Plan_note/note.yaml"
            else if l.hasPrefix("error:"), let r = l.range(of: " inflate ") { name = l[r.upperBound...] }
            if let n = name?.trimmingCharacters(in: .whitespaces), !n.isEmpty { return damaged(n, title: title) }
        }
        return "the file is damaged, or was not written to the end"
    }

    /// "the note “Plan” in it is damaged", "the file “pic.png” attached to the note “Plan” in it is damaged"; a file
    /// that belongs to no note by the name it has in the backup.
    static func damaged(_ inside: String, title: (String) -> String?) -> String {
        let parts = inside.split(separator: "/").map(String.init)
        guard let at = parts.dropLast().lastIndex(where: { $0.hasSuffix(Naming.noteSuffix) }) else { return "the file “\(inside)” in it is damaged" }
        let folder = parts[...at].joined(separator: "/"), rest = Array(parts[(at + 1)...])
        let note = "the note “\(title(folder) ?? Naming.title(fromFolder: parts[at], suffix: Naming.noteSuffix))”"
        if rest == [Naming.noteFile] { return note + " in it is damaged" }
        if rest.first == Naming.attachments { return "the file “\(rest.last!)” attached to \(note) in it is damaged" }
        if rest.first == Naming.versions { return "an earlier version of \(note) in it is damaged" }
        return "the file “\(rest.joined(separator: "/"))” of \(note) in it is damaged"
    }

    /// "all 12 notes in it can be read" — the end of a sentence about a backup that passed its check.
    public static func readWords(_ notes: Int) -> String {
        switch notes {
        case 0: return "it can be read, and it holds no notes"
        case 1: return "the note in it can be read"
        default: return "all \(notes) notes in it can be read"
        }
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

    /// The name of the disk a folder is on when that disk is not plugged in ("/Volumes/Backup disk/…" while there is
    /// no "/Volumes/Backup disk"); nil for a folder on a disk that is there, or not on such a disk at all.
    public static func missingDisk(for folder: URL) -> String? {
        let parts = folder.standardizedFileURL.pathComponents
        guard parts.count >= 3, parts[0] == "/", parts[1] == "Volumes" else { return nil }
        return fm.fileExists(atPath: "/Volumes/" + parts[2]) ? nil : parts[2]
    }

    /// What a new automatic backup that failed its check is called once it is set aside, in front of its own name.
    public static let asidePrefix = "Could not be read back - "

    /// The new backups set aside in `folder` because they failed their check.
    static func setAside(in folder: URL) -> [URL] {
        ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix(asidePrefix) && $0.hasSuffix(".zip") }.map { folder.appendingPathComponent($0) }
    }

    /// Makes an automatic backup of everything in `folder`, checks it, and only after a good check removes the
    /// oldest beyond `keep`. A new backup that fails its check never pushes out a good one: it is set aside under
    /// another name (`asidePrefix`), so it is no longer counted among the backups. Only the newest such file is
    /// kept, and it goes once a backup reads back again: a check that went on failing every hour must not fill
    /// the disk (or the Trash) with backups that can't be read. A file that was not written to the end is not
    /// kept at all. `beforeCheck` is for tests (to damage the new file).
    ///
    /// Throws a `BackupError` that says why in plain words (`reason(for:folder:)` for any other error).
    @discardableResult
    public static func runAutomatic(root: URL, folder: URL, keep: Int, now: Date = Date(),
                                    beforeCheck: (URL) throws -> Void = { _ in }) throws -> AutomaticBackup {
        // never make folders where a disk that is not plugged in would be
        if let disk = missingDisk(for: folder) { throw BackupError.diskMissing(disk: disk, folder: folder.path) }
        do { try fm.createDirectory(at: folder, withIntermediateDirectories: true) } catch {
            throw kind(of: error, folder: folder) ?? BackupError.folderNotThere(folder.path)
        }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HHmmss"
        // a new name, never one of the backups there (two within one second would replace the first)
        let stem = autoPrefix + f.string(from: now)
        var zip = folder.appendingPathComponent(stem + ".zip"), n = 2
        while fm.fileExists(atPath: zip.path) { zip = folder.appendingPathComponent("\(stem)_\(n).zip"); n += 1 }
        do { try make(of: root, root: root, to: zip, now: now) } catch {
            try? fm.removeItem(at: zip)
            throw kind(of: error, folder: folder) ?? error
        }
        let checked: BackupCheck
        do {
            try beforeCheck(zip)
            checked = try check(zip, against: root)
        } catch {
            let left = putAside(zip)
            if case BackupError.unreadable(let what) = error { throw BackupError.failedCheck(what, leftAs: left) }
            throw error
        }
        for old in automatic(in: folder).dropFirst(max(1, keep)) { try? fm.removeItem(at: old) }
        // backups read back again: one set aside earlier has nothing more to tell
        for old in setAside(in: folder) { try? fm.removeItem(at: old) }
        return AutomaticBackup(file: zip, notes: checked.notes)
    }

    /// Takes a new automatic backup that failed its check out of the count: it is renamed, and any set aside
    /// before it is removed, so there is never more than one. Gives back its new name, or nil when it could not
    /// be renamed and was removed.
    private static func putAside(_ zip: URL) -> String? {
        let folder = zip.deletingLastPathComponent()
        for old in setAside(in: folder) { try? fm.removeItem(at: old) }
        let aside = folder.appendingPathComponent(asidePrefix + zip.lastPathComponent)
        if (try? fm.moveItem(at: zip, to: aside)) == nil { try? fm.removeItem(at: zip); return nil }
        return aside.lastPathComponent
    }

    /// The usual failures, told apart: no room on the disk, not allowed to write there.
    static func kind(of error: Error, folder: URL) -> BackupError? {
        var e: NSError? = error as NSError
        var seen = 0
        while let n = e, seen < 6 {
            seen += 1
            if n.domain == NSCocoaErrorDomain {
                if n.code == NSFileWriteOutOfSpaceError { return .noRoom(folder.path) }
                if [NSFileWriteNoPermissionError, NSFileWriteVolumeReadOnlyError, NSFileReadNoPermissionError].contains(n.code) { return .notAllowed(folder.path) }
            }
            if n.domain == NSPOSIXErrorDomain {
                if [Int(ENOSPC), Int(EDQUOT)].contains(n.code) { return .noRoom(folder.path) }
                if [Int(EACCES), Int(EPERM), Int(EROFS)].contains(n.code) { return .notAllowed(folder.path) }
            }
            e = n.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        if case BackupError.tool(let said) = error, said.localizedCaseInsensitiveContains("no space left") { return .noRoom(folder.path) }
        return nil
    }

    /// Why an automatic backup did not work, in plain words for a message and for Settings: one of the usual
    /// reasons, or the system's own words after a plain first sentence.
    public static func reason(for error: Error, folder: URL) -> String {
        if let e = error as? BackupError {
            switch e {
            case .tool, .notABackup, .nothingToBackUp: break
            default: return e.localizedDescription
            }
        }
        if let known = kind(of: error, folder: folder) { return known.localizedDescription }
        return "The backup could not be made. " + error.localizedDescription
    }
}

/// What Settings › Backups says about automatic backups, at the top of their card: off, none made yet, the last
/// good one and what its check read, or that they have stopped, since when and why. Worked out from the settings
/// alone, so tests can read it without a window.
public struct BackupStatus: Equatable, Sendable {
    public enum State: Equatable, Sendable { case off, noneYet, good, trouble }
    public var state: State
    public var words: String

    public init(state: State, words: String) { self.state = state; self.words = words }

    /// `spell` writes a date (to begin with the pane's own way: "today at 09:12", "3 Dec 2026 at 09:12").
    public init(_ s: AppSettings, spell: (Date) -> String = BackupStatus.spell) {
        if !s.autoBackup {
            state = .off; words = "Automatic backups are off."
        } else if let why = s.backupTrouble {
            state = .trouble
            var head: String
            if let last = s.lastAutoBackup {
                head = "Backups have stopped. The last good one was made \(spell(last))."
                head += s.backupTroubleSince.map { " Every try since \(spell($0)) has failed." } ?? ""
            } else {
                head = "Backups are not working" + (s.backupTroubleSince.map { ". Every try since \(spell($0)) has failed, and" } ?? ":")
                head += " no backup has been made yet."
            }
            words = head + " " + why + " My Notes tries again every hour, and when you press Back Up Now."
        } else if let last = s.lastAutoBackup {
            state = .good
            words = "Last backup: \(spell(last))." + (s.lastBackupNotes.map { " Checked: \(Backup.readWords($0))." } ?? "")
        } else {
            state = .noneYet; words = "No backup has been made yet."
        }
    }

    /// The hint under the buttons: how they are made and kept, and how many are in the folder (`nil`: they can't
    /// be counted now, because the folder is on a disk that is not plugged in).
    public static func hint(inFolder count: Int?) -> String {
        let held = count.map { " \($0 == 1 ? "1 is" : "\($0) are") in the folder;" } ?? ""
        return "Made while the app is open, when one is due." + (held.isEmpty ? " The oldest are removed" : held + " the oldest are removed")
            + " beyond the number kept. A good folder is one on another disk or in a cloud folder."
    }

    /// Dates as the Backups pane writes them: the day in words when it is near ("today", "yesterday"), in the middle
    /// of a sentence.
    public static let formatter: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; f.doesRelativeDateFormatting = true
        f.formattingContext = .middleOfSentence
        return f
    }()
    public static func spell(_ date: Date) -> String { formatter.string(from: date) }
}
