// A note in a window of its own: read to begin with, and written there too once Edit is pressed. It saves by
// itself like the note in the main window, and the two stay in step when they show the same note.
import SwiftUI
import AppKit
import MyNotesCore

/// A note that can be written in: the one in the main window (`AppModel`) or one in a window of its own
/// (`NoteSession`). The formatting bar, the small sheets and the menus act on whichever one they are given.
@MainActor
protocol NoteHost: AnyObject {
    var editor: EditorController { get }
    /// The note being written in (the link sheet leaves it out of the notes a link can go to).
    var hostedNoteID: String? { get }
    func present(_ sheet: Sheet)
    func untickEveryBox()
    func chooseFilesToAttach()
    func setShowPictures(_ on: Bool)
    func setPictureWidth(_ width: Int)
    var versions: [NoteVersion] { get }
    func restore(_ v: NoteVersion)
}

/// One note in its own window. There is at most one per note (`AppModel.session(for:)`).
///
/// Two places can show the same note, this window and the main one, and both can write in it. What keeps them from
/// overwriting each other: only the window in front can be typed in, a window saves the moment it stops being the
/// one in front (`Windows` watches for that), and every save is shown at once in the other place (`refresh` here,
/// `AppModel.saved(inItsOwnWindow:)` there). So when typing starts anywhere, that place already shows what was
/// saved last.
@MainActor
final class NoteSession: ObservableObject, NoteHost {
    let noteID: String
    private unowned let model: AppModel
    let editor = EditorController()
    /// The note as its file has it (nil: it could not be read).
    @Published private(set) var file: NoteFile?
    /// Reading (false, how the window opens) or writing.
    @Published private(set) var editing = false
    @Published var sheet: Sheet?
    @Published var problem: String?
    @Published var notice: String?
    @Published private(set) var savedAt: Date?
    private var saveWork: DispatchWorkItem?
    private var pictures: [String: NSImage] = [:]

    init(noteID: String, model: AppModel) {
        self.noteID = noteID
        self.model = model
        editor.onChange = { [weak self] in self?.changed() }
        editor.onOpenFile = { [weak model] name in model?.preview(name, note: noteID) }
        editor.onOpenLink = { [weak model] url in model?.follow(url) }
        editor.noteTitle = { [weak model] id in model?.noteTitle(id) }
        editor.itemKind = { [weak model] id in model?.library.node(id)?.kind }
        editor.onAttachFiles = { [weak self] urls in self?.attach(urls) }
        editor.onAttachPicture = { [weak self] data, ext in self?.attachPicture(data, ext: ext) }
        editor.pictureProvider = { [weak self] name in self?.picture(name) }
        editor.onEditLink = { [weak self] index in self?.sheet = .editLink(index) }
        editor.onTableSize = { [weak self] index in self?.sheet = .tableSize(index) }
        editor.noteFolder = { [weak self] in self?.node?.url.standardizedFileURL.path }
        editor.onPasteFromNote = { [weak self] doc, source in self?.adopt(doc, from: source) ?? doc }
        // while the note is only read its checkboxes still tick (the text view shows the tick, the model writes it)
        editor.onTick = { [weak self] number, done, words in self?.tick(number, done: done, words: words) }
        // what the main window has typed into this note goes to its file first, so the window opens on it
        if model.openNoteID == noteID { model.saveNow() }
        refresh()
    }

    var node: Node? { model.library.node(noteID).flatMap { $0.kind == .note ? $0 : nil } }
    var hostedNoteID: String? { noteID }
    func present(_ sheet: Sheet) { if editing { self.sheet = sheet } }

    private var standard: TextStandard {
        TextStandard(face: model.settings.standardFace, size: model.settings.standardSize, scale: Double(model.settings.noteZoom) / 100)
    }

    // MARK: - showing

    /// Shows what the note's file says now: when the window opens, and whenever the note was written somewhere
    /// else. The place in the note is kept. Something typed here and not saved yet is never replaced (it is saved
    /// next, like everything typed) unless `force` says the file is what counts.
    func refresh(force: Bool = false) {
        guard let node, let f = try? model.store.readNote(node.url) else { return }
        let first = file == nil
        file = f
        if first { savedAt = f.modified }
        editor.showEndOfNote = model.settings.showEndOfNote
        if first {
            editor.standard = standard
            editor.showPictures = f.showPictures; editor.pictureWidth = f.pictureWidth
            editor.load(f.doc)
            return
        }
        if editing && editor.dirty && !force { return }
        let same = editor.showPictures == f.showPictures && editor.pictureWidth == f.pictureWidth && editor.currentDoc() == f.doc
        if same && !(force && editor.dirty) { return }
        if editor.showPictures != f.showPictures || editor.pictureWidth != f.pictureWidth { pictures.removeAll() }
        editor.showPictures = f.showPictures; editor.pictureWidth = f.pictureWidth
        editor.show(f.doc)
        savedAt = f.modified
    }

    /// Settings changed: the standard typeface and size, how large the note is drawn, the "End of note" line, the
    /// colours. The same four cases as the note in the main window.
    func settingsChanged(from old: AppSettings) {
        let s = model.settings
        if old.standardFace != s.standardFace || old.standardSize != s.standardSize {
            saveNow()   // read at the old standard, then shown again at the new one
            let doc = editor.currentDoc()
            editor.standard = standard
            editor.show(doc)
        }
        if old.showEndOfNote != s.showEndOfNote { editor.showEndOfNote = s.showEndOfNote }
        if old.noteZoom != s.noteZoom { editor.setScale(Double(s.noteZoom) / 100) }
        if old.accent != s.accent || old.theme != s.theme { editor.redraw() }
    }

    private func picture(_ name: String) -> NSImage? {
        guard RichText.isPicture(name), let url = model.attachmentURL(name, note: noteID) else { return nil }
        if let cached = pictures[url.path] { return cached }
        guard let image = NSImage(contentsOf: url), image.size.width > 0 else { return nil }
        pictures[url.path] = image
        return image
    }

    private func tick(_ number: Int, done: Bool, words: String) {
        // the note has changed under this window and no longer has that box: show what it says now
        if !model.tick(note: noteID, paragraph: number, done: done, words: words) { refresh(force: true) }
    }

    // MARK: - reading ↔ writing

    /// Edit: the note can be written in here. Done: it is saved and only read again. False when writing could not
    /// start (the note is gone or can't be read) or could not stop (the save failed: nothing typed is given up).
    @discardableResult
    func setEditing(_ on: Bool) -> Bool {
        guard on != editing else { return true }
        if on {
            guard node != nil, file != nil else { return false }
            if model.openNoteID == noteID { model.saveNow() }
            refresh(force: true)
            editing = true
            editor.setEditable(true)
        } else {
            guard saveNow() else { return false }
            editing = false
            editor.setEditable(false)
            tidy()
        }
        return true
    }

    /// The window is closing (or the app is quitting): what was typed is saved.
    func leave() {
        guard editing else { return }
        if saveNow() { tidy() }
    }

    /// Writing here is over: attached files the text no longer links to are removed, as when a note is left in
    /// the main window. When the same note is open there, the main window does it when the note is left there.
    private func tidy() {
        guard model.openNoteID != noteID else { return }
        model.removeUnusedAttachments(ofNote: noteID)
    }

    // MARK: - saving

    private func changed() {
        // (a box ticked while the note is only read is written by the model, not from here)
        guard editing else { return }
        scheduleSave(after: 0.8)
    }

    private func scheduleSave(after delay: Double) {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Writes the note now if anything was changed here. False when it could not be written.
    @discardableResult
    func saveNow() -> Bool {
        saveWork?.cancel(); saveWork = nil
        guard editing, let node, let f = file else { return true }
        let pictureChange = f.showPictures != editor.showPictures || f.pictureWidth != editor.pictureWidth
        guard editor.dirty || pictureChange else { return true }
        let doc = editor.currentDoc()
        do {
            if try model.store.saveNote(node.url, body: doc.markup, showPictures: editor.showPictures, pictureWidth: editor.pictureWidth, keepVersions: model.settings.versionsToKeep) {
                savedAt = Date()
            }
            editor.markSaved(doc)
            if let now = try? model.store.readNote(node.url) { file = now }
            model.saved(inItsOwnWindow: noteID, doc: doc, showPictures: editor.showPictures, pictureWidth: editor.pictureWidth)
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    // MARK: - what the formatting bar and the sheets ask for

    func untickEveryBox() {
        guard editing else { return }
        notice = AppModel.untickNotice(editor.untickEveryBox())
    }

    func setShowPictures(_ on: Bool) {
        guard editing else { return }
        editor.showPictures = on
        editor.redraw(); saveNow()
        editor.objectWillChange.send()
    }

    func setPictureWidth(_ width: Int) {
        guard editing else { return }
        editor.pictureWidth = min(max(width, NoteFile.pictureWidths.lowerBound), NoteFile.pictureWidths.upperBound)
        editor.redraw(); scheduleSave(after: 0.5)
        editor.objectWillChange.send()
    }

    func attach(_ urls: [URL]) {
        guard editing, let node else { return }
        let result = model.attach(urls, to: node, in: editor)
        if let failed = result.problem { problem = failed }
        if result.foldersLeftOut { notice = "Folders can't be attached, only files." }
    }

    func attachPicture(_ data: Data, ext: String) {
        guard editing, let node else { return }
        if let failed = model.attachPicture(data, ext: ext, to: node, in: editor) { problem = failed }
    }

    func chooseFilesToAttach() {
        guard editing, let urls = AppModel.chooseFiles() else { return }
        editor.focus()
        attach(urls)
    }

    private func adopt(_ doc: Doc, from source: String) -> Doc {
        guard let node else { return doc }
        return model.bringAlong(doc, from: source, into: node)
    }

    var versions: [NoteVersion] { node.map { model.store.versions(of: $0.url) } ?? [] }

    func restore(_ v: NoteVersion) {
        guard editing, let node, saveNow() else { return }
        do {
            try model.store.restoreVersion(v, of: node.url, keepVersions: model.settings.versionsToKeep)
            model.changedOnDisk(noteID)
            refresh(force: true)
        } catch { problem = error.localizedDescription }
    }
}
