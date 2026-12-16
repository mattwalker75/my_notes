// The notes folder on disk, and everything that changes it. The layout mirrors what the window shows, one folder
// per item, so the notes can be read without the app (Docs/Format.md):
//
//   <notes folder>/_my_notes.yaml                         the order of the tabs, and the colour codes
//   <notes folder>/My_work_tab/_tab.yaml                  the tab's exact title, colour, tags, order of what it holds
//   <notes folder>/My_work_tab/project_1/_directory.yaml  the same for a directory
//   …/How_I_do_a_deployment_note/note.yaml                the note: title, tags, dates and its text
//   …/How_I_do_a_deployment_note/attachments/             its attached files
//   …/How_I_do_a_deployment_note/versions/                earlier copies of note.yaml
//
// Nothing here deletes for good: what is removed goes to the Mac's Trash (`trash`), and files are written whole or
// not at all.
import Foundation

public enum StoreError: LocalizedError, Equatable {
    case notEmpty(title: String, kind: NodeKind, notes: Int, directories: Int)
    case intoItself
    case wrongPlace(String)
    case missing(String)
    case failed(String)
    case tabNameTaken(String)
    /// A directory or note with that name is already in that place (`place` = the tab's or directory's title).
    case nameTaken(kind: NodeKind, title: String, place: String)
    /// The same, found when moving something there.
    case cannotMoveNameTaken(kind: NodeKind, title: String, place: String)
    case colorCodeNameTaken(String)

    public var errorDescription: String? {
        switch self {
        case .tabNameTaken(let t): return "There is already a tab called “\(t)”. Each tab needs a name of its own."
        case .colorCodeNameTaken(let t): return "There is already a colour code called “\(t)”. Each one needs a name of its own."
        case .nameTaken(let kind, let title, let place):
            let what = kind == .note ? "note" : "directory"
            return "“\(place)” already has a \(what) called “\(title)”. Two \(kind == .note ? "notes" : "directories") in the same place can't have the same name."
        case .cannotMoveNameTaken(let kind, let title, let place):
            let what = kind == .note ? "note" : "directory"
            return "It can't be moved there: “\(place)” already has a \(what) called “\(title)”. Rename one of them first."
        case .notEmpty(let title, let kind, let notes, let directories):
            var parts: [String] = []
            if notes > 0 { parts.append(notes == 1 ? "1 note" : "\(notes) notes") }
            if directories > 0 { parts.append(directories == 1 ? "1 directory" : "\(directories) directories") }
            let what = kind == .tab ? "The tab" : "The directory"
            return "\(what) “\(title)” still holds \(parts.joined(separator: " and ")). Move or delete what is in it first."
        case .intoItself: return "A directory can't be moved into itself."
        case .wrongPlace(let s): return s
        case .missing(let s): return "“\(s)” is no longer in the notes folder."
        case .failed(let s): return s
        }
    }
}

/// An earlier copy of a note.
public struct NoteVersion: Identifiable, Equatable, Sendable {
    public var url: URL
    public var date: Date
    public var id: String { url.lastPathComponent }
}

public final class NotesStore: @unchecked Sendable {
    public let root: URL
    /// How something is removed. The app sends it to the Mac's Trash; tests replace this.
    public var trash: (URL) throws -> Void = { url in try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
    /// A new earlier copy is kept only when the newest one is at least this old (so one sitting of typing is one version).
    public var versionGap: TimeInterval = 10 * 60
    public var now: () -> Date = { Date() }
    /// Loading gives a folder made by hand its id in writing. Turned off to look at a folder without changing it.
    public var writesIDs = true

    private let fm = FileManager.default

    public init(root: URL) { self.root = root }

    // MARK: - what has been read already

    /// What says a file is still the one read before: when it was last written (to the nanosecond), its size, and
    /// which file on the disk it is — every save the app makes is a new file.
    struct FileStamp: Equatable {
        var seconds = 0, nanoseconds = 0
        var size: Int64 = 0
        var file: UInt64 = 0
    }

    /// A note as the folder tree and search need it. Kept from one load to the next, so a note whose file has not
    /// changed is not read and read through again: loading used to do that for every note after every create,
    /// rename, move, tag or colour, and for every key typed in a name box — 0.6 s a time with 1,000 notes
    /// (measured Dec 12 2026). The file on disk stays the truth: a changed stamp means the note is read again.
    private struct Remembered {
        var stamp: FileStamp
        var id: String
        var hasID: Bool
        var sound: Bool
        var title: String
        var tags: [String]
        var modified: Date?
        var colorCode: String?
        var text: String
    }

    private var remembered: [String: Remembered] = [:]
    /// The notes met during a load of the whole notes folder (nil outside one): the rest are forgotten after it.
    private var met: Set<String>?
    private let memoryLock = NSLock()
    /// How many note files have been read through since this store was made (the tests count on it staying still).
    private(set) var noteFilesRead = 0

    func stamp(of file: URL) -> FileStamp? {
        var st = stat()
        let found = file.withUnsafeFileSystemRepresentation { path in path.map { stat($0, &st) == 0 } ?? false }
        guard found else { return nil }
        return FileStamp(seconds: Int(st.st_mtimespec.tv_sec), nanoseconds: Int(st.st_mtimespec.tv_nsec), size: Int64(st.st_size), file: UInt64(st.st_ino))
    }

    /// The notes folder's path in the one spelling used for comparing. Worked out each time, not once: the Mac spells
    /// a path differently before and after the folder exists (/private/tmp and /tmp, for one).
    private var rootPath: String { root.standardizedFileURL.path }

    /// False while the notes folder the app knew is not where it was (AppModel's `missingFolder`): nothing may
    /// make it again behind the person's back, empty, in that place. Everything that writes into a missing folder
    /// goes through `prepare` first or fails by itself.
    public var mayMakeFolder = true

    /// Makes the notes folder if it is missing.
    public func prepare() throws {
        if !mayMakeFolder {
            var isFolder: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isFolder), isFolder.boolValue else {
                throw StoreError.failed("Your notes folder is not where it was (\(root.path)), so nothing was written there.")
            }
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    // MARK: - reading

    public enum FolderKind: Equatable, Sendable { case missingOrEmpty, notes, somethingElse }

    /// What a folder is before it is used as the notes folder: empty (or not there yet), a notes folder (it has the
    /// tabs' order file, or a tab folder with its settings file), or a folder of other things — which must not be
    /// taken over, because loading gives every folder inside a settings file.
    public static func kind(of folder: URL) -> FolderKind {
        let fm = FileManager.default
        let names = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }
        if names.isEmpty { return .missingOrEmpty }
        if names.contains(Naming.rootFile) { return .notes }
        for n in names where n.hasSuffix(Naming.tabSuffix) {
            if fm.fileExists(atPath: folder.appendingPathComponent(n).appendingPathComponent(Naming.tabFile).path) { return .notes }
        }
        return .somethingElse
    }

    public func load() -> Library { load(writing: writesIDs) }

    /// `writing` false: only look (nothing is given an id in writing).
    private func load(writing: Bool) -> Library {
        let was = writesIDs
        writesIDs = writing
        defer { writesIDs = was }
        var seen = Set<String>()
        memoryLock.lock(); met = []; memoryLock.unlock()
        let rootOrder = readYaml(root.appendingPathComponent(Naming.rootFile)).list("order")
        let tabs = folders(in: root, order: rootOrder).map { loadContainer($0, kind: .tab, seen: &seen) }
        // notes that are no longer there (deleted, moved, renamed) are forgotten
        memoryLock.lock()
        if let met, met.count != remembered.count { remembered = remembered.filter { met.contains($0.key) } }
        met = nil
        memoryLock.unlock()
        return Library(root: root, tabs: tabs, colorCodes: colorCodes())
    }

    private func loadContainer(_ folder: URL, kind: NodeKind, seen: inout Set<String>) -> Node {
        let file = folder.appendingPathComponent(kind == .tab ? Naming.tabFile : Naming.directoryFile)
        var (y, sound) = read(file)
        var id = y.string("id") ?? ""
        if id.isEmpty || seen.contains(id) {
            if sound && writesIDs {
                // a folder made or copied outside the app: it gets its own id, written down so it stays the same
                id = UUID().uuidString; y["id"] = .string(id)
                if y.string("title") == nil { y["title"] = .string(Naming.title(fromFolder: folder.lastPathComponent, suffix: kind == .tab ? Naming.tabSuffix : "")) }
                try? write(y, to: file)
            } else { id = standInID(folder) }
        }
        seen.insert(id)
        let title = y.string("title").flatMap { $0.isEmpty ? nil : $0 }
            ?? Naming.title(fromFolder: folder.lastPathComponent, suffix: kind == .tab ? Naming.tabSuffix : "")
        var node = Node(id: id, kind: kind, title: title, tags: Tags.clean(y.list("tags")), url: folder)
        if kind == .tab { node.color = y.string("color") }
        for child in folders(in: folder, order: y.list("order")) {
            // a folder with a note file in it is a note (one look at the file says so, and whether it has changed)
            if let stamp = stamp(of: child.appendingPathComponent(Naming.noteFile)) { node.children.append(loadNote(child, stamp: stamp, seen: &seen)) }
            else { node.children.append(loadContainer(child, kind: .directory, seen: &seen)) }
        }
        return node
    }

    private func loadNote(_ folder: URL, stamp: FileStamp, seen: inout Set<String>) -> Node {
        let file = folder.appendingPathComponent(Naming.noteFile)
        let fallback = Naming.title(fromFolder: folder.lastPathComponent, suffix: Naming.noteSuffix)
        let key = folder.path
        memoryLock.lock()
        let kept = remembered[key]
        met?.insert(key)
        memoryLock.unlock()
        let note: Remembered
        if let kept, kept.stamp == stamp { note = kept } else {
            let (y, sound) = read(file)
            let f = NoteFile(yaml: y, fallbackTitle: fallback)
            note = Remembered(stamp: stamp, id: f.id, hasID: y.string("id") != nil, sound: sound, title: f.title, tags: f.tags,
                              modified: f.modified, colorCode: f.colorCode, text: f.doc.plainText)
            memoryLock.lock(); noteFilesRead += 1; remembered[key] = note; memoryLock.unlock()
        }
        var id = note.id
        if !note.hasID || seen.contains(id) {
            // only a file that read cleanly is given its id in writing; one that didn't is left exactly as it is
            if note.sound && writesIDs {
                // (once for a note made or copied by hand: its file is read again here to be written whole)
                var f = NoteFile(yaml: readYaml(file), fallbackTitle: fallback)
                if seen.contains(f.id) { f.id = UUID().uuidString }
                try? write(f.yaml, to: file)
                id = f.id
                memoryLock.lock(); remembered[key] = nil; memoryLock.unlock()   // the file is another one now
            } else { id = standInID(folder) }
        }
        seen.insert(id)
        var node = Node(id: id, kind: .note, title: note.title, tags: note.tags, url: folder)
        node.modified = note.modified
        node.text = note.text
        node.colorCode = note.colorCode
        return node
    }

    public func isNote(_ folder: URL) -> Bool { fm.fileExists(atPath: folder.appendingPathComponent(Naming.noteFile).path) }

    /// The sub-folders of `folder` (hidden ones left out), in the kept order; ones the order doesn't know come last, by name.
    private func folders(in folder: URL, order: [String]) -> [URL] {
        // (the disk says with each name whether it is a folder: one question for the lot, not one each)
        let listed = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [])) ?? []
        let names = listed.compactMap { u -> String? in
            let name = u.lastPathComponent
            guard !name.hasPrefix(".") else { return nil }
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if v?.isDirectory == true { return name }
            // a link to a folder counts as a folder, as it always did
            var isDir: ObjCBool = false
            if v?.isSymbolicLink == true, fm.fileExists(atPath: folder.appendingPathComponent(name).path, isDirectory: &isDir), isDir.boolValue { return name }
            return nil
        }
        var rank: [String: Int] = [:]
        for (i, n) in order.enumerated() where rank[n] == nil { rank[n] = i }
        let sorted = names.sorted { a, b in
            switch (rank[a], rank[b]) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.localizedStandardCompare(b) == .orderedAscending
            }
        }
        return sorted.map { folder.appendingPathComponent($0, isDirectory: true) }
    }

    func readYaml(_ file: URL) -> YamlDoc { read(file).doc }

    /// A settings or note file as read. `sound` is false when the file is there but is not ordinary UTF-8 text
    /// (saved by another program in another encoding, or damaged): it is then read as well as it can be and must
    /// NOT be written over just because something in it looks missing (review, Dec 7 2026: such a note was being
    /// replaced by an empty one at the next launch).
    func read(_ file: URL) -> (doc: YamlDoc, sound: Bool) {
        guard let data = try? Data(contentsOf: file) else { return (YamlDoc(), !fm.fileExists(atPath: file.path)) }
        if let text = String(data: data, encoding: .utf8) { return (YamlDoc.parse(text), true) }
        // not UTF-8: UTF-16 when it starts with that encoding's mark, otherwise the usual Windows / Western encodings
        let bom = data.prefix(2)
        let guess: String? = (bom == Data([0xFF, 0xFE]) || bom == Data([0xFE, 0xFF]) ? String(data: data, encoding: .utf16) : nil)
            ?? String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
        return (guess.map(YamlDoc.parse) ?? YamlDoc(), false)
    }

    /// An id for an item whose file can't be given one: always the same for the same folder, and never written.
    private func standInID(_ folder: URL) -> String { "unreadable:" + folder.standardizedFileURL.path }

    /// Written whole or not at all.
    func write(_ y: YamlDoc, to file: URL) throws {
        try Data(y.text.utf8).write(to: file, options: .atomic)
    }

    // MARK: - what a folder is, and its settings file

    private func isRoot(_ folder: URL) -> Bool { folder.standardizedFileURL.path == rootPath }
    private func isTab(_ folder: URL) -> Bool { folder.standardizedFileURL.deletingLastPathComponent().standardizedFileURL.path == rootPath }

    private func metaFile(_ folder: URL) -> URL {
        if isRoot(folder) { return folder.appendingPathComponent(Naming.rootFile) }
        if isNote(folder) { return folder.appendingPathComponent(Naming.noteFile) }
        return folder.appendingPathComponent(isTab(folder) ? Naming.tabFile : Naming.directoryFile)
    }

    private func change(_ folder: URL, _ edit: (inout YamlDoc) -> Void) throws {
        let file = metaFile(folder)
        var (y, sound) = read(file)
        edit(&y)
        // a file that did not read as ordinary text is kept as it was found before it is written, as when saving
        if !sound {
            if file.lastPathComponent == Naming.noteFile { try keepAsFound(folder) } else { try keepSettingsAsFound(file) }
        }
        try write(y, to: file)
    }

    /// Keeps a tab's or a directory's own settings file (or the notes folder's) as it was found, byte for byte,
    /// before a file that did not read as ordinary text is written again as ordinary text. There is no versions
    /// folder here, so the copy goes beside the file (`_tab_…_as-found.yaml`). The change itself is still made:
    /// leaving the file alone would mean a new name, colour or order that silently does not stay.
    private func keepSettingsAsFound(_ file: URL) throws {
        let name = file.deletingPathExtension().lastPathComponent + "_" + NotesStore.versionStamp.string(from: now()) + NotesStore.asFoundEnding
        let keep = file.deletingLastPathComponent().appendingPathComponent(name)
        if !fm.fileExists(atPath: keep.path) { try fm.copyItem(at: file, to: keep) }
    }

    private func order(of folder: URL) -> [String] {
        folders(in: folder, order: readYaml(metaFile(folder)).list("order")).map(\.lastPathComponent)
    }

    private func setOrder(_ names: [String], of folder: URL) throws {
        try change(folder) { $0["order"] = .list(names) }
    }

    private func inside(_ child: URL, _ parent: URL) -> Bool {
        let c = child.standardizedFileURL.pathComponents, p = parent.standardizedFileURL.pathComponents
        return c.count >= p.count && Array(c.prefix(p.count)) == p
    }

    private func check(_ folder: URL) throws {
        guard inside(folder, root), fm.fileExists(atPath: folder.path) else { throw StoreError.missing(folder.lastPathComponent) }
    }

    // MARK: - making

    /// The tab that already has this name (capitals and spaces at the ends don't make a name different), leaving
    /// out the tab `except` (the one being renamed). Tabs must have names of their own (Matt, Dec 7 2026).
    public func tabNamed(_ title: String, except: URL? = nil) -> String? {
        let want = NotesStore.nameKey(title)
        let skip = except?.standardizedFileURL.path
        return load(writing: false).tabs.first { NotesStore.nameKey($0.title) == want && $0.url.standardizedFileURL.path != skip }?.title
    }

    /// The directory (or note) in `parent` that already has this name — same kind only: a note and a directory may
    /// share a name — leaving out the item `except` (the one being renamed or moved). Returns it with the title of
    /// `parent`. Names must be different within one place; the same name in another tab or directory is fine
    /// (Matt, Dec 7 2026).
    public func sibling(named title: String, kind: NodeKind, in parent: URL, except: URL? = nil) -> (title: String, place: String)? {
        let want = NotesStore.nameKey(title)
        let skip = except?.standardizedFileURL.path, parentPath = parent.standardizedFileURL.path
        guard let place = load(writing: false).all.first(where: { $0.url.standardizedFileURL.path == parentPath }) else { return nil }
        guard let found = place.children.first(where: { $0.kind == kind && NotesStore.nameKey($0.title) == want && $0.url.standardizedFileURL.path != skip }) else { return nil }
        return (found.title, place.title)
    }

    /// What two names are compared by: capitals and spaces at the ends don't make a name different.
    public static func nameKey(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
    }

    @discardableResult
    public func createTab(title: String) throws -> URL {
        try prepare()
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let taken = tabNamed(t.isEmpty ? "Untitled" : t) { throw StoreError.tabNameTaken(taken) }
        let name = Naming.unique(t, suffix: Naming.tabSuffix, in: root)
        let folder = root.appendingPathComponent(name, isDirectory: true)
        let existing = order(of: root)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        var y = YamlDoc()
        y["id"] = .string(UUID().uuidString); y["title"] = .string(t.isEmpty ? "Untitled" : t)
        y["color"] = .string(TabColors.all[existing.count % TabColors.all.count])
        y["tags"] = .list([]); y["order"] = .list([])
        try write(y, to: folder.appendingPathComponent(Naming.tabFile))
        try setOrder(existing + [name], of: root)
        return folder
    }

    @discardableResult
    public func createDirectory(title: String, in parent: URL) throws -> URL {
        try check(parent)
        guard !isRoot(parent), !isNote(parent) else { throw StoreError.wrongPlace("A directory goes in a tab or in another directory.") }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let taken = sibling(named: t.isEmpty ? "Untitled" : t, kind: .directory, in: parent) { throw StoreError.nameTaken(kind: .directory, title: taken.title, place: taken.place) }
        // a directory may not take a note's or a tab's ending by accident — it is told apart by what it holds
        let name = Naming.unique(t, suffix: "", in: parent)
        let folder = parent.appendingPathComponent(name, isDirectory: true)
        let existing = order(of: parent)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        var y = YamlDoc()
        y["id"] = .string(UUID().uuidString); y["title"] = .string(t.isEmpty ? "Untitled" : t); y["tags"] = .list([]); y["order"] = .list([])
        try write(y, to: folder.appendingPathComponent(Naming.directoryFile))
        try setOrder(existing + [name], of: parent)
        return folder
    }

    /// A new note. `body` (its text, in the note file's own form) and `showPictures` are written with it in the same
    /// file, so a note made with words (a quick note) is never left behind empty.
    @discardableResult
    public func createNote(title: String, in parent: URL, body: String = "", showPictures: Bool = false) throws -> URL {
        try check(parent)
        guard !isRoot(parent), !isNote(parent) else { throw StoreError.wrongPlace("A note goes in a tab or in a directory.") }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let taken = sibling(named: t.isEmpty ? "Untitled" : t, kind: .note, in: parent) { throw StoreError.nameTaken(kind: .note, title: taken.title, place: taken.place) }
        let name = Naming.unique(t, suffix: Naming.noteSuffix, in: parent)
        let folder = parent.appendingPathComponent(name, isDirectory: true)
        let existing = order(of: parent)
        try fm.createDirectory(at: folder.appendingPathComponent(Naming.attachments), withIntermediateDirectories: true)
        let note = NoteFile(title: t.isEmpty ? "Untitled" : t, created: now(), modified: now(), showPictures: showPictures, body: Yaml.cleanBlock(body))
        try write(note.yaml, to: folder.appendingPathComponent(Naming.noteFile))
        try setOrder(existing + [name], of: parent)
        return folder
    }

    // MARK: - changing

    /// Gives the item a new title; its folder is renamed to match. Returns the folder's new place.
    @discardableResult
    public func rename(_ folder: URL, to title: String) throws -> URL {
        try check(folder)
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw StoreError.failed("A name can't be empty.") }
        if isTab(folder), let taken = tabNamed(t, except: folder) { throw StoreError.tabNameTaken(taken) }
        let parent = folder.deletingLastPathComponent()
        if !isTab(folder) {
            let kind: NodeKind = isNote(folder) ? .note : .directory
            if let taken = sibling(named: t, kind: kind, in: parent, except: folder) { throw StoreError.nameTaken(kind: kind, title: taken.title, place: taken.place) }
        }
        let suffix = isNote(folder) ? Naming.noteSuffix : (isTab(folder) ? Naming.tabSuffix : "")
        try change(folder) { $0["title"] = .string(t) }
        let old = folder.lastPathComponent
        var name = Naming.base(t) + suffix
        if name.lowercased() != old.lowercased() { name = Naming.unique(t, suffix: suffix, in: parent) }
        guard name != old else { return folder }
        let names = order(of: parent)
        let dest = parent.appendingPathComponent(name, isDirectory: true)
        if name.lowercased() == old.lowercased() {
            // only the letters' case changes: go by way of another name, as the disk treats both as one
            let mid = parent.appendingPathComponent(".renaming-\(UUID().uuidString)")
            try fm.moveItem(at: folder, to: mid); try fm.moveItem(at: mid, to: dest)
        } else {
            try fm.moveItem(at: folder, to: dest)
        }
        try setOrder(names.map { $0 == old ? name : $0 }, of: parent)
        return dest
    }

    public func setTags(_ tags: [String], of folder: URL) throws {
        try check(folder)
        try change(folder) { $0["tags"] = .list(Tags.clean(tags)) }
    }

    public func setColor(_ color: String, ofTab folder: URL) throws {
        try check(folder)
        try change(folder) { $0["color"] = .string(color) }
    }

    /// Makes a copy of a note or directory right after it, called "<its name> copy" (then "copy 2", "copy 3"…).
    /// Everything in it comes along — text, tags, colour code, attached files, and for a directory all it holds —
    /// except earlier versions: the copy is a new thing with no past. Every item of the copy gets an id of its own,
    /// and a copied note says it was made now. Returns the copy's folder.
    @discardableResult
    public func duplicate(_ folder: URL) throws -> URL {
        try check(folder)
        guard !isRoot(folder), !isTab(folder) else { throw StoreError.wrongPlace("A tab can't be duplicated. Duplicate the notes and directories in it instead.") }
        let parent = folder.deletingLastPathComponent()
        let kind: NodeKind = isNote(folder) ? .note : .directory
        let suffix = kind == .note ? Naming.noteSuffix : ""
        let old = folder.lastPathComponent
        let title = readYaml(metaFile(folder)).string("title").flatMap { $0.isEmpty ? nil : $0 } ?? Naming.title(fromFolder: old, suffix: suffix)
        var newTitle = title + " copy", n = 2
        while sibling(named: newTitle, kind: kind, in: parent) != nil { newTitle = "\(title) copy \(n)"; n += 1 }
        let name = Naming.unique(newTitle, suffix: suffix, in: parent)
        let dest = parent.appendingPathComponent(name, isDirectory: true)
        var names = order(of: parent)
        try fm.copyItem(at: folder, to: dest)
        makeItsOwn(dest)
        try change(dest) { $0["title"] = .string(newTitle) }
        if let i = names.firstIndex(of: old) { names.insert(name, at: i + 1) } else { names.append(name) }
        try setOrder(names, of: parent)
        return dest
    }

    /// A copied folder becomes a thing of its own: a new id for it and for everything in it, no earlier versions,
    /// and each note made "now".
    private func makeItsOwn(_ folder: URL) {
        let file = metaFile(folder)
        var y = readYaml(file)
        y["id"] = .string(UUID().uuidString)
        if isNote(folder) {
            y["created"] = .string(NoteFile.stamp.string(from: now()))
            try? write(y, to: file)
            try? fm.removeItem(at: folder.appendingPathComponent(Naming.versions))
            return
        }
        try? write(y, to: file)
        for child in folders(in: folder, order: []) { makeItsOwn(child) }
    }

    /// Removes the item (to the Trash). A tab or directory that still holds something is refused unless
    /// `allowNonEmpty` (the switch in Settings for removing a lot at once).
    public func delete(_ folder: URL, allowNonEmpty: Bool) throws {
        try check(folder)
        guard !isRoot(folder) else { throw StoreError.failed("The notes folder itself can't be deleted here.") }
        if !isNote(folder) && !allowNonEmpty {
            var seen = Set<String>()
            let node = loadContainer(folder, kind: isTab(folder) ? .tab : .directory, seen: &seen)
            if !node.children.isEmpty {
                throw StoreError.notEmpty(title: node.title, kind: node.kind, notes: node.noteCount, directories: node.directoryCount)
            }
        }
        let parent = folder.deletingLastPathComponent()
        let names = order(of: parent)
        try trash(folder)
        try setOrder(names.filter { $0 != folder.lastPathComponent }, of: parent)
    }

    /// Moves a note or directory into `newParent` (a tab or directory), placed before the item named `before`
    /// (nil = at the end). The same call reorders within one place. Returns the folder's new place.
    @discardableResult
    public func move(_ folder: URL, into newParent: URL, before: String? = nil) throws -> URL {
        try check(folder); try check(newParent)
        guard !isRoot(folder), !isTab(folder) else { throw StoreError.wrongPlace("A tab can't be put inside something else.") }
        guard !isRoot(newParent), !isNote(newParent) else { throw StoreError.wrongPlace("Notes and directories go in a tab or in a directory.") }
        guard !inside(newParent, folder) else { throw StoreError.intoItself }
        let oldParent = folder.deletingLastPathComponent()
        let old = folder.lastPathComponent
        func place(_ name: String, in names: [String]) -> [String] {
            var n = names.filter { $0 != name }
            if let before, before != name, let i = n.firstIndex(of: before) { n.insert(name, at: i) } else { n.append(name) }
            return n
        }
        if oldParent.standardizedFileURL.path == newParent.standardizedFileURL.path {
            try setOrder(place(old, in: order(of: oldParent)), of: oldParent)
            return folder
        }
        // checked before anything is moved: the place it is going to must not already have one of that name
        let kind: NodeKind = isNote(folder) ? .note : .directory
        let title = readYaml(metaFile(folder)).string("title").flatMap { $0.isEmpty ? nil : $0 }
            ?? Naming.title(fromFolder: old, suffix: kind == .note ? Naming.noteSuffix : "")
        if let taken = sibling(named: title, kind: kind, in: newParent) { throw StoreError.cannotMoveNameTaken(kind: kind, title: taken.title, place: taken.place) }
        var name = old
        let taken = Set(((try? fm.contentsOfDirectory(atPath: newParent.path)) ?? []).map { $0.lowercased() })
        if taken.contains(name.lowercased()) {
            let suffix = isNote(folder) ? Naming.noteSuffix : ""
            name = Naming.unique(Naming.title(fromFolder: old, suffix: suffix), suffix: suffix, in: newParent)
        }
        let oldNames = order(of: oldParent), newNames = order(of: newParent)
        let dest = newParent.appendingPathComponent(name, isDirectory: true)
        try fm.moveItem(at: folder, to: dest)
        try setOrder(oldNames.filter { $0 != old }, of: oldParent)
        try setOrder(place(name, in: newNames), of: newParent)
        return dest
    }

    /// Puts a tab before another one (nil = last).
    public func moveTab(_ folder: URL, before: String?) throws {
        try check(folder)
        guard isTab(folder) else { return }
        var names = order(of: root).filter { $0 != folder.lastPathComponent }
        if let before, let i = names.firstIndex(of: before) { names.insert(folder.lastPathComponent, at: i) } else { names.append(folder.lastPathComponent) }
        try setOrder(names, of: root)
    }

    /// Orders what a tab or directory holds: directories first, then notes, each by title.
    public func sortByName(_ folder: URL) throws {
        try check(folder)
        var seen = Set<String>()
        let node = loadContainer(folder, kind: isTab(folder) ? .tab : .directory, seen: &seen)
        let sorted = node.children.sorted { a, b in
            if a.isContainer != b.isContainer { return a.isContainer }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
        try setOrder(sorted.map { $0.url.lastPathComponent }, of: folder)
    }

    // MARK: - notes

    public func readNote(_ folder: URL) throws -> NoteFile {
        let file = folder.appendingPathComponent(Naming.noteFile)
        guard fm.fileExists(atPath: file.path) else { throw StoreError.missing(folder.lastPathComponent) }
        return NoteFile(yaml: readYaml(file), fallbackTitle: Naming.title(fromFolder: folder.lastPathComponent, suffix: Naming.noteSuffix))
    }

    /// Saves a note's text and picture settings. Before the file is replaced, the copy on disk is kept as an earlier
    /// version when the newest kept one is old enough; then versions beyond `keepVersions` are removed, oldest first.
    /// Returns false when nothing had changed (nothing is written then).
    @discardableResult
    public func saveNote(_ folder: URL, body: String, showPictures: Bool, pictureWidth: Int, keepVersions: Int) throws -> Bool {
        let file = folder.appendingPathComponent(Naming.noteFile)
        var (y, sound) = read(file)
        guard fm.fileExists(atPath: file.path) else { throw StoreError.missing(folder.lastPathComponent) }
        var note = NoteFile(yaml: y, fallbackTitle: Naming.title(fromFolder: folder.lastPathComponent, suffix: Naming.noteSuffix))
        let clean = Yaml.cleanBlock(body)
        // The same letters are not always the same text: in a file still written an earlier way "1. Milk" is those
        // words, and handed in now it is a numbered item. And other letters can be the same text: the words
        // "## Steps" of a format-2 file come back written "\## Steps". So for such a file the meaning is compared;
        // one written the current way is compared letter for letter and nothing is read through.
        var textChanged: Bool
        if note.format == Doc.currentFormat { textChanged = note.body != clean }
        else if note.body == clean { textChanged = Doc.parse(clean, format: note.format) != Doc.parse(clean) }
        else { textChanged = Doc.parse(note.body, format: note.format) != Doc.parse(clean) }
        // A file written before Dec 15 2026 has no empty line after a table (or things side by side) at the end of
        // its text, yet the paragraph after it is always there to click into, so the same note handed in has one
        // more line break at the end. That is not a change (it would keep an earlier version the same as the note).
        if textChanged, clean == note.body + "\n", Doc.parse(note.body, format: note.format).markup == clean { textChanged = false }
        guard textChanged || note.showPictures != showPictures || note.pictureWidth != pictureWidth else { return false }
        if !sound {
            try keepAsFound(folder)
            if y.string("id") == nil { note.id = UUID().uuidString }
            y = YamlDoc()
        }
        if textChanged { try keepVersion(of: folder, current: note, keep: keepVersions, force: false) }
        // (the text handed in is always written the current way: the file says so from now on)
        note.body = clean; note.format = Doc.currentFormat
        note.showPictures = showPictures; note.pictureWidth = pictureWidth; note.modified = now()
        if note.created == nil { note.created = note.modified }
        try write(note.yaml, to: file)
        return true
    }

    private static let asFoundEnding = "_as-found.yaml"

    /// Keeps a note's file as it was found, byte for byte (`versions/…_as-found.yaml`), before a file that did not
    /// read as ordinary text is written again as ordinary text.
    private func keepAsFound(_ folder: URL) throws {
        let dir = folder.appendingPathComponent(Naming.versions)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let keep = dir.appendingPathComponent(NotesStore.versionStamp.string(from: now()) + NotesStore.asFoundEnding)
        if !fm.fileExists(atPath: keep.path) { try fm.copyItem(at: folder.appendingPathComponent(Naming.noteFile), to: keep) }
    }

    // MARK: - colour codes

    /// The colour codes notes can be marked with, in the person's order (kept in the notes folder's own file).
    public func colorCodes() -> [ColorCode] {
        ColorCode.clean(readYaml(root.appendingPathComponent(Naming.rootFile)).list("color_codes").compactMap(ColorCode.init(line:)))
    }

    public func setColorCodes(_ codes: [ColorCode]) throws {
        try prepare()
        let lines = ColorCode.clean(codes).map(\.line)
        try change(root) { $0["color_codes"] = lines.isEmpty ? nil : .list(lines) }
    }

    /// Adds a colour code at the end of the list. Its name must be one no other has (capitals ignored).
    public func addColorCode(_ code: ColorCode) throws {
        var codes = colorCodes()
        guard !code.key.isEmpty else { throw StoreError.failed("A colour code needs a name.") }
        if let taken = codes.first(where: { $0.key == code.key }) { throw StoreError.colorCodeNameTaken(taken.name) }
        codes.append(code)
        try setColorCodes(codes)
    }

    public func setColor(_ color: String, ofColorCode name: String) throws {
        var codes = colorCodes()
        guard let i = codes.firstIndex(where: { $0.key == ColorCode.key(name) }) else { return }
        codes[i].color = ColorCode.cleanColor(color)
        try setColorCodes(codes)
    }

    /// Gives a colour code another name. The notes marked with it are written with the new name, so they keep
    /// their colour.
    public func renameColorCode(_ old: String, to new: String) throws {
        var codes = colorCodes()
        let oldKey = ColorCode.key(old), name = ColorCode.cleanName(new), newKey = ColorCode.key(new)
        guard let i = codes.firstIndex(where: { $0.key == oldKey }) else { return }
        guard !newKey.isEmpty else { throw StoreError.failed("A colour code needs a name.") }
        if newKey != oldKey, let taken = codes.first(where: { $0.key == newKey }) { throw StoreError.colorCodeNameTaken(taken.name) }
        guard codes[i].name != name else { return }
        codes[i].name = name
        try setColorCodes(codes)
        try remark(from: oldKey, to: name)
    }

    /// Takes a colour code off the list, and off the notes that were marked with it. Nothing else about those notes
    /// changes: not their text, not their dates, not their earlier versions.
    public func removeColorCode(_ name: String) throws {
        let key = ColorCode.key(name)
        try setColorCodes(colorCodes().filter { $0.key != key })
        try remark(from: key, to: nil)
    }

    /// Adds the colour codes of `others` that this notes folder doesn't have yet (by name). The ones it has keep
    /// their colours. Used when a backup is brought in.
    public func addMissingColorCodes(_ others: [ColorCode]) throws {
        let mine = colorCodes()
        let have = Set(mine.map(\.key))
        let new = ColorCode.clean(others).filter { !have.contains($0.key) }
        if !new.isEmpty { try setColorCodes(mine + new) }
    }

    /// Marks a note with a colour code, by its name (nil = none). Only that one line of the note's file changes: its
    /// text, its dates and its earlier versions stay as they are.
    public func setColorCode(_ name: String?, of note: URL) throws {
        try check(note)
        guard isNote(note) else { throw StoreError.wrongPlace("Only a note can be given a colour code. A directory shows the colours of the notes inside it.") }
        let file = note.appendingPathComponent(Naming.noteFile)
        let (y, sound) = read(file)
        var n = NoteFile(yaml: y, fallbackTitle: Naming.title(fromFolder: note.lastPathComponent, suffix: Naming.noteSuffix))
        let clean = name.map(ColorCode.cleanName).flatMap { $0.isEmpty ? nil : $0 }
        guard n.colorCode != clean else { return }
        // a file that did not read as ordinary text is kept as it was found before it is written, as when saving
        if !sound { try keepAsFound(note) }
        n.colorCode = clean
        try write(n.yaml, to: file)
    }

    /// Every note marked with the colour code `key` is marked `name` instead (nil = with none). A note whose file
    /// did not read as ordinary text is left exactly as it is.
    private func remark(from key: String, to name: String?) throws {
        var firstError: Error?
        for node in load(writing: false).all where node.kind == .note && node.colorCode.map(ColorCode.key) == key {
            let file = node.url.appendingPathComponent(Naming.noteFile)
            var (y, sound) = read(file)
            guard sound else { continue }
            y["color_code"] = name.map { .string($0) }
            do { try write(y, to: file) } catch { if firstError == nil { firstError = error } }
        }
        if let firstError { throw firstError }
    }

    // MARK: - versions

    private static let versionStamp: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HH-mm-ss"; return f
    }()

    /// Earlier copies of the note, newest first.
    public func versions(of folder: URL) -> [NoteVersion] {
        let dir = folder.appendingPathComponent(Naming.versions)
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.compactMap { name -> NoteVersion? in
            guard name.hasSuffix(".yaml"), let d = NotesStore.versionStamp.date(from: String(name.dropLast(5).prefix(19))) else { return nil }
            return NoteVersion(url: dir.appendingPathComponent(name), date: d)
        }.sorted { $0.date > $1.date || ($0.date == $1.date && $0.url.lastPathComponent > $1.url.lastPathComponent) }
    }

    public func readVersion(_ v: NoteVersion) -> NoteFile {
        NoteFile(yaml: readYaml(v.url), fallbackTitle: "")
    }

    private func keepVersion(of folder: URL, current: NoteFile, keep: Int, force: Bool) throws {
        let dir = folder.appendingPathComponent(Naming.versions)
        var existing = versions(of: folder)
        let worthKeeping = !current.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let due = force || existing.first.map { now().timeIntervalSince($0.date) >= versionGap } ?? true
        if keep > 0 && worthKeeping && due {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var name = NotesStore.versionStamp.string(from: now()), n = 2
            while fm.fileExists(atPath: dir.appendingPathComponent(name + ".yaml").path) { name = NotesStore.versionStamp.string(from: now()) + "_\(n)"; n += 1 }
            try write(current.yaml, to: dir.appendingPathComponent(name + ".yaml"))
            existing = versions(of: folder)
        }
        // the oldest go first; a version is a copy of something already saved, so these are removed outright
        for old in beyond(keep, of: existing) { try? fm.removeItem(at: old.url) }
    }

    /// The earlier copies there are too many of (`versions` newest first). A file kept as found is never one of
    /// them and does not count toward the number: it is the only copy of what was in the note's file before the
    /// app wrote it as ordinary text, so it goes only when the person deletes it.
    private func beyond(_ keep: Int, of versions: [NoteVersion]) -> [NoteVersion] {
        Array(versions.filter { !$0.url.lastPathComponent.hasSuffix(NotesStore.asFoundEnding) }.dropFirst(max(0, keep)))
    }

    /// Removes one earlier copy the person chose to delete (to the Trash, like everything a person deletes).
    public func deleteVersion(_ v: NoteVersion) throws {
        guard v.url.deletingLastPathComponent().lastPathComponent == Naming.versions, inside(v.url, root) else { throw StoreError.missing(v.url.lastPathComponent) }
        guard fm.fileExists(atPath: v.url.path) else { return }
        try trash(v.url)
    }

    /// Removes earlier copies beyond `keep` (after the number in Settings was lowered).
    public func pruneVersions(of folder: URL, keep: Int) {
        for old in beyond(keep, of: versions(of: folder)) { try? fm.removeItem(at: old.url) }
    }

    /// Makes an earlier copy the note's text again. What the note says now is kept as a version first.
    public func restoreVersion(_ v: NoteVersion, of folder: URL, keepVersions: Int) throws {
        let old = readVersion(v)
        let file = folder.appendingPathComponent(Naming.noteFile)
        guard fm.fileExists(atPath: file.path) else { throw StoreError.missing(folder.lastPathComponent) }
        let (y, sound) = read(file)
        var note = NoteFile(yaml: y, fallbackTitle: Naming.title(fromFolder: folder.lastPathComponent, suffix: Naming.noteSuffix))
        // (the same letters written another way can be another text: see `saveNote`)
        guard note.body != old.body || (note.format != old.format && note.doc != old.doc) else { return }
        // a file that did not read as ordinary text is kept as it was found before it is written, as when saving
        if !sound { try keepAsFound(folder) }
        try keepVersion(of: folder, current: note, keep: max(keepVersions, 1), force: true)
        note.body = old.body; note.format = old.format; note.modified = now()   // the text comes back as it was written
        try write(note.yaml, to: file)
    }

    // MARK: - attached files

    public func attachmentsFolder(_ note: URL) -> URL { note.appendingPathComponent(Naming.attachments, isDirectory: true) }
    public func attachmentURL(_ name: String, of note: URL) -> URL { attachmentsFolder(note).appendingPathComponent(name) }

    /// The attached files that are there (hidden files left out).
    public func attachments(of note: URL) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: attachmentsFolder(note).path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    /// Copies a file into the note's attachments folder; returns the name it has there.
    public func attach(_ source: URL, to note: URL) throws -> String {
        guard isNote(note) else { throw StoreError.missing(note.lastPathComponent) }
        let dir = attachmentsFolder(note)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = Naming.uniqueFile(source.lastPathComponent, in: dir)
        try fm.copyItem(at: source, to: dir.appendingPathComponent(name))
        return name
    }

    /// Saves data (a pasted picture) as an attached file; returns the name it has there.
    public func attach(_ data: Data, named original: String, to note: URL) throws -> String {
        guard isNote(note) else { throw StoreError.missing(note.lastPathComponent) }
        let dir = attachmentsFolder(note)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = Naming.uniqueFile(original, in: dir)
        try data.write(to: dir.appendingPathComponent(name), options: .atomic)
        return name
    }

    public func removeAttachment(_ name: String, of note: URL) throws {
        let url = attachmentURL(name, of: note)
        guard fm.fileExists(atPath: url.path) else { return }
        try trash(url)
    }

    /// Removes (to the Trash) the attached files the note's text no longer refers to. Returns their names.
    /// `keeping`: names to leave alone even though nothing links to them (what was just cut or copied).
    @discardableResult
    public func removeUnusedAttachments(of note: URL, keeping: Set<String> = []) -> [String] {
        guard let file = try? readNote(note) else { return [] }
        let used = Set(file.doc.attachmentNames.map { $0.lowercased() }).union(keeping.map { $0.lowercased() })
        var gone: [String] = []
        for name in attachments(of: note) where !used.contains(name.lowercased()) {
            if (try? trash(attachmentURL(name, of: note))) != nil { gone.append(name) }
        }
        return gone
    }
}
