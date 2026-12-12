// The separate windows: an attached file's preview (with Download and Delete), and a note opened on its own to read.
// Each can be moved around freely; opening the same thing twice brings its window forward.
import SwiftUI
import AppKit
import Quartz
import MyNotesCore

@MainActor
enum Windows {
    private static var open: [String: NSWindow] = [:]
    private static var closers: [String: NSObjectProtocol] = [:]

    private static func show(key: String, title: String, size: NSSize, content: () -> AnyView) {
        if let w = open[key] { w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: content())
        w.setContentSize(size)
        w.center()
        // each new window a little down and right of the last, so they don't hide one another
        let n = CGFloat(open.count % 6) * 24
        w.setFrameOrigin(NSPoint(x: w.frame.origin.x + n, y: w.frame.origin.y - n))
        open[key] = w
        closers[key] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
            Task { @MainActor in
                open[key] = nil
                if let c = closers.removeValue(forKey: key) { NotificationCenter.default.removeObserver(c) }
            }
        }
        w.makeKeyAndOrderFront(nil)
    }

    static func close(key: String) { open[key]?.close() }

    static func showPreview(_ url: URL, noteID: String, model: AppModel) {
        let key = "file:" + url.path
        show(key: key, title: url.lastPathComponent, size: NSSize(width: 760, height: 620)) {
            AnyView(FilePreview(url: url, noteID: noteID, key: key).environmentObject(model)
                .preferredColorScheme(Theme.scheme(model.settings)).tint(Theme.accent).font(DS.body))
        }
    }

    static func showNote(_ id: String, model: AppModel) {
        guard let node = model.library.node(id), node.kind == .note else { return }
        show(key: "note:" + id, title: node.title, size: NSSize(width: 680, height: 720)) {
            AnyView(NoteReader(noteID: id).environmentObject(model)
                .preferredColorScheme(Theme.scheme(model.settings)).tint(Theme.accent).font(DS.body))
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

/// A note in a window of its own, for reading: its links and files still open, and its checkboxes still tick.
private struct NoteReader: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    let noteID: String
    @StateObject private var reader = EditorController()
    @State private var file: NoteFile?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.library.trail(to: noteID).dropLast().map(\.title).joined(separator: " › ")).font(DS.small).foregroundStyle(.secondary)
                Text(model.library.node(noteID)?.title ?? file?.title ?? "").font(DS.title)
                if let tags = file?.tags, !tags.isEmpty { HStack(spacing: 6) { ForEach(tags, id: \.self) { TagChip(text: $0) } } }
            }
            .padding(.horizontal, 28).padding(.top, 22).padding(.bottom, 4)
            NoteEditorView(controller: reader, editable: false)
        }
        .background(DS.noteGround(scheme))
        .frame(minWidth: 380, minHeight: 300)
        .onAppear(perform: load)
        // the note was saved again in the main window: show what it says now
        .onChange(of: model.library.node(noteID)?.modified) { _, _ in load() }
        .onChange(of: model.settings.noteZoom) { _, _ in load() }
        .onChange(of: model.settings.showEndOfNote) { _, on in reader.showEndOfNote = on }
    }

    private func load() {
        guard let node = model.library.node(noteID), let f = try? model.store.readNote(node.url) else { return }
        let standard = TextStandard(face: model.settings.standardFace, size: model.settings.standardSize, scale: Double(model.settings.noteZoom) / 100)
        // already showing exactly this (a box was just ticked here): leave it, so the place in the note is kept
        if file != nil, reader.hasView, reader.standard == standard, reader.showPictures == f.showPictures, reader.pictureWidth == f.pictureWidth,
           reader.currentDoc() == f.doc { file = f; return }
        file = f
        reader.standard = standard
        reader.showPictures = f.showPictures; reader.pictureWidth = f.pictureWidth
        reader.showEndOfNote = model.settings.showEndOfNote
        let store = model.store, url = node.url
        reader.pictureProvider = { name in RichText.isPicture(name) ? NSImage(contentsOf: store.attachmentURL(name, of: url)) : nil }
        reader.onOpenFile = { name in model.preview(name, note: noteID) }
        reader.onOpenLink = { model.follow($0) }
        reader.noteTitle = { model.noteTitle($0) }
        // checkboxes tick here too; if the note has changed under this window, show what it says now instead
        reader.onTick = { number, done, words in
            if !model.tick(note: noteID, paragraph: number, done: done, words: words) { file = nil; load() }
        }
        reader.load(f.doc)
    }
}
