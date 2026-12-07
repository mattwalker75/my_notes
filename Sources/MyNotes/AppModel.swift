// The app's state and everything the windows ask for: which tab and note are showing, making / renaming / moving /
// deleting things (through the core's NotesStore), saving the open note by itself, attached files, versions,
// backups. One instance for the whole app.
import SwiftUI
import AppKit
import MyNotesCore

enum Sheet: Identifiable {
    case newTab
    case newDirectory(parent: String)
    case newNote(parent: String)
    case rename(String)
    case tags(String)
    case link
    case versions
    case restore(URL, BackupInfo)

    var id: String {
        switch self {
        case .newTab: return "newTab"
        case .newDirectory(let p): return "newDirectory-\(p)"
        case .newNote(let p): return "newNote-\(p)"
        case .rename(let i): return "rename-\(i)"
        case .tags(let i): return "tags-\(i)"
        case .link: return "link"
        case .versions: return "versions"
        case .restore(let u, _): return "restore-\(u.path)"
        }
    }
}

/// A question with Cancel as the safe default.
@MainActor
enum Ask {
    static func confirm(_ title: String, _ text: String, button: String) -> Bool {
        let a = NSAlert()
        a.messageText = title; a.informativeText = text; a.alertStyle = .warning
        a.addButton(withTitle: "Cancel")
        a.addButton(withTitle: button).hasDestructiveAction = true
        return a.runModal() == .alertSecondButtonReturn
    }
}

@MainActor
final class AppModel: ObservableObject {
    let home: URL
    private let settingsStore: SettingsStore
    private(set) var store: NotesStore
    let editor = EditorController()

    @Published var settings: AppSettings { didSet { if settings != oldValue { settingsChanged(from: oldValue) } } }
    @Published private(set) var library: Library
    @Published var selectedTab: String?
    /// The row lit in the folder tree (a directory or a note).
    @Published var selected: String?
    @Published private(set) var openNoteID: String?
    @Published private(set) var openNote: NoteFile?
    @Published var expanded: Set<String> { didSet { if expanded != oldValue { settings.expanded = expanded.sorted() } } }
    @Published var query = ""
    @Published var sheet: Sheet?
    @Published var problem: String?
    @Published var notice: String?
    @Published private(set) var savedAt: Date?
    @Published private(set) var busy: String?
    @Published var focusSearch = 0

    private var saveWork: DispatchWorkItem?
    private var lastNoteInTab: [String: String] = [:]
    private var pictures: [String: NSImage] = [:]
    private var backupTimer: Timer?
    /// Set by tests: nothing is asked, the answer is yes.
    var confirm: (String, String, String) -> Bool = { Ask.confirm($0, $1, button: $2) }

    init(home: URL = Home.folder()) {
        self.home = home
        settingsStore = SettingsStore(home: home)
        let s = settingsStore.load()
        settings = s
        store = NotesStore(root: s.notesURL())
        try? store.prepare()
        library = store.load()
        expanded = Set(s.expanded)
        Theme.apply(s)
        if library.tabs.isEmpty, (try? FileManager.default.contentsOfDirectory(atPath: store.root.path))?.filter({ !$0.hasPrefix(".") }).isEmpty ?? true {
            // a brand-new notes folder starts with one tab, so there is somewhere to write
            _ = try? store.createTab(title: "Notes")
            library = store.load()
        }
        wireEditor()
        selectedTab = library.tabs.first { $0.id == s.lastTab }?.id ?? library.tabs.first?.id
        if let last = s.lastNote, library.node(last)?.kind == .note { open(last) }
    }

    private func wireEditor() {
        editor.standard = TextStandard(face: settings.standardFace, size: settings.standardSize, scale: Double(settings.noteZoom) / 100)
        editor.onChange = { [weak self] in self?.scheduleSave() }
        editor.onOpenFile = { [weak self] name in self?.preview(name) }
        editor.onOpenLink = { url in NSWorkspace.shared.open(url) }
        editor.onAttachFiles = { [weak self] urls in self?.attach(urls) }
        editor.onAttachPicture = { [weak self] data, ext in self?.attachPicture(data, ext: ext) }
        editor.pictureProvider = { [weak self] name in self?.picture(name) }
    }

    private func settingsChanged(from old: AppSettings) {
        try? settingsStore.save(settings)
        Theme.apply(settings)
        if old.standardFace != settings.standardFace || old.standardSize != settings.standardSize {
            saveNow()   // read at the old standard, then shown again at the new one
            let doc = editor.currentDoc()
            editor.standard = TextStandard(face: settings.standardFace, size: settings.standardSize, scale: Double(settings.noteZoom) / 100)
            if openNoteID != nil { editor.load(doc) }
        }
        if old.noteZoom != settings.noteZoom { editor.setScale(Double(settings.noteZoom) / 100) }
        if old.accent != settings.accent { editor.redraw() }
    }

    private func fail(_ error: Error) { problem = error.localizedDescription }

    /// Draws notes larger or smaller: `steps` of 10% up or down, or back to actual size with 0.
    func zoom(_ steps: Int) {
        let z = steps == 0 ? 100 : settings.noteZoom + steps * AppSettings.zoomStep
        settings.noteZoom = min(max(z, AppSettings.zoomRange.lowerBound), AppSettings.zoomRange.upperBound)
    }

    // MARK: - what is showing

    var currentTab: Node? { library.tabs.first { $0.id == selectedTab } ?? library.tabs.first }
    var openNoteNode: Node? { library.node(openNoteID) }
    var isSearching: Bool { !Search.words(query).isEmpty }
    var hits: [SearchHit] { Search.run(query, in: library) }

    /// Where a new note or directory goes: the selected directory, the directory of the selected note, or the tab.
    var targetContainer: Node? {
        if let sel = library.node(selected), library.tab(containing: sel.id)?.id == currentTab?.id {
            return sel.isContainer ? sel : library.parent(of: sel.id)
        }
        return currentTab
    }

    func reload() {
        library = store.load()
        if library.tabs.first(where: { $0.id == selectedTab }) == nil { selectedTab = library.tabs.first?.id }
        if let s = selected, library.node(s) == nil { selected = nil }
        if let o = openNoteID, library.node(o) == nil { openNoteID = nil; openNote = nil; settings.lastNote = nil }
        expanded = expanded.intersection(Set(library.all.map(\.id)))
    }

    func selectTab(_ id: String) {
        guard id != selectedTab else { return }
        if let tab = selectedTab, let open = openNoteID { lastNoteInTab[tab] = open }
        selectedTab = id
        settings.lastTab = id
        query = ""
        if let last = lastNoteInTab[id], library.node(last) != nil { open(last) } else { closeNote(); selected = nil }
    }

    func toggle(_ id: String) { if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) } }

    /// Shows an item where it is: its tab, the directories above it opened, a note opened.
    func reveal(_ id: String) {
        let trail = library.trail(to: id)
        guard let tab = trail.first, let node = trail.last else { return }
        query = ""
        if tab.id != selectedTab { if let t = selectedTab, let o = openNoteID { lastNoteInTab[t] = o }; selectedTab = tab.id; settings.lastTab = tab.id }
        for n in trail.dropFirst().dropLast() { expanded.insert(n.id) }
        if node.kind == .note { open(node.id) } else if node.kind == .directory { expanded.insert(node.id); selected = node.id } else { selected = nil }
    }

    // MARK: - the open note

    func open(_ id: String) {
        guard id != openNoteID else { selected = id; return }
        guard let node = library.node(id), node.kind == .note else { return }
        leaveOpenNote()
        do {
            let file = try store.readNote(node.url)
            openNote = file; openNoteID = id; selected = id; savedAt = file.modified
            pictures.removeAll()
            editor.showPictures = file.showPictures; editor.pictureWidth = file.pictureWidth
            editor.load(file.doc)
            settings.lastNote = id
        } catch { fail(error) }
    }

    func closeNote() {
        leaveOpenNote()
        openNoteID = nil; openNote = nil; settings.lastNote = nil
    }

    /// Saves the open note and removes attached files its text no longer points to (done on leaving a note, not while
    /// typing, so an undo can still bring a link back).
    func leaveOpenNote() {
        saveNow()
        if let url = openNoteNode?.url { store.removeUnusedAttachments(of: url) }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    /// Writes the open note now if anything changed.
    func saveNow() {
        saveWork?.cancel(); saveWork = nil
        guard let id = openNoteID, let node = library.node(id), var file = openNote else { return }
        let pictureChange = file.showPictures != editor.showPictures || file.pictureWidth != editor.pictureWidth
        guard editor.dirty || pictureChange else { return }
        let doc = editor.currentDoc()
        do {
            let body = doc.markup
            if try store.saveNote(node.url, body: body, showPictures: editor.showPictures, pictureWidth: editor.pictureWidth, keepVersions: settings.versionsToKeep) {
                savedAt = Date()
            }
            file.body = body; file.showPictures = editor.showPictures; file.pictureWidth = editor.pictureWidth
            openNote = file
            editor.markSaved(doc)
            updateNode(id) { $0.text = doc.plainText; $0.modified = self.savedAt }
        } catch { fail(error) }
    }

    private func updateNode(_ id: String, _ change: (inout Node) -> Void) {
        func walk(_ nodes: inout [Node]) -> Bool {
            for i in nodes.indices {
                if nodes[i].id == id { change(&nodes[i]); return true }
                if walk(&nodes[i].children) { return true }
            }
            return false
        }
        var tabs = library.tabs
        if walk(&tabs) { library.tabs = tabs }
    }

    func setShowPictures(_ on: Bool) {
        guard openNoteID != nil else { return }
        editor.showPictures = on
        editor.redraw(); saveNow()
        objectWillChange.send()
    }

    func setPictureWidth(_ width: Int) {
        guard openNoteID != nil else { return }
        editor.pictureWidth = min(max(width, NoteFile.pictureWidths.lowerBound), NoteFile.pictureWidths.upperBound)
        editor.redraw(); scheduleSaveOfSettings()
        objectWillChange.send()
    }

    private func scheduleSaveOfSettings() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    // MARK: - making, renaming, tags

    func createTab(_ title: String) {
        do {
            let url = try store.createTab(title: title)
            reload()
            if let t = library.tabs.first(where: { $0.url.lastPathComponent == url.lastPathComponent }) { selectTab(t.id) }
        } catch { fail(error) }
    }

    func createDirectory(_ title: String, in parentID: String) {
        guard let parent = library.node(parentID) else { return }
        do {
            let url = try store.createDirectory(title: title, in: parent.url)
            reload()
            expanded.insert(parentID)
            selected = library.all.first { $0.url.path == url.path }?.id
        } catch { fail(error) }
    }

    func createNote(_ title: String, in parentID: String) {
        guard let parent = library.node(parentID) else { return }
        do {
            let url = try store.createNote(title: title, in: parent.url)
            if settings.showPicturesInNewNotes { try store.saveNote(url, body: "", showPictures: true, pictureWidth: NoteFile.defaultPictureWidth, keepVersions: 0) }
            reload()
            expanded.insert(parentID)
            if let n = library.all.first(where: { $0.url.path == url.path }) {
                open(n.id)
                DispatchQueue.main.async { self.editor.focus() }
            }
        } catch { fail(error) }
    }

    func rename(_ id: String, to title: String) {
        guard let node = library.node(id), title.trimmingCharacters(in: .whitespacesAndNewlines) != node.title else { return }
        if id == openNoteID { saveNow() }
        do {
            _ = try store.rename(node.url, to: title)
            reload()
            if id == openNoteID, let n = library.node(id) { openNote?.title = n.title }
        } catch { fail(error) }
    }

    func setTags(_ id: String, _ tags: [String]) {
        guard let node = library.node(id) else { return }
        if id == openNoteID { saveNow() }
        do {
            try store.setTags(tags, of: node.url)
            reload()
            if id == openNoteID { openNote?.tags = Tags.clean(tags) }
        } catch { fail(error) }
    }

    func setColor(_ color: String, tab id: String) {
        guard let node = library.node(id) else { return }
        do { try store.setColor(color, ofTab: node.url); reload() } catch { fail(error) }
    }

    // MARK: - deleting, moving

    func delete(_ id: String) {
        guard let node = library.node(id) else { return }
        let inside = node.noteCount - (node.kind == .note ? 1 : 0) + node.directoryCount
        if node.isContainer && inside > 0 && !settings.allowDeletingWithData {
            problem = StoreError.notEmpty(title: node.title, kind: node.kind, notes: node.noteCount, directories: node.directoryCount).localizedDescription
            return
        }
        let what = node.kind == .tab ? "tab" : (node.kind == .directory ? "directory" : "note")
        var text = "It is moved to the Trash, where it stays until you empty the Trash."
        if node.isContainer && inside > 0 {
            var parts: [String] = []
            if node.noteCount > 0 { parts.append(node.noteCount == 1 ? "1 note" : "\(node.noteCount) notes") }
            if node.directoryCount > 0 { parts.append(node.directoryCount == 1 ? "1 directory" : "\(node.directoryCount) directories") }
            text = "It holds \(parts.joined(separator: " and ")), which go with it. " + text
        }
        guard confirm("Delete the \(what) “\(node.title)”?", text, "Delete") else { return }
        if let open = openNoteID, node.all.contains(where: { $0.id == open }) { closeNote() }
        do { try store.delete(node.url, allowNonEmpty: settings.allowDeletingWithData); reload() } catch { fail(error); reload() }
    }

    /// Moves a note or directory into a tab or directory, before one of the things there (nil = at the end).
    func move(_ id: String, into parentID: String, before: String? = nil) {
        guard id != parentID, let node = library.node(id), let parent = library.node(parentID), parent.isContainer, node.kind != .tab else { return }
        if openNoteID != nil { saveNow() }
        do {
            _ = try store.move(node.url, into: parent.url, before: before.flatMap { library.node($0)?.url.lastPathComponent })
            reload()
            if parent.kind == .directory { expanded.insert(parentID) }
        } catch { fail(error); reload() }
    }

    /// A drop on a row: onto a directory puts the item in it; onto a note puts it before that note.
    func drop(_ id: String, on targetID: String) {
        guard id != targetID, let target = library.node(targetID) else { return }
        if target.isContainer { move(id, into: targetID) }
        else if let parent = library.parent(of: targetID) { move(id, into: parent.id, before: targetID) }
    }

    func moveTab(_ id: String, before: String?) {
        guard let node = library.node(id), node.kind == .tab else { return }
        do { try store.moveTab(node.url, before: before.flatMap { library.node($0)?.url.lastPathComponent }); reload() } catch { fail(error) }
    }

    func sortByName(_ id: String) {
        guard let node = library.node(id) else { return }
        do { try store.sortByName(node.url); reload() } catch { fail(error) }
    }

    // MARK: - attached files

    func attach(_ urls: [URL]) {
        guard let note = openNoteNode else { return }
        var names: [String] = [], skipped = 0
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { skipped += 1; continue }
            do { names.append(try store.attach(url, to: note.url)) } catch { fail(error) }
        }
        editor.insertFiles(names)
        if skipped > 0 { notice = "Folders can't be attached, only files." }
    }

    func attachPicture(_ data: Data, ext: String) {
        guard let note = openNoteNode else { return }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        do { editor.insertFiles([try store.attach(data, named: "Pasted picture \(f.string(from: Date())).\(ext)", to: note.url)]) } catch { fail(error) }
    }

    func chooseFilesToAttach() {
        guard openNoteID != nil else { return }
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true; p.canChooseDirectories = false
        p.title = "Attach Files"; p.message = "The files are copied into the note. The originals stay where they are."; p.prompt = "Attach"
        guard p.runModal() == .OK else { return }
        editor.focus()
        attach(p.urls)
    }

    func attachmentURL(_ name: String, note id: String? = nil) -> URL? {
        guard let node = library.node(id ?? openNoteID) else { return nil }
        return store.attachmentURL(name, of: node.url)
    }

    private func picture(_ name: String) -> NSImage? {
        guard RichText.isPicture(name), let url = attachmentURL(name) else { return nil }
        if let cached = pictures[url.path] { return cached }
        guard let image = NSImage(contentsOf: url), image.size.width > 0 else { return nil }
        pictures[url.path] = image
        return image
    }

    func preview(_ name: String, note id: String? = nil) {
        guard let noteID = id ?? openNoteID, let url = attachmentURL(name, note: noteID) else { return }
        guard FileManager.default.fileExists(atPath: url.path) else { problem = "The file “\(name)” is no longer in this note's attachments folder."; return }
        Windows.showPreview(url, noteID: noteID, model: self)
    }

    /// Removes an attached file and its links from the note (asked first).
    func deleteAttachment(_ name: String, note id: String) -> Bool {
        guard let node = library.node(id) else { return false }
        guard confirm("Delete “\(name)” from this note?", "The file is moved to the Trash and its link is taken out of the note.", "Delete") else { return false }
        do {
            if id == openNoteID { editor.removeLinks(toFile: name); saveNow() }
            else {
                // a note that isn't open: its links are taken out of the file itself
                let file = try store.readNote(node.url)
                var doc = file.doc
                for i in doc.paras.indices { doc.paras[i].runs.removeAll { Doc.attachmentName($0.link)?.lowercased() == name.lowercased() } }
                try store.saveNote(node.url, body: doc.markup, showPictures: file.showPictures, pictureWidth: file.pictureWidth, keepVersions: settings.versionsToKeep)
                updateNode(id) { $0.text = doc.plainText }
            }
            try store.removeAttachment(name, of: node.url)
            return true
        } catch { fail(error); return false }
    }

    func download(_ url: URL) {
        let p = NSSavePanel()
        p.nameFieldStringValue = url.lastPathComponent; p.title = "Download a Copy"; p.prompt = "Save"
        p.message = "Saves a copy of this file wherever you choose. The note keeps its own."
        guard p.runModal() == .OK, let dest = p.url else { return }
        do {
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
            try FileManager.default.copyItem(at: url, to: dest)
        } catch { fail(error) }
    }

    // MARK: - versions

    var versions: [NoteVersion] { openNoteNode.map { store.versions(of: $0.url) } ?? [] }
    func versionText(_ v: NoteVersion) -> Doc { store.readVersion(v).doc }

    func restore(_ v: NoteVersion) {
        guard let node = openNoteNode else { return }
        saveNow()
        do {
            try store.restoreVersion(v, of: node.url, keepVersions: settings.versionsToKeep)
            let file = try store.readNote(node.url)
            openNote = file; savedAt = file.modified
            editor.load(file.doc)
            updateNode(node.id) { $0.text = file.doc.plainText; $0.modified = file.modified }
        } catch { fail(error) }
    }

    // MARK: - the notes folder

    func chooseNotesFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.directoryURL = store.root
        p.title = "Notes Folder"; p.prompt = "Use This Folder"
        p.message = "Choose the folder your notes are kept in. Notes already in another folder stay there; nothing is moved."
        guard p.runModal() == .OK, let url = p.url else { return }
        useNotesFolder(url)
    }

    func useNotesFolder(_ url: URL) {
        leaveOpenNote()
        openNoteID = nil; openNote = nil; selected = nil; lastNoteInTab = [:]
        let trash = store.trash
        store = NotesStore(root: url)
        store.trash = trash
        do { try store.prepare() } catch { fail(error) }
        settings.notesFolder = url.path
        settings.lastNote = nil
        library = store.load()
        selectedTab = library.tabs.first?.id
    }

    func showNotesFolder() { NSWorkspace.shared.activateFileViewerSelecting([store.root]) }
    func showInFinder(_ id: String) { if let n = library.node(id) { NSWorkspace.shared.activateFileViewerSelecting([n.url]) } }

    // MARK: - backup and restore

    /// Backs up one item (nil = everything) to a file the person chooses.
    func backUp(_ id: String?) {
        saveNow()
        let node = id.flatMap { library.node($0) }
        let p = NSSavePanel()
        p.nameFieldStringValue = Backup.suggestedName(title: node?.title)
        p.title = node == nil ? "Back Up Everything" : "Back Up “\(node!.title)”"; p.prompt = "Back Up"
        p.message = "A backup is an ordinary .zip file with the same folders inside as your notes folder."
        guard p.runModal() == .OK, let dest = p.url else { return }
        let root = store.root, item = node?.url ?? store.root
        busy = "Backing up…"
        Task.detached {
            let result = Result { try Backup.make(of: item, root: root, to: dest) }
            await MainActor.run {
                self.busy = nil
                switch result {
                case .success: self.notice = "The backup was saved as “\(dest.lastPathComponent)”."
                case .failure(let e): self.problem = "The backup could not be made. " + e.localizedDescription
                }
            }
        }
    }

    func chooseBackupToRestore() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.zip]; p.canChooseDirectories = false
        p.title = "Restore From a Backup"; p.prompt = "Open"
        p.message = "Choose a backup made by My Notes. You then choose where it goes; nothing is replaced."
        guard p.runModal() == .OK, let url = p.url else { return }
        do { sheet = .restore(url, try Backup.info(url)) } catch { fail(error) }
    }

    func restore(_ zip: URL, mode: RestoreMode) {
        leaveOpenNote()
        let root = store.root
        busy = "Restoring…"
        Task.detached {
            let result = Result { try Backup.restore(zip, into: root, mode: mode) }
            await MainActor.run {
                self.busy = nil
                self.reload()
                switch result {
                case .success(let r):
                    var s = r.notesRestored == 1 ? "1 note was restored." : "\(r.notesRestored) notes were restored."
                    if r.notesLeftAlone > 0 { s += r.notesLeftAlone == 1 ? " 1 note was already there and was left as it is." : " \(r.notesLeftAlone) notes were already there and were left as they are." }
                    self.notice = s
                    if let first = r.made.first, let n = self.library.all.first(where: { $0.url.standardizedFileURL.path == first.standardizedFileURL.path }) { self.reveal(n.id) }
                case .failure(let e): self.problem = e.localizedDescription
                }
            }
        }
    }

    var backupFolder: URL { settings.backupURL(home: home) }

    func chooseBackupFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.title = "Folder for Automatic Backups"; p.prompt = "Use This Folder"
        guard p.runModal() == .OK, let url = p.url else { return }
        settings.backupFolder = url.path
    }

    /// Runs the automatic backup when one is due; called at launch and every hour after.
    func startAutomaticBackups() {
        runAutomaticBackupIfDue()
        backupTimer?.invalidate()
        backupTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.runAutomaticBackupIfDue() }
        }
    }

    func runAutomaticBackupIfDue(force: Bool = false) {
        guard force || Backup.isDue(settings) else { return }
        saveNow()
        let root = store.root, folder = backupFolder, keep = settings.backupsToKeep
        Task.detached {
            let result = Result { try Backup.runAutomatic(root: root, folder: folder, keep: keep) }
            await MainActor.run {
                switch result {
                case .success(let url):
                    self.settings.lastAutoBackup = Date()
                    if force { self.notice = "The backup was saved as “\(url.lastPathComponent)”." }
                case .failure(let e): self.problem = "The automatic backup could not be made. " + e.localizedDescription
                }
            }
        }
    }

    var automaticBackups: [URL] { Backup.automatic(in: backupFolder) }
}
