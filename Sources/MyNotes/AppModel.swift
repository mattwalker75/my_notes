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
    /// A new link that goes to another note (the same sheet as `link`, opened at "Another note").
    case noteLink
    /// Change the link (or picture) at this place in the open note: its name and, for a web link, where it goes.
    case editLink(Int)
    case versions
    /// A new table: how many rows and columns.
    case newTable
    /// The rows and columns of the table at this place in the open note.
    case tableSize(Int)
    case restore(URL, BackupInfo)

    var id: String {
        switch self {
        case .newTab: return "newTab"
        case .newDirectory(let p): return "newDirectory-\(p)"
        case .newNote(let p): return "newNote-\(p)"
        case .rename(let i): return "rename-\(i)"
        case .tags(let i): return "tags-\(i)"
        case .link: return "link"
        case .noteLink: return "noteLink"
        case .editLink(let i): return "editLink-\(i)"
        case .versions: return "versions"
        case .newTable: return "newTable"
        case .tableSize(let i): return "tableSize-\(i)"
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
    @Published private(set) var library: Library {
        // a colour code that is gone (removed or renamed in Settings, or not in a notes folder chosen since) takes
        // its filter with it: nothing could be shown for it any more
        didSet { if case .colorCode(let name)? = filter, library.colorCode(named: name) == nil { filter = nil } }
    }
    @Published var selectedTab: String?
    /// The row lit in the folder tree (a directory or a note).
    @Published var selected: String?
    /// (Another note, or none: whatever could not be saved in the one before was given up by choice, see
    /// `leaveOpenNote`, so there is nothing left to try again.)
    @Published private(set) var openNoteID: String? { didSet { if openNoteID != oldValue { saveProblem = nil } } }
    @Published private(set) var openNote: NoteFile?
    @Published var expanded: Set<String> { didSet { if expanded != oldValue { settings.expanded = expanded.sorted() } } }
    @Published var query = "" { didSet { if oldValue.isEmpty && !query.isEmpty { saveNow() } } }
    /// The search option on (the button beside the search box, or a tag under a note's title clicked): the search
    /// results show every note with that colour code or tag, from every tab, narrowed by any words typed. Not a
    /// setting: it lasts until it is taken off, Esc is pressed or a note is opened.
    @Published var filter: SearchFilter? { didSet { if oldValue == nil && filter != nil { saveNow() } } }
    @Published var sheet: Sheet?
    @Published var problem: String?
    @Published var notice: String?
    @Published private(set) var savedAt: Date?
    @Published private(set) var busy: String?
    @Published var focusSearch = 0
    /// The pane Settings shows: "general", "appearance", "colours" or "backups".
    @Published var settingsPane = "general"
    /// The notes opened in the main window, in order, and which of them is showing: what Back and Forward retrace
    /// (for this run of the app only).
    /// The folder tree has the keys (it was clicked last, not the note): the arrow keys move through its rows.
    @Published var treeHasKeys = false
    /// The list of recent notes is showing (the clock button beside the search box).
    @Published var showingRecent = false
    @Published private(set) var visited: [String] = []
    @Published private(set) var visitedAt = -1
    private var retracing = false
    /// The notes open in windows of their own, by note id (`session(for:)`). Published, so the menus' note
    /// commands are on whenever a note is open anywhere (`anyNoteOpen`).
    @Published private(set) var sessions: [String: NoteSession] = [:]
    /// Why the open note could not be saved, while that lasts (nil once a save works, or there is nothing left to
    /// save). The line under the note's title says "Not saved yet" meanwhile, the app tries again by itself
    /// (`retryUnsaved`), and the question asked before the note is left gives this reason.
    @Published private(set) var saveProblem: String? { didSet { if saveProblem != oldValue { retryChanged() } } }
    /// How often a save that failed is tried again, in seconds (tests make it shorter).
    var retryEvery: TimeInterval = 30
    /// Runs while a note somewhere (here or in a window of its own) holds words that could not be saved.
    private var retryTimer: Timer?
    /// The app came back to the front: a save that failed is tried again then and there.
    private var activeWatch: NSObjectProtocol?
    /// The notes folder the app knew is not there (it was at launch): the window shows only a pane that says so
    /// (`MissingFolderPane`), and nothing is made, written or backed up until it is found, another is chosen or a
    /// new one is started there. nil while the notes folder is there.
    @Published private(set) var missingFolder: URL?
    /// When Look Again last found the folder still missing (said under the pane's buttons).
    @Published private(set) var lookedAgain: Date?
    /// Development hook only (`MYNOTES_UNSAVED`): every save fails with this reason, and no file is touched, so
    /// the "Not saved yet" line can be pictured.
    var pretendSavesFail: String?
    /// Development hook only (`MYNOTES_TAG_TYPED`): words the tags sheet starts with, as if typed and Return pressed,
    /// so the question about a tag that is nearly one there already can be pictured.
    var typedForPicture: String?
    /// The Mac refused the quick note shortcut (another app has it): Settings › General says so under its row.
    @Published private(set) var shortcutRefused = false
    /// Whether this copy of the app takes the quick note shortcut for the whole system. Never in a test, and never
    /// in a run that only takes pictures (it quits by itself and must not take the shortcut from the copy in use).
    let takesShortcut: Bool = !Home.isTesting && (ProcessInfo.processInfo.environment["MYNOTES_SNAP"] ?? "").isEmpty

    private var saveWork: DispatchWorkItem?
    private var lastNoteInTab: [String: String] = [:]
    private var pictures: [String: NSImage] = [:]
    private var backupTimer: Timer?
    /// The person has been told this run that automatic backups have stopped (told once when the trouble starts,
    /// and once more each time the app is started while it lasts; the hourly tries say nothing more).
    private var toldAboutBackupTrouble = false
    /// An automatic backup is being made and checked right now.
    private(set) var backingUp = false
    /// Whether automatic backups run by themselves. Never in a run that only takes pictures (it must not make a
    /// backup, or put a message over the picture).
    let runsAutomaticBackups: Bool = (ProcessInfo.processInfo.environment["MYNOTES_SNAP"] ?? "").isEmpty
    /// Set by tests: runs on a new automatic backup between making it and checking it (to damage it).
    var backupBeforeCheck: ((URL) throws -> Void)?
    /// Set by tests: nothing is asked, the answer is yes.
    var confirm: (String, String, String) -> Bool = { Ask.confirm($0, $1, button: $2) }

    init(home: URL = Home.folder()) {
        self.home = home
        settingsStore = SettingsStore(home: home)
        let s = settingsStore.load()
        settings = s
        store = NotesStore(root: s.notesURL())
        library = Library(root: store.root)
        expanded = Set(s.expanded)
        Theme.apply(s)
        wireEditor()
        if AppModel.folderIsMissing(store.root, known: s.knownNotesFolder) {
            // the folder the notes were in is not there (a disk not plugged in, moved or renamed in the Finder):
            // said in the window, and nothing is made or written in its place
            store.writesIDs = false
            store.mayMakeFolder = false
            missingFolder = store.root
        } else {
            startFolder()
        }
        activeWatch = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.retryUnsaved() }
        }
        useQuickNoteShortcut()
    }

    /// The notes folder in the settings is the one the app knew, and it is not there now. (Not known — the first
    /// launch, or a settings file from before Dec 15 2026 — is never missing: it is made, as it always was.)
    static func folderIsMissing(_ root: URL, known: String?) -> Bool {
        guard let known, !known.isEmpty, Paths.same(URL(fileURLWithPath: (known as NSString).expandingTildeInPath, isDirectory: true), root) else { return false }
        return !isFolder(root)
    }

    static func isFolder(_ url: URL) -> Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &folder) && folder.boolValue
    }

    /// Opens the notes folder in the settings as at launch: made when it is not there yet (with one tab), loaded,
    /// remembered as the known folder, and the tab and note that were showing shown again.
    private func startFolder() {
        let foreign = NotesStore.kind(of: store.root) == .somethingElse
        // a folder of other things (a wrong path in settings.json) is shown as empty and left exactly as it is
        store.writesIDs = !foreign
        if !foreign { try? store.prepare() }
        library = foreign ? Library(root: store.root) : store.load()
        if library.tabs.isEmpty, (try? FileManager.default.contentsOfDirectory(atPath: store.root.path))?.filter({ !$0.hasPrefix(".") }).isEmpty ?? true {
            // a brand-new notes folder starts with one tab, so there is somewhere to write
            _ = try? store.createTab(title: "Notes")
            library = store.load()
        }
        if !foreign, AppModel.isFolder(store.root) { rememberFolder() }
        selectedTab = library.tabs.first { $0.id == settings.lastTab }?.id ?? library.tabs.first?.id
        if let last = settings.lastNote, library.node(last)?.kind == .note { open(last) }
        if foreign { problem = "The notes folder in Settings (\(store.root.path)) holds other things and is not a My Notes folder, so nothing in it was touched. Choose your notes folder in Settings › General." }
    }

    /// The notes folder now in use is the known one (`AppSettings.knownNotesFolder`).
    private func rememberFolder() {
        if settings.knownNotesFolder != store.root.path { settings.knownNotesFolder = store.root.path }
    }

    private func wireEditor() {
        editor.standard = TextStandard(face: settings.standardFace, size: settings.standardSize, scale: Double(settings.noteZoom) / 100)
        editor.showEndOfNote = settings.showEndOfNote
        editor.onChange = { [weak self] in self?.scheduleSave() }
        editor.onOpenFile = { [weak self] name in self?.preview(name) }
        editor.onOpenLink = { [weak self] url in self?.follow(url) }
        editor.noteTitle = { [weak self] id in self?.noteTitle(id) }
        editor.itemKind = { [weak self] id in self?.library.node(id)?.kind }
        editor.onAttachFiles = { [weak self] urls in self?.attach(urls) }
        editor.onAttachPicture = { [weak self] data, ext in self?.attachPicture(data, ext: ext) }
        editor.pictureProvider = { [weak self] name in self?.picture(name) }
        editor.onEditLink = { [weak self] index in self?.sheet = .editLink(index) }
        editor.onTableSize = { [weak self] index in self?.sheet = .tableSize(index) }
        editor.noteFolder = { [weak self] in self?.openNoteNode?.url.standardizedFileURL.path }
        editor.onPasteFromNote = { [weak self] doc, source in self?.bringAlong(doc, from: source) ?? doc }
    }

    private func settingsChanged(from old: AppSettings) {
        try? settingsStore.save(settings)
        Theme.apply(settings)
        if old.standardFace != settings.standardFace || old.standardSize != settings.standardSize {
            saveNow()
            // the same text shown by the new standard; what a failed save left unsaved is still to be saved
            editor.setStandard(TextStandard(face: settings.standardFace, size: settings.standardSize, scale: Double(settings.noteZoom) / 100))
        }
        if old.showEndOfNote != settings.showEndOfNote { editor.showEndOfNote = settings.showEndOfNote }
        if old.noteZoom != settings.noteZoom { editor.setScale(Double(settings.noteZoom) / 100) }
        if old.accent != settings.accent || old.theme != settings.theme { editor.redraw() }
        for s in sessions.values { s.settingsChanged(from: old) }
        if old.quickNoteShortcut != settings.quickNoteShortcut { useQuickNoteShortcut() }
    }

    // MARK: - quick notes

    /// Puts the quick note shortcut of the settings in place for the whole system (the one before is let go).
    private func useQuickNoteShortcut() {
        guard takesShortcut else { return }
        GlobalShortcut.shared.action = { [weak self] in if let self { QuickNoteWindow.show(model: self) } }
        shortcutRefused = !GlobalShortcut.shared.use(settings.quickNoteShortcut)
    }

    /// Development hook only (`MYNOTES_SHORTCUT_TAKEN=1`): Settings shows the line said when another app has the
    /// shortcut, so it can be pictured.
    func pretendShortcutTaken() { shortcutRefused = true }

    /// Opens the Quick Note window in front of whatever app is in use.
    func showQuickNote() { QuickNoteWindow.show(model: self) }

    /// Where a quick note goes, as the window says it: the tab's name (from what the window already holds).
    var quickNotePlace: String { QuickNote.placeName(chosen: settings.quickNoteTab, in: library) }

    /// Saves what was typed in the Quick Note window as an ordinary note in its tab (Settings › General; the tab
    /// named Quick Notes is made when needed). Returns why it could not be saved, in plain words, or nil when it was
    /// (or nothing was typed: then nothing is made). What is typed in an open note is saved first, as before
    /// anything else that writes notes; the note open in the main window stays as it is, and the folder tree shows
    /// the new note.
    func saveQuickNote(_ text: String) -> String? {
        guard QuickNote.split(text) != nil else { return nil }
        // (also when it went away after launch, which the window has not noticed yet: loading the tree again then
        // would empty it and close the open note, so nothing is touched)
        if missingFolder != nil || !AppModel.isFolder(store.root) { return "Your notes folder is not where it was, so the note was not saved. Open My Notes to look for it." }
        if !store.writesIDs { return "The notes folder in Settings holds other things and is not a My Notes folder, so nothing was written there. Choose your notes folder in Settings › General." }
        saveEverything()
        do {
            try store.addQuickNote(text, toTab: settings.quickNoteTab, showPictures: settings.showPicturesInNewNotes)
            reload()
            return nil
        } catch {
            // (the tab may have been made before the note failed; but a folder that went away half-way is not
            // loaded again, or the tree would empty and the open note close)
            if AppModel.isFolder(store.root) { reload() }
            return "The note could not be saved. \(error.localizedDescription)"
        }
    }

    private func fail(_ error: Error) { problem = error.localizedDescription }

    /// Draws notes larger or smaller: `steps` of 10% up or down, or back to actual size with 0.
    func zoom(_ steps: Int) {
        let z = steps == 0 ? 100 : settings.noteZoom + steps * AppSettings.zoomStep
        settings.noteZoom = min(max(z, AppSettings.zoomRange.lowerBound), AppSettings.zoomRange.upperBound)
    }

    /// Closes the folder tree so the note has the whole window, or opens it again (the grip on the line, ⌃⌘S).
    func toggleFolders() {
        settings.foldersHidden.toggle()   // the window slides the folders away or back (FoldersController)
    }

    // MARK: - what is showing

    var currentTab: Node? { library.tabs.first { $0.id == selectedTab } ?? library.tabs.first }
    var openNoteNode: Node? { library.node(openNoteID) }
    var isSearching: Bool { filter != nil || !Search.words(query).isEmpty }
    /// Words are typed in the search box (with or without a filter).
    var isSearchingWords: Bool { !Search.words(query).isEmpty }
    var hits: [SearchHit] { filter.map { Search.run(query, filter: $0, in: library) } ?? Search.run(query, in: library) }

    /// Shows every note with that colour code or tag (nil = all notes again: the filter is taken off). The search
    /// box takes the keys, so words typed narrow the list and Esc puts it away — and nothing typed can go into the
    /// note hidden under the results.
    func showFiltered(_ filter: SearchFilter?) {
        self.filter = filter
        if filter != nil { focusSearch += 1 }
    }

    /// Esc in the search box: the words and the filter are put away, and the note shows again.
    func endSearch() { query = ""; filter = nil }

    /// The tags in use on notes, alphabetical, with how many notes have each (the button beside the search box).
    var noteTags: [TagUse] { Tags.inUse(library, notesOnly: true) }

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
        // notes in windows of their own: a note that is gone takes its window with it, the others show what
        // their files say now (tags, and text changed from outside)
        for (id, s) in sessions {
            if let node = library.node(id), node.kind == .note {
                s.refresh()
                Windows.retitle(key: Windows.noteKey(id), node.title)   // (it may just have been renamed)
            } else {
                Windows.close(key: Windows.noteKey(id)); sessions[id] = nil
            }
        }
    }

    func selectTab(_ id: String) {
        guard id != selectedTab else { return }
        // the open note is remembered for the tab it is IN: it may have been moved to another one since it was
        // opened, and a tab must not go on reopening a note that is no longer its own
        if let open = openNoteID, let home = library.tab(containing: open)?.id { lastNoteInTab[home] = open }
        let last = lastNoteInTab[id].flatMap { library.tab(containing: $0)?.id == id ? $0 : nil }
        if last == nil || last != openNoteID {
            // (the note can refuse to be left: it could not be saved, and the person chose to stay on it)
            guard closeNote() else { return }
        }
        selectedTab = id
        settings.lastTab = id
        query = ""; filter = nil
        if let last { open(last) } else { selected = nil }
    }

    func toggle(_ id: String) { if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) } }

    // MARK: - the keys in the folder tree

    enum TreeKey { case up, down, left, right, open }

    /// The rows the folder tree shows now, top to bottom (what is in a closed directory is not among them).
    var visibleRows: [Node] {
        func rows(_ nodes: [Node]) -> [Node] { nodes.flatMap { n in [n] + (n.isContainer && expanded.contains(n.id) ? rows(n.children) : []) } }
        return rows(currentTab?.children ?? [])
    }

    /// An arrow key or Return while the folder tree has the keys, as in the Finder's lists: ↓ and ↑ go to the row
    /// below and above (a note is opened as it is reached, like a click on it); → opens a directory, and on an
    /// open one goes into it; ← closes a directory, and otherwise goes to the directory the row is in; Return
    /// opens or closes a directory, and on a note puts the insertion point in the note. False when the key did
    /// nothing here.
    @discardableResult
    func treeKey(_ key: TreeKey) -> Bool {
        let rows = visibleRows
        guard !rows.isEmpty else { return false }
        let at = rows.firstIndex { $0.id == selected }
        func go(_ node: Node) { if node.kind == .note { open(node.id) } else { selected = node.id } }
        switch key {
        case .down: go(rows[at.map { min($0 + 1, rows.count - 1) } ?? 0])
        case .up: go(rows[at.map { max($0 - 1, 0) } ?? rows.count - 1])
        case .right:
            guard let at, rows[at].isContainer else { return false }
            if !expanded.contains(rows[at].id) { expanded.insert(rows[at].id) } else if let first = rows[at].children.first { go(first) }
        case .left:
            guard let at else { return false }
            if rows[at].isContainer, expanded.contains(rows[at].id) { expanded.remove(rows[at].id) }
            else if let parent = library.parent(of: rows[at].id), parent.kind == .directory { selected = parent.id }
            else { return false }
        case .open:
            guard let at else { return false }
            if rows[at].isContainer { toggle(rows[at].id) } else { open(rows[at].id); editor.focus() }
        }
        return true
    }

    /// Shows an item where it is: its tab, the directories above it opened, a note opened.
    func reveal(_ id: String) {
        let trail = library.trail(to: id)
        guard let tab = trail.first, let node = trail.last else { return }
        // a note in another tab: the open note is left before that tab is shown, so a note that can't be saved and
        // stays open (the person chose Cancel) stays under its own tab. (Checked in the Dec 13 2026 review: the
        // other tab was shown with the note still open in it.)
        if node.kind == .note, node.id != openNoteID, tab.id != selectedTab { guard closeNote() else { return } }
        query = ""; filter = nil
        if tab.id != selectedTab { if let t = selectedTab, let o = openNoteID { lastNoteInTab[t] = o }; selectedTab = tab.id; settings.lastTab = tab.id }
        for n in trail.dropFirst().dropLast() { expanded.insert(n.id) }
        if node.kind == .note { open(node.id) } else if node.kind == .directory { expanded.insert(node.id); selected = node.id } else { selected = nil }
    }

    // MARK: - the open note

    func open(_ id: String) {
        // a note opened while search results show is shown: the results would hide it, and typing would go into
        // a note nobody can see
        if !query.isEmpty || filter != nil, library.node(id)?.kind == .note { query = ""; filter = nil }
        guard id != openNoteID else { selected = id; return }
        guard let node = library.node(id), node.kind == .note else { return }
        guard leaveOpenNote() else { return }
        sessions[id]?.saveNow()   // what its own window has typed is in the file before it is read here
        do {
            let file = try store.readNote(node.url)
            openNote = file; openNoteID = id; selected = id; savedAt = file.modified
            pictures.removeAll()
            editor.showPictures = file.showPictures; editor.pictureWidth = file.pictureWidth
            editor.load(file.doc)
            settings.lastNote = id
            if !retracing { remember(id) }
        } catch { fail(error) }
    }

    /// The notes changed most recently, newest first: the clock button beside the search box, Go › Recent Notes,
    /// and the item by the clock all show this list.
    func recentNotes(_ count: Int = 10) -> [Node] { MenuBarPanel.recent(library, count: count) }

    /// Where a note is, in words: "My work › project 1".
    func place(of id: String) -> String { library.trail(to: id).dropLast().map(\.title).joined(separator: " › ") }

    // MARK: - links between notes, and the way back

    /// The name of the note with that id (nil when there is none: it was deleted).
    func noteTitle(_ id: String) -> String? {
        guard let n = library.node(id), n.kind == .note else { return nil }
        return n.title
    }

    /// A link was clicked: one to another note opens that note here, in its tab with its directories opened;
    /// any other goes to the Mac (the browser, Mail…).
    func follow(_ url: URL) {
        guard let id = Doc.noteID(url.absoluteString) else { NSWorkspace.shared.open(url); return }
        guard noteTitle(id) != nil else {
            problem = "The note this link goes to is no longer there. If it was deleted and is still in the Trash, putting it back makes the link work again."
            return
        }
        reveal(id)
        // (clicked in a note's own reading window: the main window, where the note now is, comes forward)
        if let main = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" }), !main.isKeyWindow { main.makeKeyAndOrderFront(nil) }
    }

    /// The notes a link can go to, for the list in the link sheet: with nothing typed, the most recently changed;
    /// otherwise those with every word typed in their name (first) or their text. The open note is left out.
    func notesToLink(matching words: String, limit: Int = 30, from: String? = nil) -> [Node] {
        let own = from ?? openNoteID
        func usable(_ n: Node) -> Bool { n.kind == .note && n.id != own && !n.id.hasPrefix("unreadable:") }
        if Search.words(words).isEmpty {
            return Array(library.all.filter(usable).sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }.prefix(limit))
        }
        var byID: [String: Node] = [:]
        for n in library.all where usable(n) { byID[n.id] = n }
        return Array(Search.run(words, in: library, limit: 200).compactMap { byID[$0.id] }.prefix(limit))
    }

    /// Right-click a note › Copy Link to This Note: pasted into any note it is a link to this one (in another app,
    /// just the note's name).
    func copyLink(to id: String) {
        guard let title = noteTitle(id) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.declareTypes([.string, NoteTextView.markupType, NoteTextView.sourceType], owner: nil)
        pb.setString(title, forType: .string)
        pb.setString(Doc(paras: [Para(runs: [Run(title, link: Doc.noteLink(id))])]).markup, forType: NoteTextView.markupType)
        pb.setString("", forType: NoteTextView.sourceType)
        notice = "A link to “\(title)” was copied. Paste it into any note."
    }

    private func remember(_ id: String) {
        if visitedAt >= 0, visitedAt < visited.count, visited[visitedAt] == id { return }
        var list = Array(visited.prefix(visitedAt + 1)) + [id]
        if list.count > 100 { list.removeFirst(list.count - 100) }
        visited = list
        visitedAt = list.count - 1
    }

    var canGoBack: Bool { visitedAt > 0 }
    var canGoForward: Bool { visitedAt >= 0 && visitedAt < visited.count - 1 }
    /// Back to the note that was open before this one (after following a link, for one), and forward again.
    func goBack() { retrace(-1) }
    func goForward() { retrace(1) }

    private func retrace(_ step: Int) {
        var i = visitedAt + step
        // (a note deleted since is stepped over)
        while i >= 0, i < visited.count, noteTitle(visited[i]) == nil { i += step }
        guard i >= 0, i < visited.count else { return }
        retracing = true
        reveal(visited[i])
        retracing = false
        if openNoteID == visited[i] { visitedAt = i }
    }

    /// Closes the open note. False when it could not be saved and the person chose to stay on it (see
    /// `leaveOpenNote`); a note that is being deleted is closed without asking.
    @discardableResult
    func closeNote(asking: Bool = true) -> Bool {
        guard leaveOpenNote(asking: asking) else { return false }
        openNoteID = nil; openNote = nil; settings.lastNote = nil
        return true
    }

    /// Saves the open note and removes attached files its text no longer points to (done on leaving a note, not while
    /// typing, so an undo can still bring a link back).
    ///
    /// When the note cannot be saved, the words exist only in the window, so the person is asked before it is
    /// left: false = they chose to stay on it (nothing typed is given up without being asked; found in the
    /// Dec 13 2026 review: another note was simply opened over them). Everything that leaves the open note
    /// stops when this says false.
    @discardableResult
    func leaveOpenNote(asking: Bool = true) -> Bool {
        guard let id = openNoteID else { return true }
        guard saveNow(telling: false) else {
            guard asking else { return true }
            guard askToLeave(openNote?.title, saveProblem) else { return false }
            // given up by choice. Its attached files are left alone: after a failed save the file on disk doesn't
            // know the newest links, and the files just attached would look unused
            return true
        }
        // still being written in a window of its own: an undo there can bring a link back, so its files stay
        // until that window is done with it
        if sessions[id]?.editing == true { return true }
        removeUnusedAttachments(ofNote: id)
        return true
    }

    /// The question asked before a note that could not be saved is left (the main window's note, or one in a
    /// window of its own). Cancel is the safe answer: the note stays open with the words in it.
    func askToLeave(_ title: String?, _ reason: String?) -> Bool {
        // While the question is up, its own window is the one in front, so the window it asks about stops being
        // that and would save at once (`Windows.watchWindowsInFront`): a save that fails again and would say so
        // after the question. Checked in the Dec 13 2026 review: a question, then a message about the same thing.
        asking = true
        defer { asking = false }
        return confirm(AppModel.unsavedTitle(title), AppModel.unsavedText(reason), "Leave Anyway")
    }
    /// The question about a note that can't be saved is on the screen (`askToLeave`).
    private(set) var asking = false
    static func unsavedTitle(_ title: String?) -> String { "“\(title ?? "This note")” could not be saved" }
    static func unsavedText(_ reason: String?) -> String {
        (reason.map { $0.hasSuffix(".") ? $0 + " " : $0 + ". " } ?? "")
            + "If you leave it now, what you typed since it was last saved is lost. Cancel keeps it open, so you can copy your words somewhere safe."
    }

    /// Removes the attached files a note's text (as saved) no longer links to. Only for a note that has just been
    /// left, in the main window or in its own.
    func removeUnusedAttachments(ofNote id: String) {
        guard let url = library.node(id)?.url else { return }
        // what was just cut or copied from this note keeps its files: a paste may still bring them back or move them
        var keeping = Set<String>()
        if let clip = NoteTextView.clipboard(), clip.source == url.standardizedFileURL.path { keeping = Doc.parse(clip.markup).attachmentNames }
        store.removeUnusedAttachments(of: url, keeping: keeping)
    }

    // MARK: - notes in windows of their own

    /// The note in a window of its own (made when there is none yet; one per note). nil when it is not a note.
    func session(for id: String) -> NoteSession? {
        if let s = sessions[id] { return s }
        guard let node = library.node(id), node.kind == .note else { return nil }
        let s = NoteSession(noteID: id, model: self)
        sessions[id] = s
        return s
    }

    /// That window was closed: what was typed in it is saved, and the note is no longer open there.
    func endSession(_ id: String) {
        sessions[id]?.leave()
        sessions[id] = nil
        retryChanged()   // what could not be saved there was given up with the window
    }

    /// Saves everything typed anywhere: the main window's note and every note being written in its own window.
    /// False when one of them could not be written.
    @discardableResult
    func saveEverything() -> Bool {
        var ok = saveNow()
        for s in sessions.values where !s.saveNow() { ok = false }
        return ok
    }

    /// The app is quitting: every note is left as when its window is closed. False when a note could not be
    /// saved and the person chose to stay (the app then does not quit).
    @discardableResult
    func leaveEverything() -> Bool {
        // the windows of their own are asked first: leaving the main window's note removes its unused attached files,
        // so it is left only once nothing can call the quitting off (checked in the Dec 13 2026 review)
        for s in sessions.values { guard s.mayClose() else { return false } }
        guard leaveOpenNote() else { return false }
        for s in sessions.values { s.leave() }
        return true
    }

    /// A note is open somewhere: in the main window or in a window of its own (the File menu's note commands).
    var anyNoteOpen: Bool { openNoteID != nil || !sessions.isEmpty }

    /// A note was saved in its own window: the tree and search know its new text, and when the same note is open
    /// in the main window, that shows it too, at the place it was at. (Nothing typed there can be waiting: a
    /// window saves the moment it stops being the one in front. If something is, it stays and is saved next.)
    func saved(inItsOwnWindow id: String, doc: Doc, showPictures: Bool, pictureWidth: Int) {
        let when = Date()
        if id == openNoteID, !editor.dirty {
            openNote?.body = doc.markup; openNote?.showPictures = showPictures; openNote?.pictureWidth = pictureWidth
            if editor.showPictures != showPictures || editor.pictureWidth != pictureWidth || editor.currentDoc() != doc {
                if editor.showPictures != showPictures { pictures.removeAll() }
                editor.showPictures = showPictures; editor.pictureWidth = pictureWidth
                editor.show(doc)
            }
            savedAt = when
        }
        // (that window is not told to look at its file again: it has just written it)
        updateNode(id, tellingItsWindow: false) { $0.text = doc.plainText; $0.modified = when }
    }

    /// A note's file was written without an editor (an earlier version put back from the note's own window): the
    /// tree, search and the main window, when the note is open there, take what the file says now.
    func changedOnDisk(_ id: String) {
        guard let node = library.node(id), node.kind == .note, let file = try? store.readNote(node.url) else { return }
        if id == openNoteID {
            openNote = file; savedAt = file.modified
            editor.showPictures = file.showPictures; editor.pictureWidth = file.pictureWidth
            editor.show(file.doc)
        }
        updateNode(id) { $0.text = file.doc.plainText; $0.modified = file.modified }
    }

    /// The note the menus' note commands are for: the one in the window in front when that is a note's own
    /// window, else the main window's.
    var frontNoteID: String? { Windows.sessionInFront(self)?.noteID ?? openNoteID }

    /// Where the menus' writing commands go (Format ›, Add a Link…): the note being written in the window in
    /// front. nil while the window in front is a note that is only being read: there is nothing to change there;
    /// nil too while the Help window is in front, so a key pressed there never changes the note behind it.
    var frontHost: (any NoteHost)? {
        if Windows.front() is HelpNSWindow { return nil }
        guard let s = Windows.sessionInFront(self) else { return self }
        return s.editing ? s : nil
    }

    /// Does one of the Format menu's changes in the note in front, or says (with the Mac's sound) that it can't.
    func format(_ change: (EditorController) -> Void) {
        guard let host = frontHost else { NSSound.beep(); return }
        change(host.editor)
    }

    /// Text pasted from another note: each attached file it links to is copied into the open note, and the link is
    /// pointed at the copy. A file that is no longer there keeps its (dead) link, which says so when clicked.
    func bringAlong(_ doc: Doc, from source: String, into target: Node? = nil) -> Doc {
        guard let note = target ?? openNoteNode, note.url.standardizedFileURL.path != source else { return doc }
        let from = URL(fileURLWithPath: source, isDirectory: true)
        var out = doc, copied: [String: String] = [:]
        for i in out.paras.indices {
            for j in out.paras[i].runs.indices {
                guard let name = Doc.attachmentName(out.paras[i].runs[j].link) else { continue }
                if copied[name] == nil, let new = try? store.attach(store.attachmentURL(name, of: from), to: note.url) { copied[name] = new }
                if let new = copied[name] {
                    if out.paras[i].runs[j].text == name { out.paras[i].runs[j].text = new }
                    out.paras[i].runs[j].link = Doc.attachmentLink(new)
                }
            }
        }
        return out
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    /// Writes the open note now if anything changed. False when it could not be written; the person is told why
    /// the first time (not again while the same trouble lasts: the app keeps trying by itself and the line under
    /// the title says so), unless the caller asks them itself (`telling: false`, when a note is being left).
    @discardableResult
    func saveNow(telling: Bool = true) -> Bool {
        saveWork?.cancel(); saveWork = nil
        guard let id = openNoteID, let node = library.node(id), var file = openNote else { saveProblem = nil; return true }
        let pictureChange = file.showPictures != editor.showPictures || file.pictureWidth != editor.pictureWidth
        if let why = pretendSavesFail { return failedSave(why, telling: telling) }
        guard editor.dirty || pictureChange else { saveProblem = nil; return true }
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
            saveProblem = nil
            return true
        } catch {
            return failedSave(error.localizedDescription, telling: telling)
        }
    }

    private func failedSave(_ why: String, telling: Bool) -> Bool {
        // the message window only for the first failure: while the trouble lasts, every retry fails the same way
        if telling && saveProblem == nil { problem = why }
        saveProblem = why
        return false
    }

    // MARK: - trying again

    /// Tries again to save every note whose last save failed: the main window's and those in windows of their
    /// own. Nothing else is saved (typing saves by itself). Run every `retryEvery` seconds while such a note is
    /// open, and when the app comes back to the front. Not while the question about leaving such a note is up.
    func retryUnsaved() {
        guard !asking else { return }
        if saveProblem != nil { saveNow() }
        for s in sessions.values where s.saveProblem != nil { s.saveNow() }
    }

    /// The timer for `retryUnsaved` runs exactly while some note could not be saved.
    var retrying: Bool { retryTimer != nil }

    /// A note here or in a window of its own started or stopped holding words that could not be saved.
    func retryChanged() {
        let needed = saveProblem != nil || sessions.values.contains { $0.saveProblem != nil }
        if needed, retryTimer == nil {
            retryTimer = Timer.scheduledTimer(withTimeInterval: retryEvery, repeats: true) { [weak self] t in
                MainActor.assumeIsolated {
                    guard let self else { t.invalidate(); return }
                    self.retryUnsaved()
                }
            }
        } else if !needed, let t = retryTimer {
            t.invalidate(); retryTimer = nil
        }
    }

    private func updateNode(_ id: String, tellingItsWindow: Bool = true, _ change: (inout Node) -> Void) {
        func walk(_ nodes: inout [Node]) -> Bool {
            for i in nodes.indices {
                if nodes[i].id == id { change(&nodes[i]); return true }
                if walk(&nodes[i].children) { return true }
            }
            return false
        }
        var tabs = library.tabs
        if walk(&tabs) { library.tabs = tabs }
        // the same note in a window of its own shows what was just written
        if tellingItsWindow { sessions[id]?.refresh() }
    }

    /// Format › Untick Every Box: the open note's checklist is ready to be used again. Says what happened, and
    /// that Undo puts the ticks back.
    func untickEveryBox() {
        guard openNoteID != nil else { return }
        notice = AppModel.untickNotice(editor.untickEveryBox())
    }

    static func untickNotice(_ n: Int) -> String {
        n == 0 ? "No boxes are ticked in this note." : (n == 1 ? "1 box was unticked. Undo (⌘Z) puts the tick back." : "\(n) boxes were unticked. Undo (⌘Z) puts the ticks back.")
    }

    func setShowPictures(_ on: Bool) {
        guard openNoteID != nil else { return }
        editor.showPictures = on
        editor.redraw(); saveNow()
        objectWillChange.send()
        editor.objectWillChange.send()   // the formatting bar watches the editor: its picture button and size control
    }

    func setPictureWidth(_ width: Int) {
        guard openNoteID != nil else { return }
        editor.pictureWidth = min(max(width, NoteFile.pictureWidths.lowerBound), NoteFile.pictureWidths.upperBound)
        editor.redraw(); scheduleSaveOfSettings()
        objectWillChange.send()
        editor.objectWillChange.send()
    }

    private func scheduleSaveOfSettings() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    // MARK: - making, renaming, tags

    /// Why a tab can't have this name (nil = it can): another tab already has it. `except` = the tab being renamed.
    /// Asked for every key typed in a name box, so it is answered from what the window already holds, never from
    /// the disk (the store checks the disk itself when the tab is really made or renamed).
    func tabNameProblem(_ title: String, except id: String? = nil) -> String? {
        let key = NotesStore.nameKey(title)
        guard !key.isEmpty, let taken = library.tabs.first(where: { $0.id != id && NotesStore.nameKey($0.title) == key }) else { return nil }
        return StoreError.tabNameTaken(taken.title).localizedDescription
    }

    /// Why a directory or note can't have this name in that place (nil = it can): another one of the same kind there
    /// already has it. `except` = the item being renamed. Answered from what the window holds, like the tabs' check.
    func nameProblem(_ title: String, kind: NodeKind, in parentID: String?, except id: String? = nil) -> String? {
        let key = NotesStore.nameKey(title)
        guard !key.isEmpty, kind != .tab, let parent = library.node(parentID),
              let taken = parent.children.first(where: { $0.kind == kind && $0.id != id && NotesStore.nameKey($0.title) == key }) else { return nil }
        return StoreError.nameTaken(kind: kind, title: taken.title, place: parent.title).localizedDescription
    }

    /// Puts a tab just after another one.
    func moveTab(_ id: String, after target: String) {
        let others = library.tabs.filter { $0.id != id }
        let next = others.firstIndex { $0.id == target }.flatMap { $0 + 1 < others.count ? others[$0 + 1].id : nil }
        moveTab(id, before: next)
    }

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
            selected = library.all.first { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }?.id
        } catch { fail(error) }
    }

    func createNote(_ title: String, in parentID: String) {
        guard let parent = library.node(parentID) else { return }
        do {
            let url = try store.createNote(title: title, in: parent.url)
            if settings.showPicturesInNewNotes { try store.saveNote(url, body: "", showPictures: true, pictureWidth: NoteFile.defaultPictureWidth, keepVersions: 0) }
            reload()
            expanded.insert(parentID)
            if let n = library.all.first(where: { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }) {
                open(n.id)
                DispatchQueue.main.async { self.editor.focus() }
            }
        } catch { fail(error) }
    }

    func rename(_ id: String, to title: String) {
        guard let node = library.node(id), title.trimmingCharacters(in: .whitespacesAndNewlines) != node.title else { return }
        saveEverything()
        do {
            _ = try store.rename(node.url, to: title)
            reload()
            if id == openNoteID, let n = library.node(id) { openNote?.title = n.title }
        } catch { fail(error) }
    }

    /// Makes a copy of a note or directory right after it ("… copy"). A copied note is opened, ready to be worked
    /// on (and renamed by typing over its title); a copied directory is selected.
    func duplicate(_ id: String) {
        guard let node = library.node(id), node.kind != .tab else { return }
        saveEverything()
        do {
            let url = try store.duplicate(node.url)
            reload()
            guard let copy = library.all.first(where: { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }) else { return }
            if copy.kind == .note { open(copy.id) } else { selected = copy.id }
        } catch { fail(error); reload() }
    }

    func setTags(_ id: String, _ tags: [String]) {
        guard let node = library.node(id) else { return }
        saveEverything()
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

    // MARK: - colour codes

    /// The colour codes notes can be marked with, in the person's order.
    var colorCodes: [ColorCode] { library.colorCodes }

    /// The colour code a note is marked with (nil for none, for a name the list no longer has, and for a directory).
    func colorCode(of node: Node) -> ColorCode? { node.kind == .note ? library.colorCode(named: node.colorCode) : nil }

    /// The colour codes of the notes inside a tab or directory, at any depth, in the list's order: its dots.
    func colorCodes(in node: Node) -> [ColorCode] {
        let keys = node.colorCodeKeys
        return keys.isEmpty ? [] : library.colorCodes.filter { keys.contains($0.key) }
    }

    /// How many notes are marked with that colour code.
    func notesMarked(_ name: String) -> Int {
        let key = ColorCode.key(name)
        return library.all.filter { $0.kind == .note && $0.colorCode.map(ColorCode.key) == key }.count
    }

    /// The colour a new colour code starts with: the first one no other code has.
    var nextColorCodeColor: String {
        let used = Set(colorCodes.map(\.color))
        return ColorCode.colors.first { !used.contains($0) } ?? ColorCode.colors[colorCodes.count % ColorCode.colors.count]
    }

    /// Why a colour code can't have this name (nil = it can): another one already has it. `except` = the one being renamed.
    func colorCodeNameProblem(_ name: String, except: String? = nil) -> String? {
        let key = ColorCode.key(name)
        guard !key.isEmpty, key != except.map(ColorCode.key), let taken = colorCodes.first(where: { $0.key == key }) else { return nil }
        return StoreError.colorCodeNameTaken(taken.name).localizedDescription
    }

    /// Marks a note with a colour code (nil = none).
    func setColorCode(_ name: String?, note id: String) {
        guard let node = library.node(id), node.kind == .note else { return }
        saveEverything()
        do {
            try store.setColorCode(name, of: node.url)
            reload()
            if id == openNoteID { openNote?.colorCode = library.node(id)?.colorCode }
        } catch { fail(error) }
    }

    /// Adds a colour code. Returns why it could not be added (nil = it was).
    @discardableResult
    func addColorCode(name: String, color: String) -> String? {
        do { try store.addColorCode(ColorCode(name: name, color: color)); reload(); return nil } catch { return error.localizedDescription }
    }

    /// Gives a colour code another name; its notes keep their colour. Returns why it could not be done (nil = it was).
    @discardableResult
    func renameColorCode(_ old: String, to new: String) -> String? {
        saveEverything()
        do {
            try store.renameColorCode(old, to: new)
            reload()
            if let id = openNoteID { openNote?.colorCode = library.node(id)?.colorCode }
            return nil
        } catch { reload(); return error.localizedDescription }
    }

    func setColor(_ color: String, ofColorCode name: String) {
        do { try store.setColor(color, ofColorCode: name); reload() } catch { fail(error) }
    }

    /// Removes a colour code (asked first when notes are marked with it): the colour is taken off those notes, and
    /// nothing else about them changes.
    func removeColorCode(_ name: String) {
        guard let code = library.colorCode(named: name) else { return }
        let n = notesMarked(name)
        if n > 0 {
            let notes = n == 1 ? "1 note is" : "\(n) notes are"
            guard confirm("Remove the colour code “\(code.name)”?", "\(notes) marked with it. The colour is taken off \(n == 1 ? "that note" : "those notes"); the notes themselves are not changed.", "Remove") else { return }
        }
        saveEverything()
        do { try store.removeColorCode(name) } catch { fail(error) }
        reload()
        if let id = openNoteID { openNote?.colorCode = library.node(id)?.colorCode }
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
        // what goes to the Trash holds the latest words, also those typed in a note's own window
        for s in sessions.values where node.all.contains(where: { $0.id == s.noteID }) { s.saveNow() }
        if let open = openNoteID, node.all.contains(where: { $0.id == open }) { closeNote(asking: false) }
        do { try store.delete(node.url, allowNonEmpty: settings.allowDeletingWithData); reload() } catch { fail(error); reload() }
    }

    /// Moves a note or directory into a tab or directory, before one of the things there (nil = at the end).
    func move(_ id: String, into parentID: String, before: String? = nil) {
        guard id != parentID, let node = library.node(id), let parent = library.node(parentID), parent.isContainer, node.kind != .tab else { return }
        saveEverything()
        do {
            _ = try store.move(node.url, into: parent.url, before: before.flatMap { library.node($0)?.url.lastPathComponent })
            reload()
            if parent.kind == .directory { expanded.insert(parentID) }
        } catch { fail(error); reload() }
    }

    /// Where on a row something is dropped: on its top edge (goes before it), on its bottom edge (goes after it),
    /// or on its middle (goes into it — a directory only).
    enum DropPlace: Equatable { case before, into, after }

    /// Which place a point `y` down a row of `height` means. A directory has edges and a middle; a note has two halves.
    static func dropPlace(y: CGFloat, height: CGFloat, isContainer: Bool) -> DropPlace {
        let f = height > 0 ? y / height : 0.5
        if isContainer { return f < 0.3 ? .before : (f > 0.7 ? .after : .into) }
        return f < 0.5 ? .before : .after
    }

    /// A drop on a row. Before or after puts the item beside that row, in the same tab or directory — this is how
    /// something gets above the first directory of a tab; into puts it inside a directory.
    func drop(_ id: String, on targetID: String, place: DropPlace = .before) {
        guard id != targetID, let target = library.node(targetID) else { return }
        // a tab has nothing beside it to go before or after: whatever is dropped on it goes into it
        guard let parent = library.parent(of: targetID) else { move(id, into: targetID); return }
        switch place {
        case .into where target.isContainer: move(id, into: targetID)
        case .after:
            // after a directory that is open and holds things = at the top of what it holds (what the eye sees there)
            if target.isContainer, expanded.contains(targetID), let first = target.children.first(where: { $0.id != id }) { move(id, into: targetID, before: first.id); return }
            let siblings = parent.children.filter { $0.id != id }
            let next = siblings.firstIndex { $0.id == targetID }.flatMap { $0 + 1 < siblings.count ? siblings[$0 + 1].id : nil }
            move(id, into: parent.id, before: next)
        default: move(id, into: parent.id, before: targetID)
        }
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
        let result = attach(urls, to: note, in: editor)
        if let failed = result.problem { problem = failed }
        if result.foldersLeftOut { notice = "Folders can't be attached, only files." }
    }

    /// Copies files into a note and puts their links at the insertion point of the editor showing it (the main
    /// window's, or the note's own window's). Says what went wrong, and whether folders were left out.
    func attach(_ urls: [URL], to note: Node, in editor: EditorController) -> (problem: String?, foldersLeftOut: Bool) {
        var names: [String] = [], skipped = 0, failed: String?
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { skipped += 1; continue }
            do { names.append(try store.attach(url, to: note.url)) } catch { failed = error.localizedDescription }
        }
        editor.insertFiles(names)
        return (failed, skipped > 0)
    }

    func attachPicture(_ data: Data, ext: String) {
        guard let note = openNoteNode else { return }
        if let failed = attachPicture(data, ext: ext, to: note, in: editor) { problem = failed }
    }

    /// A picture pasted into a note: kept as a file of the note, named by when it was pasted. Returns what went wrong.
    func attachPicture(_ data: Data, ext: String, to note: Node, in editor: EditorController) -> String? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        do { editor.insertFiles([try store.attach(data, named: "Pasted picture \(f.string(from: Date())).\(ext)", to: note.url)]); return nil }
        catch { return error.localizedDescription }
    }

    func chooseFilesToAttach() {
        guard openNoteID != nil, let urls = AppModel.chooseFiles() else { return }
        editor.focus()
        attach(urls)
    }

    /// The Mac's panel for saving a file somewhere (an exported PDF, a copy of an attached file, a backup), without
    /// its "Tags" box. Those are the Finder's tags, nothing to do with a note's tags, and being asked for tags
    /// while saving a PDF only raised the question why (Matt, Dec 13 2026).
    static func savePanel() -> NSSavePanel {
        let p = NSSavePanel()
        p.showsTagField = false
        return p
    }

    /// The Mac's panel for choosing files to attach (nil = cancelled).
    static func chooseFiles() -> [URL]? {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true; p.canChooseDirectories = false
        p.title = "Attach Files"; p.message = "The files are copied into the note. The originals stay where they are."; p.prompt = "Attach"
        return p.runModal() == .OK ? p.urls : nil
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
        sessions[id]?.saveNow()
        do {
            if id == openNoteID && editor.hasView { editor.removeLinks(toFile: name); saveNow() }
            else {
                // a note that isn't open: its links are taken out of the file itself (those in tables and columns too)
                let file = try store.readNote(node.url)
                var doc = file.doc
                doc.removeLinks(toFile: name)
                try store.saveNote(node.url, body: doc.markup, showPictures: file.showPictures, pictureWidth: file.pictureWidth, keepVersions: settings.versionsToKeep)
                updateNode(id) { $0.text = doc.plainText }
                if id == openNoteID { openNote?.body = doc.markup; editor.load(doc) }
            }
            try store.removeAttachment(name, of: node.url)
            return true
        } catch { fail(error); return false }
    }

    func download(_ url: URL) {
        let p = AppModel.savePanel()
        p.nameFieldStringValue = url.lastPathComponent; p.title = "Download a Copy"; p.prompt = "Save"
        p.message = "Saves a copy of this file wherever you choose. The note keeps its own."
        guard p.runModal() == .OK, let dest = p.url else { return }
        do {
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
            try FileManager.default.copyItem(at: url, to: dest)
        } catch { fail(error) }
    }

    /// A checkbox ticked in a note's reading window: paragraph `number` of that note, which must still be a checkbox
    /// with those words. The note open in the main window is changed in its editor (so Undo and what is on screen
    /// stay right); any other note is changed in its file. False when the note no longer has that box.
    @discardableResult
    func tick(note id: String, paragraph number: Int, done: Bool, words: String) -> Bool {
        guard let node = library.node(id), node.kind == .note else { return false }
        sessions[id]?.saveNow()
        if id == openNoteID && editor.hasView {
            guard editor.setCheck(paragraph: number, done: done, words: words) else { return false }
            return saveNow()
        }
        do {
            let file = try store.readNote(node.url)
            var doc = file.doc
            guard doc.setCheck(textParagraph: number, done: done, words: words) else { return false }
            try store.saveNote(node.url, body: doc.markup, showPictures: file.showPictures, pictureWidth: file.pictureWidth, keepVersions: settings.versionsToKeep)
            let saved = try store.readNote(node.url)
            updateNode(id) { $0.text = doc.plainText; $0.modified = saved.modified }
            if id == openNoteID { openNote?.body = saved.body; editor.load(doc) }
            return true
        } catch { fail(error); return false }
    }

    // MARK: - on paper

    /// A note laid out for paper (what it says on disk now; the open note is saved first).
    func page(of id: String) -> (view: PrintTextView, paper: NSPrintInfo)? {
        guard let node = library.node(id), node.kind == .note else { return nil }
        saveEverything()
        guard let file = try? store.readNote(node.url) else { return nil }
        let place = library.trail(to: id).dropLast().map(\.title).joined(separator: " › ")
        let store = self.store, url = node.url
        let paper = NotePrinter.paper()
        let view = NotePrinter.page(title: file.title, place: place, doc: file.doc, face: settings.standardFace, size: settings.standardSize, pictureWidth: file.pictureWidth,
                                    pictures: file.showPictures ? { name in RichText.isPicture(name) ? NSImage(contentsOf: store.attachmentURL(name, of: url)) : nil } : nil, on: paper)
        return (view, paper)
    }

    /// File › Export as PDF…: the note as a PDF file wherever the person chooses, to send to someone who doesn't
    /// have the app or to keep.
    func exportPDF(_ id: String) {
        guard let node = library.node(id), node.kind == .note else { return }
        let p = AppModel.savePanel()
        p.nameFieldStringValue = AppModel.fileName(for: node.title) + ".pdf"
        p.allowedContentTypes = [.pdf]
        p.title = "Export “\(node.title)” as a PDF"; p.prompt = "Export"
        p.message = "Saves the note as a PDF file that opens on any computer. The note itself stays as it is."
        guard p.runModal() == .OK, let dest = p.url else { return }
        // the PDF just made is shown in a window of its own: to check it, find it in the Finder, or delete it
        if savePDF(id, to: dest) { Windows.showExport(dest, noteTitle: node.title, model: self) }
    }

    /// Selects an exported file in the Finder (the folder it was saved in opens, with the file picked out).
    func showFileInFinder(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { problem = "“\(url.lastPathComponent)” is no longer where it was saved."; return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Deletes a PDF that was just exported (asked first; it goes to the Trash). The note is not touched. True
    /// when the file is gone.
    func deleteExport(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        guard confirm("Delete “\(url.lastPathComponent)”?", "The PDF file is moved to the Trash. The note it was made from is not changed.", "Delete") else { return false }
        do { try store.trash(url); notice = "“\(url.lastPathComponent)” was moved to the Trash."; return true } catch { fail(error); return false }
    }

    /// Writes the note as a PDF at `dest` and says so. False when it could not be made.
    @discardableResult
    func savePDF(_ id: String, to dest: URL) -> Bool {
        guard let page = page(of: id) else { return false }
        guard NotePrinter.savePDF(page.view, on: page.paper, to: dest) else {
            problem = "The PDF could not be made. Check that there is room on the disk and that you can save in that folder."
            return false
        }
        notice = "The note was exported as “\(dest.lastPathComponent)”."
        return true
    }

    /// File › Print…
    func printNote(_ id: String) {
        guard let page = page(of: id) else { return }
        NotePrinter.print(page.view, on: page.paper)
    }

    /// A note's name as a file's name (the marks a file name can't hold become dashes).
    static func fileName(for title: String) -> String {
        let cleaned = title.map { "/:\\".contains($0) || $0.isNewline ? "-" : String($0) }.joined().trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "Note" : cleaned
    }

    // MARK: - versions

    var versions: [NoteVersion] { openNoteNode.map { store.versions(of: $0.url) } ?? [] }
    func versionText(_ v: NoteVersion) -> Doc { store.readVersion(v).doc }

    /// Deletes an earlier version of the open note (asked first; it goes to the Trash). True when it was deleted.
    @discardableResult
    func deleteVersion(_ v: NoteVersion, when: String) -> Bool {
        guard confirm("Delete the version from \(when)?", "Only this earlier version is deleted; the note itself is not changed. It goes to the Trash.", "Delete") else { return false }
        do { try store.deleteVersion(v); return true } catch { fail(error); return false }
    }

    func restore(_ v: NoteVersion) {
        guard let node = openNoteNode else { return }
        saveEverything()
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
        guard p.runModal() == .OK, var url = p.url else { return }
        if NotesStore.kind(of: url) == .somethingElse {
            // a folder of other things is never taken over: the notes get a folder of their own inside it
            let inside = url.appendingPathComponent("My Notes", isDirectory: true)
            let a = NSAlert()
            a.messageText = "“\(url.lastPathComponent)” already holds other things"
            a.informativeText = "My Notes keeps a small settings file in every folder of the notes folder, so it should not be a folder you use for anything else. Your notes can go in a new folder inside it instead:\n\n\(inside.path)"
            a.addButton(withTitle: "Use “My Notes” Inside It")
            a.addButton(withTitle: "Cancel")
            guard a.runModal() == .alertFirstButtonReturn else { return }
            guard NotesStore.kind(of: inside) != .somethingElse else { problem = "“\(inside.path)” also holds other things. Choose an empty folder, or one that already holds your notes."; return }
            url = inside
        }
        if Paths.isInside(backupFolder, url) && settings.autoBackup {
            problem = "The folder for automatic backups is inside that folder. Choose another backups folder first (Settings › Backups), or every backup would hold all the earlier ones."
            return
        }
        useNotesFolder(url)
    }

    func useNotesFolder(_ url: URL) {
        // everything typed goes into the folder that is being left (asked first if something can't be saved), and
        // the windows of its notes close: they belong to that folder. Found in the Dec 13 2026 review: such a
        // window stayed open, and what was typed in it afterwards was dropped without a word.
        // (the windows of their own first, as in `leaveEverything`)
        for s in sessions.values { guard s.mayClose() else { return } }
        guard leaveOpenNote() else { return }
        for (id, s) in sessions { s.leave(); Windows.close(key: Windows.noteKey(id)) }
        sessions = [:]
        visited = []; visitedAt = -1   // the way back led through notes of the old folder
        openNoteID = nil; openNote = nil; selected = nil; lastNoteInTab = [:]
        let trash = store.trash
        store = NotesStore(root: url)
        store.trash = trash
        problem = nil
        do {
            try store.prepare()
            // found or made: the folder the app knows from now on, and no longer reported as missing
            missingFolder = nil; lookedAgain = nil
            settings.knownNotesFolder = url.path
        } catch { fail(error) }
        settings.notesFolder = url.path
        settings.lastNote = nil
        library = store.load()
        selectedTab = library.tabs.first?.id
    }

    /// The pane's Look Again: when the missing notes folder is back (the disk is plugged in again), its notes are
    /// shown as at launch; otherwise the pane says, under its buttons, that it is still not there.
    func lookAgain() {
        guard let url = missingFolder else { return }
        guard AppModel.isFolder(url) else { lookedAgain = Date(); return }
        missingFolder = nil; lookedAgain = nil
        store.mayMakeFolder = true
        startFolder()
    }

    /// The pane's Start New Notes There (asked first): the missing notes folder is given up for good and a new,
    /// empty one is made in its place, as on the first launch.
    func startNewNotesThere() {
        guard let url = missingFolder else { return }
        guard confirm("Start a new, empty notes folder?", "Only do this if the notes that were there are gone for good. A new empty folder is made at \(url.path).", "Start New Notes") else { return }
        store.mayMakeFolder = true
        do { try store.prepare() } catch {
            store.mayMakeFolder = false
            problem = "A new notes folder could not be made at \(url.path). " + error.localizedDescription
            return
        }
        missingFolder = nil; lookedAgain = nil
        startFolder()
    }

    /// Development hook only (`MYNOTES_SHEET=missingFolder`): the window shows the notes folder as missing, for a
    /// picture. No file is touched (the open note is put away without saving, and the folder is left as it is).
    func pretendFolderMissing() {
        openNoteID = nil; openNote = nil; selected = nil
        library = Library(root: store.root); selectedTab = nil
        missingFolder = store.root
    }

    func showNotesFolder() { NSWorkspace.shared.activateFileViewerSelecting([store.root]) }
    func showInFinder(_ id: String) { if let n = library.node(id) { NSWorkspace.shared.activateFileViewerSelecting([n.url]) } }

    // MARK: - backup and restore

    /// Backs up one item (nil = everything) to a file the person chooses.
    func backUp(_ id: String?) {
        guard missingFolder == nil else { problem = AppModel.nothingToBackUp; return }
        saveEverything()
        let node = id.flatMap { library.node($0) }
        let p = AppModel.savePanel()
        p.nameFieldStringValue = Backup.suggestedName(title: node?.title)
        p.title = node == nil ? "Back Up Everything" : "Back Up “\(node!.title)”"; p.prompt = "Back Up"
        p.message = "A backup is an ordinary .zip file with the same folders inside as your notes folder."
        guard p.runModal() == .OK, let dest = p.url else { return }
        backUp(node?.url ?? store.root, to: dest)
    }

    /// Makes the backup of `item` at `dest`, then opens it again and checks it; says how that went. A backup that
    /// fails its check is left where the person put it.
    func backUp(_ item: URL, to dest: URL) {
        guard missingFolder == nil else { problem = AppModel.nothingToBackUp; return }
        let root = store.root
        busy = "Backing up…"
        Task.detached {
            let made = Result { try Backup.make(of: item, root: root, to: dest) }
            let checked: Result<BackupCheck, Error>? = (try? made.get()) == nil ? nil : Result { try Backup.check(dest, against: root) }
            await MainActor.run {
                self.busy = nil
                if case .failure(let e) = made { self.problem = "The backup could not be made. " + e.localizedDescription; return }
                let said = AppModel.backupWords(saved: dest.lastPathComponent, checked: checked!)
                self.notice = said.notice; self.problem = said.problem
            }
        }
    }

    /// What is said after a backup made by hand was saved and checked: a notice when it reads back, a problem when not.
    static func backupWords(saved name: String, checked: Result<BackupCheck, Error>) -> (notice: String?, problem: String?) {
        switch checked {
        case .success(let c): return ("The backup was saved as “\(name)” and checked: \(Backup.readWords(c.notes)).", nil)
        case .failure(let e):
            let what: String
            if case BackupError.unreadable(let w) = e { what = w } else { what = e.localizedDescription }
            return (nil, "The backup was saved as “\(name)”, but it could not be read back: \(what). Try again, or save it somewhere else.")
        }
    }

    /// Said when a backup or a restore is asked for while the notes folder is not where it was.
    static let nothingToBackUp = "Your notes folder is not where it was, so there is nothing to back up or restore into. Look for it first: the window says how."

    func chooseBackupToRestore() {
        guard missingFolder == nil else { problem = AppModel.nothingToBackUp; return }
        let p = NSOpenPanel()
        p.allowedContentTypes = [.zip]; p.canChooseDirectories = false
        p.title = "Restore From a Backup"; p.prompt = "Open"
        p.message = "Choose a backup made by My Notes. You then choose where it goes; nothing is replaced."
        guard p.runModal() == .OK, let url = p.url else { return }
        do { sheet = .restore(url, try Backup.info(url)) } catch { fail(error) }
    }

    func restore(_ zip: URL, mode: RestoreMode) {
        // (a restore makes the notes folder when it is missing: never into a folder that is not where it was)
        guard missingFolder == nil else { problem = AppModel.nothingToBackUp; return }
        saveEverything()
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
        useBackupFolder(url)
    }

    /// Makes `url` the folder for automatic backups. While they are failing, the next one is tried there at once, so
    /// Settings › Backups does not go on naming the folder that was left (until the next hourly try).
    func useBackupFolder(_ url: URL) {
        if let why = backupFolderProblem(url) { problem = why; return }
        settings.backupFolder = url.path
        if settings.backupTrouble != nil { runAutomaticBackupIfDue() }
    }

    /// Why a folder can't hold the automatic backups (nil = it can): inside the notes folder every backup would
    /// contain all the earlier ones, and the folder would show up in the window as a tab.
    func backupFolderProblem(_ url: URL) -> String? {
        Paths.isInside(url, store.root) ? "Backups can't go inside the notes folder: every backup would hold all the earlier ones. Choose a folder somewhere else — another disk or a cloud folder is best." : nil
    }

    /// Runs the automatic backup when one is due; called at launch and every hour after (a backup that failed
    /// stays due, so it is tried again every hour). Not in a run that only takes pictures.
    func startAutomaticBackups() {
        guard runsAutomaticBackups else { return }
        runAutomaticBackupIfDue()
        backupTimer?.invalidate()
        backupTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.runAutomaticBackupIfDue() }
        }
    }

    /// Makes the automatic backup when one is due (`force`: Settings › Back Up Now, which always says what happened),
    /// checks it, and keeps in the settings how that went: the last good one and what its check read, or why they
    /// have stopped and since when (Settings › Backups shows it).
    func runAutomaticBackupIfDue(force: Bool = false) {
        // no backup of a notes folder that is not where it was: it would fail, or back up nothing
        guard missingFolder == nil else { if force { problem = AppModel.nothingToBackUp }; return }
        guard force || (runsAutomaticBackups && Backup.isDue(settings)) else { return }
        guard !backingUp else { if force { notice = "A backup is being made at this moment." }; return }
        if let why = backupFolderProblem(backupFolder) { backupFailed(why, force: force); return }
        saveEverything()
        let root = store.root, folder = backupFolder, keep = settings.backupsToKeep, now = Date()
        let beforeCheck = backupBeforeCheck ?? { _ in }
        backingUp = true
        Task.detached {
            let result = Result { try Backup.runAutomatic(root: root, folder: folder, keep: keep, now: now, beforeCheck: beforeCheck) }
            await MainActor.run {
                self.backingUp = false
                switch result {
                case .success(let made): self.backupWorked(made, at: now, force: force)
                case .failure(let e): self.backupFailed(Backup.reason(for: e, folder: folder), force: force)
                }
            }
        }
    }

    /// A good automatic backup: kept as the last one, and any trouble cleared quietly.
    private func backupWorked(_ made: AutomaticBackup, at when: Date, force: Bool) {
        var s = settings
        s.lastAutoBackup = when; s.lastBackupNotes = made.notes
        s.backupTrouble = nil; s.backupTroubleSince = nil
        settings = s
        toldAboutBackupTrouble = false
        if force { notice = "The backup was saved as “\(made.file.lastPathComponent)” and checked: \(Backup.readWords(made.notes))." }
    }

    /// An automatic backup that did not work: why, and since when, kept for Settings; told once (Back Up Now: always).
    private func backupFailed(_ why: String, force: Bool) {
        var s = settings
        if s.backupTrouble == nil || s.backupTroubleSince == nil { s.backupTroubleSince = Date() }
        s.backupTrouble = why
        settings = s
        if force { problem = why }
        else if !toldAboutBackupTrouble { problem = "Automatic backups have stopped. \(why) My Notes tries again every hour; Settings › Backups shows how it stands." }
        toldAboutBackupTrouble = true
    }

    /// Settings › Backups › Show in Finder: the folder for automatic backups (made when it is not there yet, but
    /// never on a disk that is not plugged in).
    func showBackupFolder() {
        let folder = backupFolder
        if let disk = Backup.missingDisk(for: folder) {
            problem = "The folder for backups is on the disk “\(disk)”, which is not plugged in. Plug the disk in, or choose another folder for backups."
            return
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    var automaticBackups: [URL] { Backup.automatic(in: backupFolder) }
}

extension AppModel: NoteHost {
    var hostedNoteID: String? { openNoteID }
    func present(_ sheet: Sheet) { self.sheet = sheet }
}
