// The optional item by the clock (Settings › General; off to begin with): search the notes, reopen a recent one,
// start a new one, open the app, quit. Like Data Syncer's, it is a small panel, not a second app.
import SwiftUI
import MyNotesCore

struct MenuBarPanel: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    @FocusState private var searching: Bool
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; f.doesRelativeDateFormatting = true; return f }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search every note and tag", text: $query).textFieldStyle(.plain).focused($searching)
                    .onSubmit { if let first = hits.first { go(first.id) } }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).help("Clear the search")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12)))

            if Search.words(query).isEmpty {
                Text("Recent notes").font(DS.small.weight(.semibold)).foregroundStyle(.secondary)
                if model.missingFolder != nil { Text("Your notes folder is not where it was. Open My Notes to look for it.").font(DS.secondary).foregroundStyle(.secondary) }
                else if recent.isEmpty { Text("No notes yet.").font(DS.secondary).foregroundStyle(.secondary) }
                ForEach(recent) { n in
                    row(title: n.title, detail: place(n.id), trailing: n.modified.map(MenuBarPanel.time.string), symbol: "doc.text") { go(n.id) }
                }
            } else {
                let hits = hits   // searched once each time the panel is drawn
                Text(hits.isEmpty ? "Nothing found" : (hits.count == 1 ? "1 result" : "\(hits.count) results")).font(DS.small.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(hits.prefix(MenuBarPanel.shown)) { h in
                    row(title: h.title, detail: h.snippet.isEmpty ? h.place : h.snippet, trailing: nil, symbol: h.kind == .note ? "doc.text" : "folder") { go(h.id) }
                }
                if hits.count > MenuBarPanel.shown {
                    Button("Show all \(hits.count) in My Notes") { model.filter = nil; model.query = query; show() }.buttonStyle(.link).font(DS.small)
                }
            }
            Spacer(minLength: 0)
            Divider()
            HStack {
                Button { show(); if let t = model.targetContainer { model.sheet = .newNote(parent: t.id) } } label: { Label("New Note…", systemImage: "plus") }
                    .disabled(model.currentTab == nil)
                Button("Open My Notes") { show() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
        }
        .padding(12)
        // one fixed size: a panel whose height followed the search results came loose from the menu bar and drifted
        // down the screen as it shrank and grew (Matt, Dec 7 2026)
        .frame(width: 340, height: MenuBarPanel.height, alignment: .top)
        .font(DS.body)
        .onAppear { searching = true }
    }

    /// How many notes (or search results) the panel lists. Five: with six, rows that say where the note is no
    /// longer fitted the panel's fixed height and the buttons at the bottom were cut off (Matt, Dec 13 2026).
    static let shown = 5
    static let height: CGFloat = 400
    private var hits: [SearchHit] { Search.run(query, in: model.library, limit: 50) }
    private var recent: [Node] { MenuBarPanel.recent(model.library) }

    /// The notes changed most recently, newest first.
    static func recent(_ library: Library, count: Int = shown) -> [Node] {
        Array(library.all.filter { $0.kind == .note && $0.modified != nil }.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }.prefix(count))
    }

    private func place(_ id: String) -> String { model.library.trail(to: id).dropLast().map(\.title).joined(separator: " › ") }

    private func row(title: String, detail: String, trailing: String?, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if !detail.isEmpty { Text(detail).font(DS.small).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 6)
                if let trailing { Text(trailing).font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            .padding(.vertical, 3).padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func go(_ id: String) { show(); model.reveal(id); query = "" }

    /// Brings the main window forward (making it again if it was closed) and puts the panel away.
    private func show() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        // the panel is a window of its own kind; it goes away when another window becomes the key one
        for w in NSApp.windows where w.isVisible && String(describing: type(of: w)).contains("MenuBarExtra") { w.orderOut(nil) }
    }
}
