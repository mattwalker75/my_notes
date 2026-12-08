// The main window: coloured index tabs across the top, the folder tree on the left, and on the right the open note
// under its formatting bar (or the search results while something is typed in the search box).
import SwiftUI
import UniformTypeIdentifiers
import MyNotesCore

/// What is dragged: an item's id, with "tab:" in front for a tab.
private func dragItem(_ id: String, tab: Bool = false) -> NSItemProvider { NSItemProvider(object: ((tab ? "tab:" : "") + id) as NSString) }

private func droppedID(_ providers: [NSItemProvider], _ done: @escaping @MainActor (String) -> Void) -> Bool {
    guard let p = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
    _ = p.loadObject(ofClass: NSString.self) { value, _ in
        guard let s = value as? String else { return }
        Task { @MainActor in done(s) }
    }
    return true
}

struct MainWindow: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            TabStrip()
            Divider()
            FoldersSplit {
                // the open note stays in place under the search results (hidden, not removed): taking its editor away
                // mid-typing is how the last words typed could be lost (review, Dec 7 2026)
                ZStack {
                    if model.openNoteID != nil { NotePane().opacity(model.isSearching ? 0 : 1).allowsHitTesting(!model.isSearching).accessibilityHidden(model.isSearching) }
                    else if !model.isSearching { EmptyNote() }
                    if model.isSearching { SearchResults() }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) { SearchBox().frame(width: 360) }
            ToolbarItem(placement: .primaryAction) {
                SettingsLink { Image(systemName: "gearshape") }.help("Settings")
            }
        }
        .sheet(item: $model.sheet) { SheetView(sheet: $0) }
        .alert("My Notes", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") { model.problem = nil }
        } message: { Text(model.problem ?? "") }
        .overlay(alignment: .bottom) { Toast() }
    }
}

/// The folder tree on the left and the note on the right, with the line between them. Drag the line to make the
/// tree wider or narrower; drag it nearly to the left edge, click the grip on it, or press ⌃⌘S to close the tree
/// so the note has the whole window (like the drawer handle in My Business Manager). The width and whether it is
/// closed are kept in the settings, so the window opens the same way.
private struct FoldersSplit<Note: View>: View {
    @EnvironmentObject var model: AppModel
    @ViewBuilder var note: Note
    /// The width while the line is being dragged (nil when it isn't), so the settings are written once, at the end.
    @State private var dragging: CGFloat?
    /// While dragging: the tree would close if the line were let go here.
    @State private var wouldClose = false

    /// Let go of the line closer than this to the left edge and the tree closes.
    static var closeBelow: CGFloat { 120 }
    static var noteMin: CGFloat { 480 }

    var body: some View {
        GeometryReader { geo in
            let shown = dragging.map { !wouldClose && $0 > 0 } ?? !model.settings.foldersHidden
            let width = treeWidth(dragging ?? model.settings.foldersWidth, in: geo.size.width)
            HStack(spacing: 0) {
                if shown {
                    TreePane().frame(width: width)
                        .transition(.move(edge: .leading))
                    Divider()
                }
                note.frame(minWidth: Self.noteMin, maxWidth: .infinity, maxHeight: .infinity)
            }
            .clipped()
            // the part of the line that can be dragged: a few points either side of it (at the window's edge when closed)
            .overlay(alignment: .leading) {
                LineDragZone()
                    .offset(x: shown ? width - 3 : 0)
                    .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("folders"))
                        .onChanged { v in
                            wouldClose = v.location.x < Self.closeBelow
                            dragging = max(v.location.x, 0)
                        }
                        .onEnded { v in
                            let x = v.location.x
                            dragging = nil; wouldClose = false
                            if x < Self.closeBelow { model.settings.foldersHidden = true }
                            else {
                                model.settings.foldersWidth = Double(treeWidth(x, in: geo.size.width))
                                model.settings.foldersHidden = false
                            }
                        })
            }
            .overlay(alignment: .leading) {
                FoldersGrip(open: shown) { model.toggleFolders() }
                    .offset(x: shown ? width + 1 : 0)
            }
        }
        .coordinateSpace(name: "folders")
    }

    /// The tree's width: what was asked for, kept to its range and leaving the note its room.
    private func treeWidth(_ asked: CGFloat, in total: CGFloat) -> CGFloat {
        let r = AppSettings.foldersWidthRange
        let most = max(CGFloat(r.lowerBound), min(CGFloat(r.upperBound), total - Self.noteMin - 1))
        return min(max(asked, CGFloat(r.lowerBound)), most)
    }
}

/// An invisible strip over the line that shows the left–right arrows and takes the drag.
private struct LineDragZone: View {
    @State private var cursorPushed = false
    var body: some View {
        Color.clear.contentShape(Rectangle()).frame(width: 7).frame(maxHeight: .infinity)
            .onHover { inside in
                if inside, !cursorPushed { NSCursor.resizeLeftRight.push(); cursorPushed = true }
                else if !inside, cursorPushed { NSCursor.pop(); cursorPushed = false }
            }
            .onDisappear { if cursorPushed { NSCursor.pop(); cursorPushed = false } }
            .help("Drag to make the folders wider or narrower, or all the way left to close them")
    }
}

/// The small tab on the line: an arrow pointing the way it goes. Click to close the folders, click again to open them.
private struct FoldersGrip: View {
    let open: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var hover = false
    var body: some View {
        let shape = UnevenRoundedRectangle(cornerRadii: .init(topLeading: 0, bottomLeading: 0, bottomTrailing: 7, topTrailing: 7))
        Button(action: action) {
            Image(systemName: open ? "chevron.left" : "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(hover ? Theme.accent : Color.secondary)
                .frame(width: 16, height: 52)
                .background(shape.fill(DS.bar(scheme)))
                .overlay(shape.strokeBorder(Color.primary.opacity(hover ? 0.28 : 0.16)))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(open ? "Hide the folders so the note has the whole window (⌃⌘S)" : "Show the folders (⌃⌘S)")
        .accessibilityLabel(open ? "Hide the folders" : "Show the folders")
    }
}

/// A short message that goes away by itself ("The backup was saved…"), and the "working" line.
private struct Toast: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 8) {
            if let busy = model.busy {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(busy) }
                    .padding(.horizontal, 14).padding(.vertical, 8).background(.regularMaterial, in: Capsule())
            }
            if let notice = model.notice {
                Text(notice)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(.regularMaterial, in: Capsule())
                    .onTapGesture { model.notice = nil }
                    .task(id: notice) {
                        try? await Task.sleep(nanoseconds: 6_000_000_000)
                        if model.notice == notice { model.notice = nil }
                    }
            }
        }
        .font(DS.secondary)
        .padding(.bottom, 14)
        .animation(.easeOut(duration: 0.2), value: model.notice)
    }
}

private struct SearchBox: View {
    @EnvironmentObject var model: AppModel
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search every note and tag", text: $model.query)
                .textFieldStyle(.plain).focused($focused)
                .onExitCommand { model.query = "" }
            if !model.query.isEmpty {
                Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).help("Clear the search")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12)))
        .onChange(of: model.focusSearch) { _, _ in focused = true }
    }
}

// MARK: - tabs

private struct TabStrip: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var endTargeted = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(model.library.tabs) { tab in TabButton(tab: tab) }
                Button { model.sheet = .newTab } label: {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).frame(width: 28, height: 28)
                }
                .buttonStyle(.plain).help("New tab").padding(.leading, 2)
                // a tab dropped here, after the last one, goes to the end
                .onDrop(of: [UTType.text], isTargeted: $endTargeted) { providers in
                    TabDrop.dragging = nil
                    return droppedID(providers) { s in if s.hasPrefix("tab:") { model.moveTab(String(s.dropFirst(4)), before: nil) } }
                }
                .overlay(alignment: .leading) { if endTargeted { Rectangle().fill(Theme.accent).frame(width: 3, height: 24) } }
            }
            .padding(.horizontal, 12).padding(.top, 8)
        }
        .frame(height: 44, alignment: .bottom)
        .background(DS.bar(scheme))
    }
}

/// A drop on a tab: another tab lands before or after it (the half of the tab the pointer is over); a note or
/// directory goes into it.
private struct TabDrop: DropDelegate {
    /// The tab being dragged, if any (what is dragged can only be read when it is dropped; this says it sooner).
    @MainActor static var dragging: String?
    let model: AppModel
    let tab: Node
    let width: CGFloat
    @Binding var place: AppModel.DropPlace?

    private func at(_ info: DropInfo) -> AppModel.DropPlace {
        guard TabDrop.dragging != nil else { return .into }
        return info.location.x < width / 2 ? .before : .after
    }
    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [UTType.text]) }
    func dropEntered(info: DropInfo) { place = TabDrop.dragging == tab.id ? nil : at(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? { place = TabDrop.dragging == tab.id ? nil : at(info); return DropProposal(operation: .move) }
    func dropExited(info: DropInfo) { place = nil }
    func performDrop(info: DropInfo) -> Bool {
        let side = at(info)
        place = nil; TabDrop.dragging = nil
        return droppedID(info.itemProviders(for: [UTType.text])) { s in
            if s.hasPrefix("tab:") {
                let id = String(s.dropFirst(4))
                guard id != tab.id else { return }
                if side == .after { model.moveTab(id, after: tab.id) } else { model.moveTab(id, before: tab.id) }
            } else { model.move(s, into: tab.id) }   // from another tab: it lands at the top level of this one
        }
    }
}

private struct TabButton: View {
    @EnvironmentObject var model: AppModel
    let tab: Node
    @State private var place: AppModel.DropPlace?
    @State private var width: CGFloat = 80

    var body: some View {
        let on = tab.id == model.currentTab?.id
        // not a Button: a button takes the mouse press for itself, and a tab could then not be picked up and dragged
        Text(tab.title)
            .font(.system(size: 13, weight: on ? .bold : .medium))
            .foregroundStyle(Theme.tabText)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(height: on ? 34 : 29)
            .background(Theme.tab(tab.color).opacity(on ? 1 : 0.72),
                        in: UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 10))
            .background(GeometryReader { g in Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w } })
            // where a dragged tab would land (a bar at this tab's left or right edge), or that an item would go into this tab
            .overlay(alignment: place == .after ? .trailing : .leading) {
                if place == .before || place == .after { Rectangle().fill(Theme.tabText).frame(width: 3).padding(.vertical, 3) }
            }
            .overlay { if place == .into { UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 10).strokeBorder(Theme.tabText, lineWidth: 2) } }
            .contentShape(Rectangle())
            .onTapGesture { model.selectTab(tab.id) }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(tab.title)
        .help(tab.tags.isEmpty ? tab.title : "\(tab.title) — tags: \(tab.tags.joined(separator: ", "))")
        .onDrag { TabDrop.dragging = tab.id; return dragItem(tab.id, tab: true) }
        .onDrop(of: [UTType.text], delegate: TabDrop(model: model, tab: tab, width: width, place: $place))
        .contextMenu {
            Button("New Note…") { model.selectTab(tab.id); model.sheet = .newNote(parent: tab.id) }
            Button("New Directory…") { model.selectTab(tab.id); model.sheet = .newDirectory(parent: tab.id) }
            Divider()
            Button("Rename…") { model.sheet = .rename(tab.id) }
            Button("Tags…") { model.sheet = .tags(tab.id) }
            Menu("Colour") {
                ForEach(TabColors.all, id: \.self) { c in
                    Button { model.setColor(c, tab: tab.id) } label: {
                        Label(c.prefix(1).uppercased() + c.dropFirst(), systemImage: (tab.color ?? "yellow") == c ? "checkmark.circle.fill" : "circle.fill")
                    }
                }
            }
            Button("Sort by Name") { model.sortByName(tab.id) }
            Divider()
            Button("Back Up This Tab…") { model.backUp(tab.id) }
            Button("Show in Finder") { model.showInFinder(tab.id) }
            Divider()
            Button("Delete…", role: .destructive) { model.delete(tab.id) }
        }
    }
}

// MARK: - the folder tree

private struct TreePane: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var targeted = false

    /// Where the two buttons put a new note or directory, and whether that is the tab itself.
    private var target: Node? { model.targetContainer }
    private var inTab: Bool { target == nil || target?.id == model.currentTab?.id }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { if let t = model.targetContainer { model.sheet = .newNote(parent: t.id) } } label: {
                    Label("Note", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .help(inTab ? "New note at the top level of this tab" : "New note in “\(target?.title ?? "")”")
                Button { if let t = model.targetContainer { model.sheet = .newDirectory(parent: t.id) } } label: {
                    Label("Directory", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .help(inTab ? "New directory at the top level of this tab" : "New directory in “\(target?.title ?? "")”")
            }
            .controlSize(.regular)
            .disabled(model.currentTab == nil)
            .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, inTab ? 10 : 4)
            // where the two buttons put things, said in words, with the way back to the top level right there
            if !inTab, let target {
                HStack(spacing: 6) {
                    Text("New items go in “\(target.title)”").font(DS.small).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    Button("Top Level") { model.selected = nil }
                        .buttonStyle(.link).font(DS.small)
                        .help("Select nothing, so new notes and directories go at the top level of this tab")
                }
                .padding(.horizontal, 12).padding(.bottom, 6)
            }
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        if let tab = model.currentTab {
                            if tab.children.isEmpty {
                                Text("Nothing in this tab yet. Use the buttons above to add a note or a directory.")
                                    .font(DS.secondary).foregroundStyle(.secondary).padding(12)
                            }
                            TreeBranch(nodes: tab.children, depth: 0)
                        } else {
                            Text("Make a tab with the + at the top to start.").font(DS.secondary).foregroundStyle(.secondary).padding(12)
                        }
                    }
                    .padding(.horizontal, 6).padding(.bottom, 12)
                    // as tall as the pane even with one row in it, so the empty space below the rows is part of
                    // this view and a click there is heard (a click on the scroll view's own empty space is not)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
                    .contentShape(Rectangle())
                    // a click beside or below the rows selects nothing: new notes and directories then go at the
                    // top level of the tab. (The rows answer their own clicks first.)
                    .onTapGesture { model.selected = nil }
                    .contextMenu {
                        if let tab = model.currentTab {
                            Button("New Note at the Top Level…") { model.selected = nil; model.sheet = .newNote(parent: tab.id) }
                            Button("New Directory at the Top Level…") { model.selected = nil; model.sheet = .newDirectory(parent: tab.id) }
                        }
                    }
                }
            }
            // a drop on the empty part of the pane puts the item at the top level of this tab
            .onDrop(of: [UTType.text], isTargeted: $targeted) { providers in
                droppedID(providers) { s in if !s.hasPrefix("tab:"), let t = model.currentTab { model.move(s, into: t.id) } }
            }
            .overlay { if targeted { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.accent, lineWidth: 2).padding(3) } }
        }
        .background(DS.panel(scheme))
    }
}

private struct TreeBranch: View {
    @EnvironmentObject var model: AppModel
    let nodes: [Node]
    let depth: Int
    var body: some View {
        ForEach(nodes) { node in
            TreeRow(node: node, depth: depth)
            if node.isContainer && model.expanded.contains(node.id) {
                TreeBranch(nodes: node.children, depth: depth + 1)
            }
        }
    }
}

private struct TreeRow: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    let node: Node
    let depth: Int
    @State private var hover = false
    @State private var place: AppModel.DropPlace?
    static let height: CGFloat = 28

    var body: some View {
        let on = model.selected == node.id
        let open = model.expanded.contains(node.id)
        HStack(spacing: 6) {
            if node.isContainer {
                Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary).frame(width: 12)
            } else { Color.clear.frame(width: 12, height: 1) }
            Image(systemName: node.isContainer ? (open ? "folder.fill" : "folder") : "doc.text")
                .font(.system(size: 13)).foregroundStyle(node.isContainer ? Theme.accent : Color.secondary).frame(width: 18)
            Text(node.title).font(.system(size: 13, weight: node.isContainer ? .medium : .regular)).lineLimit(1)
            Spacer(minLength: 4)
            if node.isContainer && !open && !node.children.isEmpty {
                Text("\(node.children.count)").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 6 + CGFloat(depth) * 16).padding(.trailing, 8)
        .frame(height: TreeRow.height)
        .background((on ? Theme.accent.opacity(scheme == .dark ? 0.38 : 0.28) : (hover ? DS.hover(scheme) : Color.clear)), in: RoundedRectangle(cornerRadius: DS.radiusSmall))
        // where a drop would land: a line above (before this row), a line below (after it), or a ring (into the directory)
        .overlay {
            switch place {
            case .before?: VStack { Rectangle().fill(Theme.accent).frame(height: 2.5); Spacer() }.padding(.leading, 6 + CGFloat(depth) * 16)
            case .after?: VStack { Spacer(); Rectangle().fill(Theme.accent).frame(height: 2.5) }.padding(.leading, 6 + CGFloat(depth) * 16)
            case .into?: RoundedRectangle(cornerRadius: DS.radiusSmall).strokeBorder(Theme.accent, lineWidth: 2)
            case nil: EmptyView()
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture {
            if node.isContainer { model.selected = node.id; model.toggle(node.id) } else { model.open(node.id) }
        }
        .help(node.tags.isEmpty ? node.title : "\(node.title) — tags: \(node.tags.joined(separator: ", "))")
        .onDrag { TabDrop.dragging = nil; return dragItem(node.id) }
        .onDrop(of: [UTType.text], delegate: RowDrop(model: model, node: node, height: TreeRow.height, place: $place))
        .contextMenu {
            if node.isContainer {
                Button("New Note…") { model.sheet = .newNote(parent: node.id) }
                Button("New Directory…") { model.sheet = .newDirectory(parent: node.id) }
                Divider()
            } else {
                Button("Open") { model.open(node.id) }
                Button("Open in a New Window") { Windows.showNote(node.id, model: model) }
                Divider()
            }
            Button("Rename…") { model.sheet = .rename(node.id) }
            Button("Tags…") { model.sheet = .tags(node.id) }
            Menu("Move to Tab") {
                ForEach(model.library.tabs.filter { $0.id != model.library.tab(containing: node.id)?.id }) { tab in
                    Button(tab.title) { model.move(node.id, into: tab.id) }
                }
            }
            if node.isContainer { Button("Sort by Name") { model.sortByName(node.id) } }
            Divider()
            Button(node.isContainer ? "Back Up This Directory…" : "Back Up This Note…") { model.backUp(node.id) }
            Button("Show in Finder") { model.showInFinder(node.id) }
            Divider()
            Button("Delete…", role: .destructive) { model.delete(node.id) }
        }
    }
}

/// A drop on a row of the tree: the place depends on how far down the row the pointer is (AppModel.dropPlace).
private struct RowDrop: DropDelegate {
    let model: AppModel
    let node: Node
    let height: CGFloat
    @Binding var place: AppModel.DropPlace?

    private func at(_ info: DropInfo) -> AppModel.DropPlace { AppModel.dropPlace(y: info.location.y, height: height, isContainer: node.isContainer) }
    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [UTType.text]) }
    func dropEntered(info: DropInfo) { place = at(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? { place = at(info); return DropProposal(operation: .move) }
    func dropExited(info: DropInfo) { place = nil }
    func performDrop(info: DropInfo) -> Bool {
        let where_ = at(info)
        place = nil
        return droppedID(info.itemProviders(for: [UTType.text])) { s in if !s.hasPrefix("tab:") { model.drop(s, on: node.id, place: where_) } }
    }
}

// MARK: - the note

private struct EmptyNote: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "note.text").font(.system(size: 40)).foregroundStyle(.tertiary)
            Text("No note is open").font(DS.heading)
            Text("Choose a note on the left, or make a new one.").font(DS.secondary).foregroundStyle(.secondary)
            Button("New Note…") { if let t = model.targetContainer { model.sheet = .newNote(parent: t.id) } }
                .disabled(model.currentTab == nil).padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.noteGround(scheme))
    }
}

private struct NotePane: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            FormatBar(editor: model.editor)
            Divider()
            // one layout for both views, so switching keeps the same editor: in the page view the note is a sheet
            // of paper on a desk, in the plain view it fills the pane
            let paper = model.settings.paperView
            VStack(spacing: 0) {
                NoteHeader().padding(.horizontal, paper ? 44 : 28).padding(.top, paper ? 34 : 22)
                NoteEditorView(controller: model.editor, inset: NSSize(width: paper ? 40 : 24, height: 24))
            }
            .frame(maxWidth: paper ? 780 : .infinity)
            .background(paper ? DS.page(scheme) : DS.noteGround(scheme))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: paper ? 8 : 0, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: paper ? 8 : 0))
            .shadow(color: paper ? .black.opacity(scheme == .dark ? 0.5 : 0.16) : .clear, radius: 12, y: 3)
            .padding(.top, paper ? 22 : 0).padding(.horizontal, paper ? 24 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(paper ? DS.desk(scheme) : DS.noteGround(scheme))
        }
    }
}

/// Where the note is, its title (type to rename), its tags and when it was last saved.
private struct NoteHeader: View {
    @EnvironmentObject var model: AppModel
    @State private var title = ""
    @FocusState private var titleFocused: Bool
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; f.doesRelativeDateFormatting = true; return f }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let id = model.openNoteID {
                Text(model.library.trail(to: id).dropLast().map(\.title).joined(separator: " › "))
                    .font(DS.small).foregroundStyle(.secondary).lineLimit(1)
            }
            TextField("Title", text: $title)
                .textFieldStyle(.plain).font(DS.title).focused($titleFocused)
                .onSubmit { commit(); model.editor.focus() }
                .onChange(of: titleFocused) { _, now in if !now { commit() } }
            HStack(spacing: 6) {
                ForEach(model.openNote?.tags ?? [], id: \.self) { TagChip(text: $0) }
                Button { if let id = model.openNoteID { model.sheet = .tags(id) } } label: {
                    Label((model.openNote?.tags.isEmpty ?? true) ? "Add tags" : "Edit", systemImage: "tag").font(DS.small)
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Tags help search find this note")
                Spacer()
                if let saved = model.savedAt {
                    Text("Saved \(NoteHeader.time.string(from: saved))").font(DS.small).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 4)
        .onAppear { title = model.openNote?.title ?? "" }
        .onChange(of: model.openNoteID) { _, _ in title = model.openNote?.title ?? "" }
        .onChange(of: model.openNote?.title) { _, new in if !titleFocused { title = new ?? "" } }
    }

    private func commit() {
        guard let id = model.openNoteID else { return }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { title = model.openNote?.title ?? "" } else {
            model.rename(id, to: t)
            // refused (another note here has that name): the box shows the note's real title again
            if model.openNote?.title != t { title = model.openNote?.title ?? "" }
        }
    }
}

/// The formatting controls. Always at the top of the note, in both views.
struct FormatBar: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var editor: EditorController
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let s = editor.state
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                Menu {
                    Button("Standard") { editor.setFace("") }
                    Divider()
                    ForEach(RichText.faces, id: \.self) { f in Button(f) { editor.setFace(f) } }
                } label: { Text(s.face.isEmpty ? "Standard" : s.face).frame(width: 118, alignment: .leading) }
                .menuStyle(.borderlessButton).fixedSize().help("Typeface")
                Menu {
                    ForEach(RichText.sizes, id: \.self) { z in Button(Doc.sizeLabel(z)) { editor.setSize(z) } }
                } label: { Text(Doc.sizeLabel(s.size)).frame(width: 26, alignment: .leading) }
                .menuStyle(.borderlessButton).fixedSize().help("Text size")
                BarDivider()
                BarButton(text: "B", on: s.bold, help: "Bold") { editor.toggleBold() }
                BarButton(symbol: "italic", on: s.italic, help: "Italic") { editor.toggleItalic() }
                BarButton(symbol: "underline", on: s.underline, help: "Underline") { editor.toggleUnderline() }
                BarDivider()
                // one menu for lists, like the alignment: its label shows what the paragraph is now
                Menu {
                    Button { editor.setList(.plain) } label: { Label("No List", systemImage: "xmark") }
                    Button { editor.setList(.bullet) } label: { Label("Bulleted List", systemImage: "list.bullet") }
                    Button { editor.setList(.check(false)) } label: { Label("Checklist", systemImage: "checklist") }
                } label: {
                    Label(FormatBar.listName(s.kind), systemImage: FormatBar.listSymbol(s.kind)).labelStyle(.titleAndIcon).frame(width: 92, alignment: .leading)
                }
                .menuStyle(.borderlessButton).fixedSize().help("Make the paragraph a bulleted list, a checklist, or plain text")
                BarButton(symbol: "decrease.indent", help: "Move out (Shift-Tab)") { editor.outdent() }
                BarButton(symbol: "increase.indent", help: "Move in (Tab)") { editor.indent() }
                BarDivider()
                // one menu, like the typeface and size: its label shows how the paragraph is lined up now
                Menu {
                    ForEach(ParaAlign.allCases, id: \.self) { a in
                        Button { editor.setAlign(a) } label: { Label(FormatBar.alignName(a), systemImage: FormatBar.alignSymbol(a)) }
                    }
                } label: {
                    Label(FormatBar.alignName(s.align), systemImage: FormatBar.alignSymbol(s.align)).labelStyle(.titleAndIcon).frame(width: 74, alignment: .leading)
                }
                .menuStyle(.borderlessButton).fixedSize().help("Line the paragraph up on the left, in the centre or on the right")
                BarDivider()
                BarButton(symbol: "link", help: "Add a link") { model.sheet = .link }
                BarButton(symbol: "paperclip", help: "Attach files (or paste or drop them into the note)") { model.chooseFilesToAttach() }
                BarButton(symbol: "photo", on: editor.showPictures, help: editor.showPictures ? "Pictures are shown in the note. Click to show them as links." : "Pictures are links. Click to show them in the note.") {
                    model.setShowPictures(!editor.showPictures)
                }
                if editor.showPictures {
                    Slider(value: Binding(get: { Double(editor.pictureWidth) }, set: { model.setPictureWidth(Int($0)) }), in: 80...900)
                        .frame(width: 90).controlSize(.small).help("How large pictures are drawn in this note")
                }
                BarDivider()
                BarButton(symbol: "clock.arrow.circlepath", help: "Earlier versions of this note") { model.sheet = .versions }
                // just after the versions button: other things to put in a note
                Menu {
                    Button { editor.focus(); editor.insertRule() } label: { Label("Line Across the Page", systemImage: "minus") }
                    Button { model.sheet = .newTable } label: { Label("Table…", systemImage: "tablecells") }
                    Menu {
                        ForEach(2...4, id: \.self) { n in Button("\(n) Columns") { editor.focus(); editor.insertColumns(n) } }
                    } label: { Label("Side by Side", systemImage: "rectangle.split.3x1") }
                } label: {
                    Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 22)
                }
                .menuStyle(.borderlessButton).fixedSize().help("Add a line across the page, a table, or things side by side")
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(minWidth: 0)
        }
        .frame(maxWidth: .infinity)
        .background(DS.bar(scheme))
    }

    static func listName(_ k: ParaKind) -> String {
        switch k { case .plain, .rule, .table, .columns: return "No List"; case .bullet: return "Bullets"; case .check: return "Checklist" }
    }
    static func listSymbol(_ k: ParaKind) -> String {
        // "No List" keeps the list symbol (lines alone looked like the alignment menu beside it)
        switch k { case .plain, .bullet, .rule, .table, .columns: return "list.bullet"; case .check: return "checklist" }
    }

    static func alignName(_ a: ParaAlign) -> String {
        switch a { case .left: return "Left"; case .center: return "Centre"; case .right: return "Right" }
    }
    static func alignSymbol(_ a: ParaAlign) -> String {
        switch a { case .left: return "text.alignleft"; case .center: return "text.aligncenter"; case .right: return "text.alignright" }
    }
}

extension Doc {
    static func sizeLabel(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d) }
}

// MARK: - search results

private struct SearchResults: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let hits = model.hits
        ScrollView {
            VStack(alignment: .leading, spacing: DS.gap) {
                Text(hits.isEmpty ? "Nothing found" : (hits.count == 1 ? "1 result" : "\(hits.count) results")).font(DS.heading)
                if hits.isEmpty {
                    Text("Every word you type must be in the title, the tags or the text. Put # in front of a word to look only at tags.")
                        .font(DS.secondary).foregroundStyle(.secondary)
                }
                ForEach(hits) { hit in
                    Button { model.reveal(hit.id) } label: {
                        Card(padding: 12) {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: hit.kind == .note ? "doc.text" : (hit.kind == .tab ? "rectangle.topthird.inset.filled" : "folder"))
                                    .foregroundStyle(hit.kind == .note ? Color.secondary : Theme.accent).frame(width: 20)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(hit.title).font(DS.section)
                                    if !hit.place.isEmpty { Text(hit.place).font(DS.small).foregroundStyle(.secondary) }
                                    if !hit.snippet.isEmpty { Text(hit.snippet).font(DS.secondary).foregroundStyle(.secondary).lineLimit(2) }
                                    if !hit.tags.isEmpty { HStack(spacing: 6) { ForEach(hit.tags, id: \.self) { TagChip(text: $0) } } }
                                }
                                Spacer()
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.palette?.panel ?? Color(nsColor: .windowBackgroundColor))
    }
}
