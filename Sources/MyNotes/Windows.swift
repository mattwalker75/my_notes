// The separate windows: an attached file's preview (with Download and Delete), a PDF just exported (with Show in
// Finder and Delete), and a note opened on its own — to read, and after Edit to write in. Each can be moved around freely; opening the same thing twice brings its
// window forward.
import SwiftUI
import AppKit
import Quartz
import MyNotesCore

@MainActor
enum Windows {
    private static var open: [String: NSWindow] = [:]
    private static var closers: [String: NSObjectProtocol] = [:]

    /// Asked before one of these windows closes by its red button (a note's own window that can't save its words).
    private final class Asker: NSObject, NSWindowDelegate {
        let ask: @MainActor () -> Bool
        init(_ ask: @escaping @MainActor () -> Bool) { self.ask = ask }
        func windowShouldClose(_ sender: NSWindow) -> Bool { MainActor.assumeIsolated { ask() } }
    }
    private static var askers: [String: Asker] = [:]
    private static var whenClosed: [String: @MainActor () -> Void] = [:]

    /// The window in front (the key window). Tests change this: their windows are never really in front.
    static var front: () -> NSWindow? = { NSApplication.shared.keyWindow }

    /// How a new window is put on the screen. Tests change this, so no window flashes up while they run.
    static var orderFront: (NSWindow) -> Void = { $0.makeKeyAndOrderFront(nil) }

    /// `fresh`: a window already showing this is replaced, not brought forward (the file behind it was written again).
    /// `mayClose`: asked when the person closes the window; false keeps it open.
    /// `minSize`: the window goes no smaller. `make`: a window of a class of its own (the Help window's catches keys).
    static func show(key: String, title: String, size: NSSize, fresh: Bool = false, mayClose: (@MainActor () -> Bool)? = nil,
                     onClose: (@MainActor () -> Void)? = nil, minSize: NSSize? = nil,
                     make: ((NSRect, NSWindow.StyleMask) -> NSWindow)? = nil, content: () -> AnyView) {
        if let w = open[key] {
            if !fresh { orderFront(w); return }
            w.close()   // (its own closing clears everything kept for it, at once)
        }
        let rect = NSRect(origin: .zero, size: size), style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let w = make?(rect, style) ?? NSWindow(contentRect: rect, styleMask: style, backing: .buffered, defer: false)
        w.title = title
        if let minSize { w.contentMinSize = minSize }
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: content())
        w.setContentSize(size)
        w.center()
        // each new window a little down and right of the last, so they don't hide one another
        let n = CGFloat(open.count % 6) * 24
        w.setFrameOrigin(NSPoint(x: w.frame.origin.x + n, y: w.frame.origin.y - n))
        open[key] = w
        if let mayClose { let asker = Asker(mayClose); askers[key] = asker; w.delegate = asker }
        if let onClose { whenClosed[key] = onClose }
        // What a closing window leaves behind is cleared at once, not a moment later: the same note opened again
        // straight away must get a new window, and its new session must not be ended by the old window's
        // leftovers (found in the Dec 13 2026 review, when this ran a turn later).
        closers[key] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: nil) { [weak w] _ in
            MainActor.assumeIsolated { if let w { closed(key, w) } }
        }
        orderFront(w)
    }

    private static func closed(_ key: String, _ window: NSWindow) {
        guard open[key] === window else { return }
        open[key] = nil
        askers[key] = nil
        if let c = closers.removeValue(forKey: key) { NotificationCenter.default.removeObserver(c) }
        whenClosed.removeValue(forKey: key)?()
    }

    /// The window showing this, if there is one.
    static func window(key: String) -> NSWindow? { open[key] }

    /// A note was renamed: its own window is named after it.
    static func retitle(key: String, _ title: String) { if let w = open[key], w.title != title { w.title = title } }

    static func close(key: String) { open[key]?.close() }

    static func showPreview(_ url: URL, noteID: String, model: AppModel) {
        let key = "file:" + url.path
        show(key: key, title: url.lastPathComponent, size: NSSize(width: 760, height: 620)) {
            AnyView(FilePreview(url: url, noteID: noteID, key: key).environmentObject(model)
                .preferredColorScheme(Theme.scheme(model.settings)).tint(Theme.accent).font(DS.body))
        }
    }

    /// A PDF that was just exported, in a window like an attached file's: there to look at, to find in the Finder,
    /// to open, or to delete. Exporting to the same place again shows the new file.
    static func showExport(_ url: URL, noteTitle: String, model: AppModel) {
        let key = "pdf:" + url.standardizedFileURL.path
        show(key: key, title: url.lastPathComponent, size: NSSize(width: 760, height: 820), fresh: true) {
            AnyView(ExportPreview(url: url, noteTitle: noteTitle, key: key).environmentObject(model)
                .preferredColorScheme(Theme.scheme(model.settings)).tint(Theme.accent).font(DS.body))
        }
    }

    static func noteKey(_ id: String) -> String { "note:" + id }

    /// A note in a window of its own. It opens for reading; `editing` opens it ready to be written in.
    static func showNote(_ id: String, model: AppModel, editing: Bool = false) {
        guard let node = model.library.node(id), node.kind == .note, let session = model.session(for: id) else { return }
        watchWindowsInFront(model)
        // (980 wide: the narrowest at which the whole formatting bar shows beside Done once Edit is pressed)
        show(key: noteKey(id), title: node.title, size: NSSize(width: 980, height: 720),
             mayClose: { [weak session] in session?.mayClose() ?? true }, onClose: { [weak model] in model?.endSession(id) }) {
            AnyView(NoteWindow(session: session).environmentObject(model)
                .preferredColorScheme(Theme.scheme(model.settings)).tint(Theme.accent).font(DS.body))
        }
        if editing { session.setEditing(true) }
    }

    /// The note whose own window is in front (a sheet on it counts as that window), nil when another window is.
    static func sessionInFront(_ model: AppModel) -> NoteSession? {
        guard let key = front() else { return nil }
        let window = key.sheetParent ?? key
        guard let found = open.first(where: { $0.value === window && $0.key.hasPrefix("note:") }) else { return nil }
        return model.sessions[String(found.key.dropFirst(5))]
    }

    private static var frontWatcher: NSObjectProtocol?
    private static weak var watched: AppModel?

    /// From the first note opened in its own window on: a window that stops being the one in front saves what was
    /// typed in it there and then. Only the window in front can be typed in, so two windows showing the same note
    /// never both hold words that are not saved yet (see `NoteSession`).
    static func watchWindowsInFront(_ model: AppModel) {
        watched = model
        guard frontWatcher == nil else { return }
        frontWatcher = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: nil) { _ in
            // (not while the app asks about a note that can't be saved: the question took the front, and that save
            // would only fail again and say so)
            MainActor.assumeIsolated { if let m = watched, !m.asking { _ = m.saveEverything() } }
        }
    }
}

/// Quick Look's own view: pictures, PDFs, Word / Excel / PowerPoint, text, Markdown, JSON, YAML and the rest it knows.
private struct QuickLook: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let v = QLPreviewView(frame: .zero, style: .normal) ?? QLPreviewView()
        v.autostarts = true
        v.previewItem = url as NSURL
        return v
    }
    func updateNSView(_ v: QLPreviewView, context: Context) {}
    // No close() when the view goes away: Quick Look closes the view itself when its window closes, and closing it a
    // second time makes Quick Look stop the whole app (the crash on closing a preview window, Dec 7 2026).
}

/// Text files Quick Look shows poorly (YAML, some code) are shown as plain text instead.
private struct PlainFile: View {
    let text: String
    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            Text(text).font(DS.mono).textSelection(.enabled).padding(14).frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

struct FilePreview: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    let url: URL
    let noteID: String
    let key: String
    private static let plainTypes: Set<String> = ["yaml", "yml", "toml", "ini", "conf", "cfg", "log", "env", "sh", "swift", "py", "js", "ts", "sql", "csv", "tsv", "xml"]
    /// The file's text when it is one of the plain kinds and small enough; read once, when the window opens.
    @State private var plainText: String?

    /// Checked by size before anything is read (a preview is redrawn often; the file is read once).
    static func plainText(of url: URL) -> String? {
        guard plainTypes.contains(url.pathExtension.lowercased()),
              let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int, size < 4_000_000,
              let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: RichText.isPicture(url.lastPathComponent) ? "photo" : "doc").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(url.lastPathComponent).font(DS.section).lineLimit(1)
                    if let n = model.library.node(noteID) { Text("Attached to “\(n.title)”").font(DS.small).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                Button { model.download(url) } label: { Label("Download…", systemImage: "arrow.down.circle") }
                    .help("Save a copy of this file somewhere else")
                Button { NSWorkspace.shared.open(url) } label: { Label("Open", systemImage: "arrow.up.forward.app") }
                    .help("Open in the app this Mac uses for this kind of file")
                Button(role: .destructive) {
                    if model.deleteAttachment(url.lastPathComponent, note: noteID) { Windows.close(key: key) }
                } label: { Label("Delete…", systemImage: "trash") }
                    .help("Remove this file from the note")
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(DS.bar(scheme))
            Divider()
            if let plainText { PlainFile(text: plainText) } else { QuickLook(url: url) }
        }
        .frame(minWidth: 420, minHeight: 320)
        .onAppear { plainText = FilePreview.plainText(of: url) }
    }
}

/// A PDF made by Export as PDF…, shown straight after it is saved. The same layout as an attached file's preview.
struct ExportPreview: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    let url: URL
    let noteTitle: String
    let key: String

    /// Where the file is, as a person would say it: "Desktop", "Documents › Reports". Of a place deep down only
    /// the last two folders are named ("… › 2026 › Reports"), so the line stays short enough to read.
    static func place(of url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String {
        let folder = url.deletingLastPathComponent().standardizedFileURL.path
        let home = home.standardizedFileURL.path
        if folder == home { return "your home folder" }
        let parts = (folder.hasPrefix(home + "/") ? String(folder.dropFirst(home.count + 1)) : folder).split(separator: "/").map(String.init)
        if parts.isEmpty { return "this Mac's disk" }
        return (parts.count > 2 ? ["…"] : []).joined() + (parts.count > 2 ? " › " : "") + parts.suffix(2).joined(separator: " › ")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "doc.richtext").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(url.lastPathComponent).font(DS.section).lineLimit(1)
                    Text("Saved in \(ExportPreview.place(of: url)) · from the note “\(noteTitle)”").font(DS.small).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                        .help(url.deletingLastPathComponent().path)
                }
                Spacer()
                Button { model.showFileInFinder(url) } label: { Label("Show in Finder", systemImage: "folder") }
                    .help("Open the folder this PDF was saved in, with the file selected")
                Button { NSWorkspace.shared.open(url) } label: { Label("Open", systemImage: "arrow.up.forward.app") }
                    .help("Open in the app this Mac uses for PDF files")
                Button(role: .destructive) {
                    if model.deleteExport(url) { Windows.close(key: key) }
                } label: { Label("Delete…", systemImage: "trash") }
                    .help("Move this PDF file to the Trash. The note is not changed.")
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(DS.bar(scheme))
            Divider()
            QuickLook(url: url)
        }
        .frame(minWidth: 480, minHeight: 360)
    }
}

/// A note in a window of its own. It opens for reading: its links and files open, and its checkboxes tick. Edit
/// (top right) makes it a place to write, with the formatting bar; Done makes it a place to read again. It saves
/// by itself, like the note in the main window.
struct NoteWindow: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var session: NoteSession
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let id = session.noteID
        VStack(alignment: .leading, spacing: 0) {
            // one strip in both states, so the note does not jump when Edit is pressed
            HStack(spacing: 0) {
                if session.editing {
                    FormatBar(host: session, editor: session.editor)
                } else {
                    Label("Reading", systemImage: "eye").font(DS.small).foregroundStyle(.secondary).padding(.leading, 14)
                    Spacer(minLength: 8)
                }
                Divider().frame(height: 18).opacity(session.editing ? 1 : 0)
                Group {
                    if session.editing {
                        Button { session.setEditing(false) } label: { Label("Done", systemImage: "checkmark").labelStyle(.titleAndIcon) }
                            .buttonStyle(.borderedProminent)
                            .help("Stop editing here. The note is saved, and this window shows it for reading again.")
                    } else {
                        Button { if session.setEditing(true) { DispatchQueue.main.async { session.editor.focus() } } } label: { Label("Edit", systemImage: "pencil").labelStyle(.titleAndIcon) }
                            .disabled(session.file == nil)
                            .help("Change this note here. It saves by itself as you type, like in the main window.")
                    }
                }
                .controlSize(.small).padding(.horizontal, 12)
            }
            .frame(height: 36)
            .background(DS.bar(scheme))
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text(model.library.trail(to: id).dropLast().map(\.title).joined(separator: " › ")).font(DS.small).foregroundStyle(.secondary).lineLimit(1)
                Text(model.library.node(id)?.title ?? session.file?.title ?? "").font(DS.title)
                HStack(spacing: 6) {
                    ForEach(session.file?.tags ?? [], id: \.self) { TagChip(text: $0) }
                    Spacer()
                    if session.editing { SavedLine(savedAt: session.savedAt, problem: session.saveProblem) }
                }
            }
            .padding(.horizontal, 28).padding(.top, 22).padding(.bottom, 4)
            NoteEditorView(controller: session.editor, editable: session.editing)
        }
        .background(DS.noteGround(scheme))
        .frame(minWidth: 420, minHeight: 300)
        .sheet(item: $session.sheet) { SheetView(sheet: $0, host: session) }
        .alert("My Notes", isPresented: Binding(get: { session.problem != nil }, set: { if !$0 { session.problem = nil } })) {
            Button("OK") { session.problem = nil }
        } message: { Text(session.problem ?? "") }
        .overlay(alignment: .bottom) {
            if let notice = session.notice {
                Text(notice).font(DS.secondary)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(.regularMaterial, in: Capsule())
                    .onTapGesture { session.notice = nil }
                    .task(id: notice) {
                        try? await Task.sleep(nanoseconds: 6_000_000_000)
                        if session.notice == notice { session.notice = nil }
                    }
                    .padding(.bottom, 14)
            }
        }
    }
}
