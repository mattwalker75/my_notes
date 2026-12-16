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
            if model.missingFolder != nil {
                // the notes folder is not where it was: only that is shown, and nothing can be made in its place
                MissingFolderPane()
            } else {
                TabStrip()
                Divider()
                FoldersSplit(model: model, hidden: model.settings.foldersHidden, look: model.settings.theme + model.settings.accent)
            }
        }
        .toolbar {
            // back to the note that was open before (after following a link to another note, for one), and forward again
            ToolbarItemGroup(placement: .navigation) {
                Button { model.goBack() } label: { Image(systemName: "chevron.left") }
                    .help("Back to the note you were in before (⌃⌘←)").accessibilityLabel("Back").disabled(!model.canGoBack)
                Button { model.goForward() } label: { Image(systemName: "chevron.right") }
                    .help("Forward again (⌃⌘→)").accessibilityLabel("Forward").disabled(!model.canGoForward)
            }
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    RecentButton()
                    SearchBox().frame(width: 360)
                    FilterButton()
                }
            }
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

/// The folder tree on the left and the note on the right. The line between them is the Mac's own split-view line
/// (what HSplitView is made of): it drags the same as ever, 200 to 420 points wide. On top of that the folders can
/// be closed so the note has the whole window: drag the line past the narrowest the folders go (the Mac's own
/// collapse), click the grip on the line (like the drawer handle in My Business Manager), or press ⌃⌘S. The width
/// and whether they are closed are kept in the settings, so the window opens the same way.
private struct FoldersSplit: NSViewControllerRepresentable {
    let model: AppModel
    // passed in so that SwiftUI tells the split when they change (it skips the update when nothing passed in changed)
    let hidden: Bool
    let look: String
    func makeNSViewController(context: Context) -> FoldersController { FoldersController(model: model) }
    func updateNSViewController(_ c: FoldersController, context: Context) { c.update() }
}

/// The note side: the open note, kept in place (hidden, not removed) under the search results — taking its editor
/// away mid-typing is how the last words typed could be lost (review, Dec 7 2026).
private struct NoteArea: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        ZStack {
            if model.openNoteID != nil { NotePane().opacity(model.isSearching ? 0 : 1).allowsHitTesting(!model.isSearching).accessibilityHidden(model.isSearching) }
            else if !model.isSearching { EmptyNote() }
            if model.isSearching { SearchResults() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor
final class FoldersController: NSViewController {
    static let narrowest = CGFloat(AppSettings.foldersWidthRange.lowerBound), widest = CGFloat(AppSettings.foldersWidthRange.upperBound), noteNarrowest: CGFloat = 480
    private let model: AppModel
    private let split = NSSplitViewController()
    private let tree: NSHostingController<AnyView>
    private let note: NSHostingController<AnyView>
    private let treeItem: NSSplitViewItem
    let grip = GripView()
    /// Whether the mouse button is down; tests stand in for the real button.
    var mouseIsDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 == 1 }
    /// For tests: the first width and close are in place, the folders' width now, and whether they are closed.
    var isReady: Bool { ready && !sliding }
    var treeWidth: CGFloat { tree.view.frame.width }
    var foldersClosed: Bool { treeItem.isCollapsed }
    /// Where the line was when a drag on the grip began (0 = the folders were closed).
    private var gripDragStart: CGFloat = 0
    private var started = false
    /// The first width and close have been put in place; from then on the line's moves are kept.
    private var ready = false
    /// A close or open from the grip / ⌃⌘S is sliding: the line's moves are not the person's.
    private var sliding = false
    private var saveWidth: DispatchWorkItem?
    private var look = ""

    init(model: AppModel) {
        self.model = model
        tree = NSHostingController(rootView: FoldersController.styled(AnyView(TreePane()), model))
        note = NSHostingController(rootView: FoldersController.styled(AnyView(NoteArea()), model))
        treeItem = NSSplitViewItem(viewController: tree)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private static func styled(_ v: AnyView, _ model: AppModel) -> AnyView {
        AnyView(v.environmentObject(model).tint(Theme.accent).font(DS.body))
    }

    override func loadView() {
        view = NSView()
        treeItem.canCollapse = true
        treeItem.minimumThickness = Self.narrowest
        treeItem.maximumThickness = Self.widest
        // the folders keep their width while the window is resized; the note takes the change
        treeItem.holdingPriority = NSLayoutConstraint.Priority(rawValue: 260)
        let noteItem = NSSplitViewItem(viewController: note)
        noteItem.minimumThickness = Self.noteNarrowest
        noteItem.holdingPriority = NSLayoutConstraint.Priority(rawValue: 250)
        split.splitView.isVertical = true
        split.splitView.dividerStyle = .thin
        split.addSplitViewItem(treeItem)
        split.addSplitViewItem(noteItem)
        addChild(split)
        split.view.frame = view.bounds
        split.view.autoresizingMask = [.width, .height]
        view.addSubview(split.view)
        view.addSubview(grip)   // above the split, so it is never under the note
        grip.onClick = { [weak self] in self?.model.toggleFolders() }
        grip.onDragBegan = { [weak self] in
            guard let self else { return }
            self.gripDragStart = self.treeItem.isCollapsed ? 0 : self.tree.view.frame.width
        }
        grip.onDrag = { [weak self] dx in self?.gripDragged(dx) }
        NotificationCenter.default.addObserver(self, selector: #selector(lineMoved), name: NSSplitView.didResizeSubviewsNotification, object: split.splitView)
        look = model.settings.theme + model.settings.accent
        placeGrip()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // the first time it is in the window with room: the width last used, then closed if it was closed — after
        // this layout is over, not from inside it. Until then the line's moves are the window settling, not the person.
        if !started, view.window != nil, split.splitView.bounds.width > 0 {
            started = true
            split.splitView.setPosition(CGFloat(model.settings.foldersWidth), ofDividerAt: 0)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.split.splitView.setPosition(CGFloat(self.model.settings.foldersWidth), ofDividerAt: 0)
                self.treeItem.isCollapsed = self.model.settings.foldersHidden
                DispatchQueue.main.async { self.ready = true; self.update() }
            }
        }
        placeGrip()
    }

    /// The settings changed (or anything else in the model): follow a close / open asked for elsewhere, and a new look.
    func update() {
        let l = model.settings.theme + model.settings.accent
        if l != look {
            look = l
            tree.rootView = Self.styled(AnyView(TreePane()), model)
            note.rootView = Self.styled(AnyView(NoteArea()), model)
            grip.render()
        }
        guard ready, !sliding, treeItem.isCollapsed != model.settings.foldersHidden else { placeGrip(); return }
        let hide = model.settings.foldersHidden
        sliding = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.25
            ctx.allowsImplicitAnimation = true
            treeItem.animator().isCollapsed = hide
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.sliding = false
                self.lineMoved()
            }
        })
    }

    /// The line moved (dragged, the window resized, or a slide): keep the settings and the grip in step.
    @objc private func lineMoved() {
        placeGrip()
        guard ready, !sliding else { return }
        let closed = treeItem.isCollapsed
        if model.settings.foldersHidden != closed { model.settings.foldersHidden = closed }
        // only a width the person drags is kept: while the window lays itself out the line passes through other
        // places (it went by 420 at every start, and that was being saved)
        guard !closed, mouseIsDown() else { return }
        // the width is written once the line has stopped moving, not for every step of a drag
        saveWidth?.cancel()
        let w = Double(tree.view.frame.width)
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.treeItem.isCollapsed, abs(self.model.settings.foldersWidth - w) >= 1 else { return }
            self.model.settings.foldersWidth = min(max(w, AppSettings.foldersWidthRange.lowerBound), AppSettings.foldersWidthRange.upperBound)
        }
        saveWidth = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// A drag on the grip moves the line the same as dragging the line itself: wider, narrower, and past half the
    /// narrowest the folders go they close (as the Mac's own line does); dragged out from the edge they open again.
    private func gripDragged(_ dx: CGFloat) {
        guard ready, !sliding else { return }
        let x = gripDragStart + dx
        if x < Self.narrowest / 2 {
            if !treeItem.isCollapsed { treeItem.isCollapsed = true }
        } else {
            if treeItem.isCollapsed { treeItem.isCollapsed = false }
            split.splitView.setPosition(max(x, Self.narrowest), ofDividerAt: 0)
        }
        lineMoved()
    }

    /// The grip sits just right of the line, half-way down; at the window's left edge when the folders are closed.
    private func placeGrip() {
        let open = !treeItem.isCollapsed
        grip.open = open
        let x = open ? tree.view.frame.maxX + split.splitView.dividerThickness : 0
        let size = NSSize(width: GripView.width, height: GripView.height)
        grip.frame = NSRect(x: x, y: ((view.bounds.height - size.height) / 2).rounded(), width: size.width, height: size.height)
    }
}

/// The small tab on the line, with an arrow pointing the way a click goes. A click closes or opens the folders;
/// pressing and dragging it moves the line, just like dragging the line itself (Matt, Dec 8 2026). An AppKit view so
/// the drag can follow the mouse while the grip itself moves with the line.
@MainActor
final class GripView: NSView {
    static let width: CGFloat = 16, height: CGFloat = 52
    /// A press that moves less than this is a click.
    static let dragAfter: CGFloat = 3
    var open = true { didSet { if open != oldValue { render() } } }
    var onClick: () -> Void = {}
    var onDragBegan: () -> Void = {}
    var onDrag: (CGFloat) -> Void = { _ in }
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    private var hover = false { didSet { if hover != oldValue { render() } } }
    private var pressedAt: NSPoint?
    private var dragging = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(host)
        host.autoresizingMask = [.width, .height]
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        render()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func render() {
        host.rootView = AnyView(FoldersGrip(open: open, hover: hover || dragging).tint(Theme.accent))
        toolTip = open ? "Click to hide the folders so the note has the whole window (⌃⌘S), or drag to make them wider or narrower"
                       : "Click to show the folders (⌃⌘S), or drag them out"
        setAccessibilityLabel(open ? "Hide the folders" : "Show the folders")
    }

    override func layout() { super.layout(); host.frame = bounds }
    // every press lands here, not on the drawing inside
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }

    override func mouseDown(with event: NSEvent) { pressedAt = event.locationInWindow; dragging = false }
    override func mouseDragged(with event: NSEvent) {
        guard let start = pressedAt else { return }
        let dx = event.locationInWindow.x - start.x
        if !dragging {
            guard abs(dx) >= Self.dragAfter else { return }
            dragging = true
            onDragBegan()
            render()
        }
        onDrag(dx)
    }
    override func mouseUp(with event: NSEvent) {
        let wasDrag = dragging
        pressedAt = nil; dragging = false
        if wasDrag { render() } else { onClick() }
    }
    override func accessibilityPerformPress() -> Bool { onClick(); return true }
}

/// What the grip looks like.
private struct FoldersGrip: View {
    let open: Bool
    let hover: Bool
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let shape = UnevenRoundedRectangle(cornerRadii: .init(topLeading: 0, bottomLeading: 0, bottomTrailing: 7, topTrailing: 7))
        Image(systemName: open ? "chevron.left" : "chevron.right")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(hover ? Theme.accent : Color.secondary)
            .frame(width: GripView.width, height: GripView.height)
            .background(shape.fill(DS.bar(scheme)))
            .overlay(shape.strokeBorder(Color.primary.opacity(hover ? 0.28 : 0.16)))
            .accessibilityHidden(true)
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

/// The clock beside the search box: the notes changed most recently, to get back to what you were working on.
private struct RecentButton: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Button { model.showingRecent.toggle() } label: { Image(systemName: "clock") }
            .help("Recent notes: the ones you changed last")
            .accessibilityLabel("Recent notes")
            .popover(isPresented: $model.showingRecent, arrowEdge: .bottom) {
                RecentNotesList().environmentObject(model).tint(Theme.accent).font(DS.body)
            }
    }
}

/// The list the clock button shows: each recent note with where it is and when it was last changed. A click opens it.
struct RecentNotesList: View {
    @EnvironmentObject var model: AppModel
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; f.doesRelativeDateFormatting = true; return f }()

    var body: some View {
        let notes = model.recentNotes()
        VStack(alignment: .leading, spacing: 1) {
            Text("Recent notes").font(DS.small.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.bottom, 4)
            if notes.isEmpty { Text("No notes yet.").font(DS.secondary).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.bottom, 4) }
            ForEach(notes) { note in
                RecentRow(note: note, place: model.place(of: note.id), when: note.modified.map(RecentNotesList.time.string) ?? "",
                          tint: model.colorCode(of: note)?.tint, isOpen: note.id == model.openNoteID) {
                    model.showingRecent = false
                    model.reveal(note.id)
                }
            }
        }
        .padding(10)
        .frame(width: 400)
    }
}

private struct RecentRow: View {
    @Environment(\.colorScheme) private var scheme
    let note: Node
    let place: String
    let when: String
    let tint: Color?
    let isOpen: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "doc.text").font(.system(size: 13)).foregroundStyle(tint ?? Color.secondary).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(note.title).font(.system(size: 13, weight: isOpen ? .semibold : .medium)).lineLimit(1)
                    Text(isOpen ? (place.isEmpty ? "Open now" : "\(place) · open now") : place).font(DS.small).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 10)
                Text(when).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.vertical, 5).padding(.horizontal, 8)
            .background(hover ? DS.hover(scheme) : Color.clear, in: RoundedRectangle(cornerRadius: DS.radiusSmall))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct SearchBox: View {
    @EnvironmentObject var model: AppModel
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            // (while a colour code or tag is chosen, words typed narrow the notes it shows)
            TextField(model.filter == nil ? "Search every note and tag" : "Search these notes", text: $model.query)
                .textFieldStyle(.plain).focused($focused)
                .onExitCommand { model.endSearch() }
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

/// Beside the search box: shows every note with one colour code, or one tag, from every tab. Lit while one is chosen.
private struct FilterButton: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let on = model.filter
        Menu {
            Toggle("All Notes", isOn: Binding(get: { on == nil }, set: { _ in model.showFiltered(nil) }))
            Section("Colour Code") {
                let counts = Search.colorCodeCounts(model.library)
                if model.colorCodes.isEmpty { Button("No colour codes yet") {}.disabled(true) }
                ForEach(model.colorCodes) { code in
                    let f = SearchFilter.colorCode(code.name)
                    Toggle(isOn: Binding(get: { on?.key == f.key }, set: { model.showFiltered($0 ? f : nil) })) {
                        Label { Text("\(code.name) (\(counts[code.key] ?? 0))") } icon: { Image(nsImage: CodeColor.swatch(code.color)) }
                    }
                }
            }
            Section("Tag") {
                let tags = model.noteTags
                if tags.isEmpty { Button("No tags yet") {}.disabled(true) }
                ForEach(tags) { use in
                    let f = SearchFilter.tag(use.tag)
                    Toggle("\(use.tag) (\(use.count))", isOn: Binding(get: { on?.key == f.key }, set: { model.showFiltered($0 ? f : nil) }))
                }
            }
        } label: {
            Image(systemName: on == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, 4).padding(.vertical, -2)
        // lit while one is chosen, as a formatting bar button is while its style is on (a toolbar draws the symbol
        // itself in its own grey, whatever colour it is given)
        .background(on == nil ? Color.clear : Theme.accent.opacity(scheme == .dark ? 0.35 : 0.25), in: RoundedRectangle(cornerRadius: 6))
        .help(on == nil ? "Show every note with one colour code or one tag, from every tab"
              : "Showing the notes with one colour code or tag. Choose All Notes to see every note again.")
        .accessibilityLabel("Show notes by colour code or tag")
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

    /// The folder tree has the keys (it was clicked): the arrow keys then move through its rows.
    @FocusState private var hasKeys: Bool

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
              ScrollViewReader { scroller in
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
                // The keys in the tree (Matt, Dec 12 2026): a click anywhere in it gives it the keys, and then the arrow
                // keys move through the rows as in the Finder's lists (AppModel.treeKey), Return opens, and Delete (⌫,
                // or ⌘⌫ from the File menu) deletes the row — asked first, as ever. Clicking in the note, or Return on
                // a note, gives the keys back to the note.
                .focusable(true, interactions: .edit)
                .focused($hasKeys)
                .focusEffectDisabled()
                .simultaneousGesture(TapGesture().onEnded { hasKeys = true })
                .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return]) { press in
                    let key: AppModel.TreeKey
                    switch press.key {
                    case .upArrow: key = .up
                    case .downArrow: key = .down
                    case .leftArrow: key = .left
                    case .rightArrow: key = .right
                    default: key = .open
                    }
                    return model.treeKey(key) ? .handled : .ignored
                }
                .onKeyPress(phases: .down) { press in
                    // the Delete key (it arrives as the character 7F, which is none of SwiftUI's named keys), or the
                    // forward-delete key of a full keyboard
                    guard ["\u{7F}", "\u{08}", "\u{F728}"].contains(press.key.character), let id = model.selected else { return .ignored }
                    model.delete(id)
                    return .handled
                }
                // (File › Delete… with ⌘⌫ is only on while the tree has the keys: in a note ⌘⌫ deletes back to the
                // start of the line, and must go on doing that)
                .onChange(of: hasKeys) { _, now in if model.treeHasKeys != now { model.treeHasKeys = now } }
                // the row the keys moved to is kept in sight
                .onChange(of: model.selected) { _, id in if hasKeys, let id { scroller.scrollTo(id) } }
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
            TreeRow(node: node, depth: depth).id(node.id)
            if node.isContainer && model.expanded.contains(node.id) {
                TreeBranch(nodes: node.children, depth: depth + 1)
            }
        }
    }
}

struct TreeRow: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openSettings) private var openSettings
    let node: Node
    let depth: Int
    @State private var hover = false
    @State private var place: AppModel.DropPlace?
    static let height: CGFloat = 28

    /// The row's ground. A note marked with a colour code is tinted with that colour over its whole row (Matt chose
    /// this over a dot beside the name, Dec 11 2026); while it is the open note the tint is deeper.
    static func ground(on: Bool, hover: Bool, tint: Color?, scheme: ColorScheme) -> Color {
        if let tint {
            let dark = scheme == .dark
            return tint.opacity((on ? (dark ? 0.48 : 0.38) : (dark ? 0.26 : 0.18)) + (hover && !on ? 0.07 : 0))
        }
        return on ? Theme.accent.opacity(scheme == .dark ? 0.38 : 0.28) : (hover ? DS.hover(scheme) : Color.clear)
    }

    /// What resting the pointer on the row says: its name, its tags, its colour code, and for a tab or directory
    /// the colour codes of the notes inside it (what its dots mean).
    static func help(_ node: Node, code: ColorCode?, inside: [ColorCode]) -> String {
        var s = node.title
        if !node.tags.isEmpty { s += " — tags: \(node.tags.joined(separator: ", "))" }
        if let code { s += " — colour code: \(code.name)" }
        if !inside.isEmpty { s += " — notes in here are marked: \(inside.map(\.name).joined(separator: ", "))" }
        return s
    }

    var body: some View {
        let on = model.selected == node.id
        let open = model.expanded.contains(node.id)
        let code = model.colorCode(of: node)
        let inside = node.isContainer && model.settings.directoryColors ? model.colorCodes(in: node) : []
        HStack(spacing: 6) {
            if node.isContainer {
                Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary).frame(width: 12)
            } else { Color.clear.frame(width: 12, height: 1) }
            Image(systemName: node.isContainer ? (open ? "folder.fill" : "folder") : "doc.text")
                .font(.system(size: 13)).foregroundStyle(node.isContainer ? Theme.accent : (code?.tint ?? Color.secondary)).frame(width: 18)
            Text(node.title).font(.system(size: 13, weight: node.isContainer ? .medium : (on && code != nil ? .semibold : .regular))).lineLimit(1)
            Spacer(minLength: 4)
            // a directory has no colour of its own: a dot for each colour code of the notes inside it, at any depth
            if !inside.isEmpty { CodeDots(codes: inside) }
            if node.isContainer && !open && !node.children.isEmpty {
                Text("\(node.children.count)").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 6 + CGFloat(depth) * 16).padding(.trailing, 8)
        .frame(height: TreeRow.height)
        .background(TreeRow.ground(on: on, hover: hover, tint: code?.tint, scheme: scheme), in: RoundedRectangle(cornerRadius: DS.radiusSmall))
        // the open note keeps its colour, with an outline in it
        .overlay { if on, let code { RoundedRectangle(cornerRadius: DS.radiusSmall).strokeBorder(code.tint, lineWidth: 1.5) } }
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
        .help(TreeRow.help(node, code: code, inside: inside))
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
            Button("Duplicate") { model.duplicate(node.id) }
            if !node.isContainer { Button("Copy Link to This Note") { model.copyLink(to: node.id) } }
            Button("Tags…") { model.sheet = .tags(node.id) }
            if !node.isContainer {
                Menu("Colour Code") { ColorCodeItems(model: model, noteID: node.id) { model.settingsPane = "colours"; openSettings() } }
            }
            Menu("Move to Tab") {
                ForEach(model.library.tabs.filter { $0.id != model.library.tab(containing: node.id)?.id }) { tab in
                    Button(tab.title) { model.move(node.id, into: tab.id) }
                }
            }
            if node.isContainer { Button("Sort by Name") { model.sortByName(node.id) } }
            Divider()
            if !node.isContainer { Button("Export as PDF…") { model.exportPDF(node.id) } }
            Button(node.isContainer ? "Back Up This Directory…" : "Back Up This Note…") { model.backUp(node.id) }
            Button("Show in Finder") { model.showInFinder(node.id) }
            Divider()
            Button("Delete…", role: .destructive) { model.delete(node.id) }
        }
    }
}

/// The small dots on a tab's or directory's row: one for each colour code of the notes inside it.
private struct CodeDots: View {
    let codes: [ColorCode]
    private static let most = 6
    var body: some View {
        HStack(spacing: 3) {
            ForEach(codes.prefix(CodeDots.most)) { code in Circle().fill(code.tint).frame(width: 7, height: 7) }
            if codes.count > CodeDots.most { Text("+\(codes.count - CodeDots.most)").font(.system(size: 10)).foregroundStyle(.secondary) }
        }
        .accessibilityElement()
        .accessibilityLabel("Notes in here are marked: \(codes.map(\.name).joined(separator: ", "))")
    }
}

/// The colour codes to choose from for one note, with the one it has ticked: what the right-click menu's
/// "Colour Code" and the menu under the note's title hold. (The model is handed in: a menu is not part of the window
/// its row is in.)
struct ColorCodeItems: View {
    let model: AppModel
    let noteID: String
    /// Opens Settings › Colour Codes.
    let edit: () -> Void

    var body: some View {
        let current = model.library.node(noteID).flatMap { model.colorCode(of: $0) }?.key
        ForEach(model.colorCodes) { code in
            Toggle(isOn: Binding(get: { current == code.key }, set: { _ in model.setColorCode(code.name, note: noteID) })) {
                Label { Text(code.name) } icon: { Image(nsImage: CodeColor.swatch(code.color)) }
            }
        }
        if !model.colorCodes.isEmpty { Divider() }
        Toggle("No Colour", isOn: Binding(get: { current == nil }, set: { _ in model.setColorCode(nil, note: noteID) }))
        Divider()
        Button("Edit Colour Codes…", action: edit)
    }
}

/// A colour code written out: its colour and its name, in a small capsule.
struct CodeChip: View {
    let code: ColorCode
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(code.tint).frame(width: 8, height: 8)
            Text(code.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(code.tint.opacity(0.14), in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(code.tint.opacity(0.4)))
        .accessibilityElement().accessibilityLabel("Colour code: \(code.name)")
    }
}

/// Under the open note's title: the colour code it is marked with, and the menu to change it.
private struct NoteColorCode: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openSettings) private var openSettings
    let noteID: String

    var body: some View {
        let code = model.library.node(noteID).flatMap { model.colorCode(of: $0) }
        Menu {
            ColorCodeItems(model: model, noteID: noteID) { model.settingsPane = "colours"; openSettings() }
        } label: {
            if let code { CodeChip(code: code) }
            else { Label("Colour code", systemImage: "circle.dashed").font(DS.small).foregroundStyle(.secondary) }
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(code == nil ? "Mark this note with one of your colour codes" : "This note's colour code. Click to change it.")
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

/// In place of the tabs, the folder tree and the note while the notes folder the app knew is not there (a disk not
/// plugged in, a folder moved or renamed in the Finder): what happened, and the three ways on. Nothing is made in
/// the old place unless the person asks for it (Start New Notes There, asked again first).
struct MissingFolderPane: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateStyle = .none; f.timeStyle = .short; return f }()

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "folder.badge.questionmark").font(.system(size: 40)).foregroundStyle(.tertiary)
            Text("Your notes folder is not where it was").font(DS.heading)
            Text(MissingFolderPane.words(model.missingFolder?.path ?? ""))
                .font(DS.secondary).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 480).textSelection(.enabled)
            HStack(spacing: 10) {
                Button("Look Again") { model.lookAgain() }.keyboardShortcut(.defaultAction)
                    .help("Looks for the folder again and shows your notes if it is back")
                Button("Choose the Folder…") { model.chooseNotesFolder() }
                    .help("Choose the folder where it is now (the same as Settings › General › Notes folder)")
                Button("Start New Notes There") { model.startNewNotesThere() }
                    .help("Makes a new, empty notes folder in the old place (asked first)")
            }
            .padding(.top, 6)
            Text(model.lookedAgain.map { "Looked again at \(MissingFolderPane.time.string(from: $0)): the folder is still not there." } ?? " ")
                .font(DS.small).foregroundStyle(.secondary)
        }
        .padding(DS.pad)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.noteGround(scheme))
    }

    static func words(_ path: String) -> String {
        "My Notes kept your notes in \(path). That folder is not there now. If it is on a disk that is not plugged in, plug it in and click Look Again. If you moved or renamed it, choose it where it is now. Nothing has been changed."
    }
}

private struct NotePane: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            FormatBar(host: model, editor: model.editor)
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
                if let id = model.openNoteID, model.library.node(id).flatMap({ model.colorCode(of: $0) }) != nil { NoteColorCode(noteID: id) }
                // a click on a tag shows every note that has it, from every tab
                ForEach(model.openNote?.tags ?? [], id: \.self) { tag in
                    Button { model.showFiltered(.tag(tag)) } label: { TagChip(text: tag) }
                        .buttonStyle(.plain).help("Show every note tagged “\(tag)”")
                }
                Button { if let id = model.openNoteID { model.sheet = .tags(id) } } label: {
                    Label((model.openNote?.tags.isEmpty ?? true) ? "Add tags" : "Edit", systemImage: "tag").font(DS.small)
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Tags help search find this note")
                // a note without a colour code: the quiet way to give it one, after the tags
                if let id = model.openNoteID, model.library.node(id).flatMap({ model.colorCode(of: $0) }) == nil { NoteColorCode(noteID: id).padding(.leading, 6) }
                Spacer()
                SavedLine(savedAt: model.savedAt, problem: model.saveProblem)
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

/// When the note was last saved, at the right under its title (the main window's note and a note in its own
/// window). While the note holds words that could not be saved it says so instead, in orange, with the reason
/// for the pointer resting on it; the app is trying again by itself meanwhile (`AppModel.retryUnsaved`).
struct SavedLine: View {
    let savedAt: Date?
    let problem: String?
    static let time: DateFormatter = { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; f.doesRelativeDateFormatting = true; return f }()

    var body: some View {
        if let problem {
            Label(SavedLine.notSaved, systemImage: "exclamationmark.triangle.fill")
                .font(DS.small).foregroundStyle(.orange)
                .help(SavedLine.reason(problem))
        } else if let savedAt {
            Text("Saved \(SavedLine.time.string(from: savedAt))").font(DS.small).foregroundStyle(.secondary)
        }
    }

    static let notSaved = "Not saved yet. Trying again."
    /// What resting the pointer on "Not saved yet" says: why, and what happens now.
    static func reason(_ problem: String) -> String {
        (problem.hasSuffix(".") ? problem : problem + ".")
            + " My Notes tries again every 30 seconds, and whenever you come back to it. Until then your newest words are only in this window."
    }
}

/// The formatting controls. Always at the top of the note, in both views.
/// `host` is the note they act on: the main window's (the model) or a note in a window of its own.
struct FormatBar: View {
    let host: any NoteHost
    @ObservedObject var editor: EditorController
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { items }
            .frame(maxWidth: .infinity)
            .background(DS.bar(scheme))
    }

    /// The bar's controls in their row. All of it shows in the narrowest window (900 points) with the folders
    /// hidden and the picture slider out, as the guide says: `testTheWholeBarFitsTheNarrowestWindow` measures
    /// this row, so a control added here must leave it within that width.
    var items: some View {
        let s = editor.state
        return HStack(spacing: 2) {
            // first: the paragraph's style, and the list of the note's headings to go to one
            Menu {
                ForEach([0, 1, 2], id: \.self) { level in Button(FormatBar.styleName(level)) { editor.setHeading(level) } }
            } label: { Text(FormatBar.styleName(s.heading)).frame(width: 96, alignment: .leading) }
            .menuStyle(.borderlessButton).fixedSize().help("Make the paragraph a heading, a subheading or ordinary text")
            BarButton(symbol: "list.bullet.indent", on: editor.showingHeadings, help: "The headings in this note: choose one to go there") { editor.showingHeadings.toggle() }
                .popover(isPresented: $editor.showingHeadings, arrowEdge: .bottom) {
                    HeadingsList(headings: editor.headings()) { heading in
                        editor.showingHeadings = false
                        editor.jump(to: heading)
                    }
                }
            BarDivider()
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
            // (a heading is always bold: there Bold has nothing to change)
            BarButton(text: "B", on: s.bold, help: s.heading > 0 ? "A heading is always bold" : "Bold") { editor.toggleBold() }.disabled(s.heading > 0)
            BarButton(symbol: "italic", on: s.italic, help: "Italic") { editor.toggleItalic() }
            BarButton(symbol: "underline", on: s.underline, help: "Underline") { editor.toggleUnderline() }
            BarButton(symbol: "strikethrough", on: s.strike, help: "Strikethrough: a line through the words") { editor.toggleStrikethrough() }
            BarButton(symbol: "highlighter", on: s.highlight, help: "Highlight: yellow behind the words") { editor.toggleHighlight() }
            BarDivider()
            // one menu for lists, like the alignment: its label shows what the paragraph is now
            Menu {
                Button { editor.setList(.plain) } label: { Label("No List", systemImage: "xmark") }
                Button { editor.setList(.bullet) } label: { Label("Bulleted List", systemImage: "list.bullet") }
                Button { editor.setList(.number) } label: { Label("Numbered List", systemImage: "list.number") }
                Button { editor.setList(.check(false)) } label: { Label("Checklist", systemImage: "checklist") }
                Divider()
                Button { host.untickEveryBox() } label: { Label("Untick Every Box", systemImage: "square") }
            } label: {
                Label(FormatBar.listName(s.kind), systemImage: FormatBar.listSymbol(s.kind)).labelStyle(.titleAndIcon).frame(width: 92, alignment: .leading)
            }
            .menuStyle(.borderlessButton).fixedSize().help("Make the paragraph a bulleted list, a numbered list, a checklist, or plain text. Untick Every Box makes a checklist ready to use again.")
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
            BarButton(symbol: "link", help: "Add a link: to a web address, or to another note") { host.present(.link) }
            BarButton(symbol: "paperclip", help: "Attach files (or paste or drop them into the note)") { host.chooseFilesToAttach() }
            BarButton(symbol: "photo", on: editor.showPictures, help: editor.showPictures ? "Pictures are shown in the note. Click to show them as links." : "Pictures are links. Click to show them in the note.") {
                host.setShowPictures(!editor.showPictures)
            }
            if editor.showPictures {
                Slider(value: Binding(get: { Double(editor.pictureWidth) }, set: { host.setPictureWidth(Int($0)) }), in: 80...900)
                    .frame(width: 52).controlSize(.small).help("How large pictures are drawn in this note")
            }
            BarDivider()
            BarButton(symbol: "clock.arrow.circlepath", help: "Earlier versions of this note") { host.present(.versions) }
            // just after the versions button: other things to put in a note
            Menu {
                Button { editor.focus(); editor.insertRule() } label: { Label("Line Across the Page", systemImage: "minus") }
                Button { host.present(.newTable) } label: { Label("Table…", systemImage: "tablecells") }
                Menu {
                    ForEach(2...4, id: \.self) { n in Button("\(n) Columns") { editor.focus(); editor.insertColumns(n) } }
                } label: { Label("Side by Side", systemImage: "rectangle.split.3x1") }
            } label: {
                Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 22)
            }
            .menuStyle(.borderlessButton).fixedSize().help("Add a line across the page, a table, or things side by side")
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(minWidth: 0)
    }

    /// What the style menu says for a paragraph of this heading level.
    static func styleName(_ level: Int) -> String {
        switch level { case 1: return "Heading"; case 2: return "Subheading"; default: return "Ordinary Text" }
    }

    static func listName(_ k: ParaKind) -> String {
        switch k { case .plain, .heading, .rule, .table, .columns: return "No List"; case .bullet: return "Bullets"; case .number: return "Numbers"; case .check: return "Checklist" }
    }
    static func listSymbol(_ k: ParaKind) -> String {
        // "No List" keeps the list symbol (lines alone looked like the alignment menu beside it)
        switch k { case .plain, .heading, .bullet, .rule, .table, .columns: return "list.bullet"; case .number: return "list.number"; case .check: return "checklist" }
    }

    static func alignName(_ a: ParaAlign) -> String {
        switch a { case .left: return "Left"; case .center: return "Centre"; case .right: return "Right" }
    }
    static func alignSymbol(_ a: ParaAlign) -> String {
        switch a { case .left: return "text.alignleft"; case .center: return "text.aligncenter"; case .right: return "text.alignright" }
    }
}

/// The note's headings, in a popover under the formatting bar's headings button: a Heading at the left, a
/// Subheading set in under it. A click goes there. (Rows of its own, not a menu: pictures of the app can show it.)
struct HeadingsList: View {
    struct Row: Identifiable, Equatable {
        var id: Int
        var text: String
        var level: Int
        var indent: Int { level - 1 }
    }
    static let title = "Headings in this note"
    static let emptyWords = "This note has no headings yet. To make one, click in a line and choose Heading or Subheading from the first menu in the bar."
    static func rows(_ headings: [DocHeading]) -> [Row] {
        headings.enumerated().map { i, h in
            let words = h.text.trimmingCharacters(in: .whitespaces)
            return Row(id: i, text: words.isEmpty ? "(no words yet)" : words, level: h.level)
        }
    }

    let headings: [DocHeading]
    let choose: (DocHeading) -> Void

    var body: some View {
        let rows = HeadingsList.rows(headings)
        VStack(alignment: .leading, spacing: 4) {
            Text(HeadingsList.title).font(DS.small).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 2)
            if rows.isEmpty {
                Text(HeadingsList.emptyWords).font(DS.body).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 10).padding(.bottom, 4)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { row in HeadingRow(row: row) { choose(headings[row.id]) } }
                    }
                }
                .frame(maxHeight: 380)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 4)
        .frame(width: 290)
    }
}

private struct HeadingRow: View {
    let row: HeadingsList.Row
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Text(row.text)
                .font(row.level == 1 ? DS.body.weight(.semibold) : DS.body)
                .lineLimit(1).truncationMode(.tail)
                .padding(.leading, 10 + CGFloat(row.indent) * 18).padding(.trailing, 10).padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.accentColor.opacity(0.18) : .clear))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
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
                if let filter = model.filter {
                    FilterLine(filter: filter)
                    Text(FilterLine.count(hits.count, words: model.isSearchingWords)).font(DS.secondary).foregroundStyle(.secondary)
                } else {
                    Text(hits.isEmpty ? "Nothing found" : (hits.count == 1 ? "1 result" : "\(hits.count) results")).font(DS.heading)
                    if hits.isEmpty {
                        Text("Every word you type must be in the title, the tags or the text. Put # in front of a word to look only at tags.")
                            .font(DS.secondary).foregroundStyle(.secondary)
                    }
                }
                ForEach(hits) { hit in
                    let code = hit.kind == .note ? model.library.node(hit.id).flatMap { model.colorCode(of: $0) } : nil
                    Button { model.reveal(hit.id) } label: {
                        Card(padding: 12) {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: hit.kind == .note ? "doc.text" : (hit.kind == .tab ? "rectangle.topthird.inset.filled" : "folder"))
                                    .foregroundStyle(hit.kind == .note ? (code?.tint ?? Color.secondary) : Theme.accent).frame(width: 20)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(hit.title).font(DS.section)
                                    if !hit.place.isEmpty { Text(hit.place).font(DS.small).foregroundStyle(.secondary) }
                                    if !hit.snippet.isEmpty { Text(hit.snippet).font(DS.secondary).foregroundStyle(.secondary).lineLimit(2) }
                                    if !hit.tags.isEmpty || code != nil {
                                        HStack(spacing: 6) {
                                            if let code { CodeChip(code: code) }
                                            ForEach(hit.tags, id: \.self) { TagChip(text: $0) }
                                        }
                                    }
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

/// At the top of the search results while a colour code or tag is chosen: what is being shown, and an ✕ to take it off.
struct FilterLine: View {
    @EnvironmentObject var model: AppModel
    let filter: SearchFilter

    var body: some View {
        HStack(spacing: 8) {
            switch filter {
            case .colorCode(let name):
                Text("Notes marked").font(DS.heading)
                if let code = model.library.colorCode(named: name) { CodeChip(code: code) } else { Text(name).font(DS.heading) }
            case .tag(let tag):
                Text("Notes tagged").font(DS.heading)
                TagChip(text: tag)
            }
            Button { model.showFiltered(nil) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(.secondary) }
                .buttonStyle(.plain)
                .help("Take this off and show every note again")
                .accessibilityLabel("Take this off")
        }
    }

    /// The line under it: how many notes, and in what order.
    static func count(_ n: Int, words: Bool) -> String {
        if n == 0 {
            return words ? "None of these notes has every word you typed. Clear the search box to see them all." : "No note has this any more."
        }
        let notes = n == 1 ? "1 note" : "\(n) notes"
        return words ? "\(notes) with the words you typed, the most recently changed first." : "\(notes), the most recently changed first."
    }
}
