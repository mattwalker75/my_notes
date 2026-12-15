// Help › My Notes Help: the help pages (Help/<topic>.md, listed by Help/index.md — HelpBook in the core) in a
// window of their own, with the topics on the left, a search box over them and the page on the right. It works
// with no internet: the pages travel inside the app (Contents/Resources/Help).
//
// The Markdown is drawn here as ordinary SwiftUI views — no web view: HelpMarkdown splits a page into headings,
// paragraphs, lists, notes, code, tables and pictures; the words inside a block go through the system's inline
// Markdown reader (bold, italic, code, links). A link to another page (`keys.md`, or `help:keys`) opens it in this
// window, with Back; an http(s) link opens in the browser; anything else is ignored.
//
// Everything is read once, when the window opens (`HelpLibrary`): typing in the search box never reads the disk.
// Moving around (`HelpState`) is kept out of the view so the tests can drive it with no window.
// Other code opens a page with `model.showHelp("<topic>")`; every page opened by name is in `HelpPages`.
import SwiftUI
import AppKit
import MyNotesCore

/// The pages the app opens by name (a test checks each is in the real Help folder).
enum HelpPages {
    static let keys = "keys"
    static let openedByName = [keys]
}

// MARK: - the pages

/// The help pages, their text, their blocks and their pictures, kept in memory.
@MainActor
final class HelpLibrary: ObservableObject {
    /// Where the pages are looked for, in order (the first folder with an index.md wins).
    let places: [URL]
    @Published private(set) var book: HelpBook?
    /// Why there are no pages to show, as a sentence (nil when they were read).
    @Published private(set) var problem: String?
    /// Each topic's page text (for searching) and its blocks (for drawing).
    private(set) var pages: [String: String] = [:]
    private(set) var blocks: [String: [HelpMarkdown.Block]] = [:]
    /// Each picture, read the first time it is drawn (nil kept too: a missing picture is not looked for again).
    private var images: [String: NSImage?] = [:]
    /// How many times the pages were read, and how many pictures: the tests hold them still while searching.
    private(set) var loads = 0
    private(set) var picturesRead = 0

    init(places: [URL] = HelpLibrary.places()) { self.places = places }

    /// The folder `MYNOTES_HELP` names (development runs, with `MYNOTES_HOME`), the app's own Contents/Resources/Help,
    /// and in debug builds a Help folder in the current folder (`swift run` from the repo).
    nonisolated static func places(environment: [String: String] = ProcessInfo.processInfo.environment, bundle: Bundle = .main,
                       current: String = FileManager.default.currentDirectoryPath) -> [URL] {
        var out: [URL] = []
        if !(environment[Home.environmentKey] ?? "").isEmpty, let p = environment["MYNOTES_HELP"], !p.isEmpty {
            out.append(URL(fileURLWithPath: (p as NSString).expandingTildeInPath, isDirectory: true))
        }
        if let r = bundle.resourceURL { out.append(r.appendingPathComponent("Help", isDirectory: true)) }
        #if DEBUG
        out.append(URL(fileURLWithPath: current, isDirectory: true).appendingPathComponent("Help", isDirectory: true))
        #endif
        return out
    }

    static let missing = "The help pages are missing from this copy of My Notes. Installing the app again puts them back."

    /// Reads the pages (when the window opens).
    func load() {
        loads += 1
        images = [:]
        guard let folder = places.first(where: { FileManager.default.fileExists(atPath: $0.appendingPathComponent(HelpBook.indexName).path) }) else {
            book = nil; pages = [:]; blocks = [:]
            problem = HelpLibrary.missing
            return
        }
        do {
            let b = try HelpBook.load(folder)
            var p: [String: String] = [:]
            for t in b.topics { p[t.id] = b.page(t.id) }
            pages = p
            blocks = p.mapValues { HelpMarkdown.blocks($0) }
            book = b; problem = nil
        } catch {
            book = nil; pages = [:]; blocks = [:]
            problem = "The help pages in this copy of My Notes could not be read. Installing the app again puts them back. (\(error.localizedDescription))"
        }
    }

    /// Topics whose title or page holds every word (from memory).
    func search(_ query: String) -> [HelpTopic] { book?.search(query, pages: pages) ?? [] }

    /// A picture of Help/pictures, read once and kept; nil when it is not there.
    func image(_ file: String) -> NSImage? {
        if let kept = images[file] { return kept }
        picturesRead += 1
        let image = book?.pictureURL(file).flatMap { NSImage(contentsOf: $0) }
        images[file] = .some(image)
        return image
    }
}

// MARK: - moving around

/// Which page shows, the pages to go Back to, the search words and the topics they leave.
@MainActor
final class HelpState: ObservableObject {
    /// The Help window's (kept while it is closed, so it opens again where it was). Tests put in their own.
    static var shared = HelpState(library: HelpLibrary())

    enum Follow: Equatable {
        /// A page shown here.
        case page(String)
        /// A web address, for the Mac to open in the browser.
        case browser(URL)
        case nothing
    }

    let library: HelpLibrary
    @Published private(set) var selection: String?
    /// The pages left by following links, for Back.
    @Published private(set) var history: [String] = []
    @Published var query = "" { didSet { if query != oldValue { refresh() } } }
    @Published private(set) var shown: [HelpTopic] = []

    init(library: HelpLibrary) { self.library = library }

    var canGoBack: Bool { !history.isEmpty }

    /// What the list says when no page holds the words typed (nil while some do, or nothing is typed).
    var noMatch: String? {
        let words = query.trimmingCharacters(in: .whitespaces)
        return shown.isEmpty && !words.isEmpty && library.book != nil ? "No page mentions “\(words)”." : nil
    }

    /// The topics again, after the pages were read.
    func refresh() { shown = library.search(query) }

    /// A window opened again (not only brought forward): the page it showed, but no search words and no Back
    /// from last time.
    func startAfresh() {
        history = []
        query = ""
    }

    /// At `topic` when one is given; else where it was; else the first page. A page the search words hide clears
    /// them, so the page is listed on the left.
    func open(at topic: String?) {
        let first = library.book?.topics.first?.id
        if let topic {
            if !shown.contains(where: { $0.id == topic }) { query = "" }
            go(topic, remember: false)
        }
        else if selection == nil || library.book?.topic(selection ?? "") == nil { go(first, remember: false) }
    }

    /// Shows `id`. `remember`: a link was followed, so Back goes to the page before; otherwise (a page chosen on the
    /// left, or opened from elsewhere) there is no Back.
    func go(_ id: String?, remember: Bool) {
        guard let id, id != selection else { return }
        if remember, let current = selection { history.append(current) } else if !remember { history = [] }
        selection = id
    }

    func back() {
        guard let last = history.popLast() else { return }
        selection = last
    }

    /// A link in a page: another page here, a web address in the browser, nothing else.
    func follow(_ url: URL) -> Follow {
        let link = url.absoluteString
        if let topic = HelpMarkdown.topic(ofLink: link) {
            guard library.book?.topic(topic) != nil else { return .nothing }
            go(topic, remember: true)
            return .page(topic)
        }
        return HelpMarkdown.isWebAddress(link) ? .browser(url) : .nothing
    }
}

// MARK: - opening it

extension AppModel {
    /// Opens the Help window, or brings it forward, at `topic` (else where it was, else the first page).
    func showHelp(_ topic: String? = nil) { Windows.showHelp(topic, model: self) }
}

extension Windows {
    static let helpKey = "help"
    static let helpSize = NSSize(width: 1040, height: 720)
    static let helpMinimum = NSSize(width: 680, height: 420)

    static func showHelp(_ topic: String?, model: AppModel) {
        let state = HelpState.shared
        // the pages are read when the window opens (not when it is only brought forward)
        if window(key: helpKey) == nil { state.library.load(); state.startAfresh(); state.refresh() }
        state.open(at: topic)
        show(key: helpKey, title: "My Notes Help", size: helpSize, minSize: helpMinimum,
             make: { HelpNSWindow(contentRect: $0, styleMask: $1, backing: .buffered, defer: false) }) {
            AnyView(HelpWindowRoot(state: state).environmentObject(model))
        }
    }
}

/// The Help window: Esc clears a search and then closes it, and ⌘F puts the insertion point in its search box. ⌘F is taken here, before the
/// menus see it: Edit › Find in This Note… would otherwise open the find bar of a note in a window behind.
final class HelpNSWindow: NSWindow {
    /// Development runs only (`MYNOTES_HELP_WINDOW`): the window may be taller than the screen, for a picture of a whole page.
    var anySize = false

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        anySize ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if HelpNSWindow.isFind(event) { focusSearch(); return true }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            if HelpNSWindow.isFind(event) { focusSearch(); return }
            // Esc (not while letters are being put together with an input method: Esc belongs to that): with words
            // in the search box it takes the words away, as in the main window's search; with none it closes the window
            if event.keyCode == 53, event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty,
               !((firstResponder as? NSTextView)?.hasMarkedText() ?? false) {
                if HelpState.shared.query.isEmpty { close() } else { HelpState.shared.query = "" }
                return
            }
        }
        super.sendEvent(event)
    }

    /// ⌘F and nothing else (⇧⌘F is Go › Search…).
    static func isFind(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command
            && event.charactersIgnoringModifiers?.lowercased() == "f"
    }

    func focusSearch() {
        func field(in view: NSView) -> NSTextField? {
            if let f = view as? NSTextField, f.isEditable { return f }
            for v in view.subviews { if let f = field(in: v) { return f } }
            return nil
        }
        if let content = contentView, let f = field(in: content) { makeFirstResponder(f) }
    }
}

extension FindInNote {
    /// The Edit menu's Find items while the Help window is in front: Find in This Note… puts the insertion point in
    /// its search box, the others do nothing. False when another window is in front (the note's find, as before).
    static func runInHelp(_ action: NSTextFinder.Action, front: NSWindow?) -> Bool {
        guard let help = front as? HelpNSWindow else { return false }
        if action == .showFindInterface { help.focusSearch() } else { NSSound.beep() }
        return true
    }
}

/// ⌘? for Help › My Notes Help. SwiftUI drops "?" (and "/") as a menu key without a word (found Dec 15 2026), so
/// the key is put on the menu item here, again whenever the menus change, and the press itself is caught before
/// the menus, so it works whatever SwiftUI does to the item.
@MainActor
enum HelpMenuKey {
    static let title = "My Notes Help"
    private static var installed = false

    static func install(_ action: @escaping @MainActor () -> Void) {
        guard !installed else { return }
        installed = true
        for name in [NSMenu.didAddItemNotification, NSMenu.didChangeItemNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { mark() } }
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard isHelpKey(event) else { return event }
            MainActor.assumeIsolated { action() }
            return nil
        }
        mark()
    }

    /// Puts ⌘? on the Help menu's item (only when it is not there: setting it is itself a change of the menu).
    static func mark() {
        guard let item = NSApp.helpMenu?.items.first(where: { $0.title == title }),
              item.keyEquivalent != "?" || item.keyEquivalentModifierMask != .command else { return }
        item.keyEquivalent = "?"
        item.keyEquivalentModifierMask = .command
    }

    /// ⌘? (with the Shift that types "?" on most keyboards), and nothing else.
    static func isHelpKey(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.modifierFlags.intersection([.command, .option, .control]) == .command
            && event.charactersIgnoringModifiers == "?"
    }
}

/// Follows the app's look: its light or dark, its colour theme and its accent.
struct HelpWindowRoot: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var state: HelpState
    var body: some View {
        HelpView(state: state, library: state.library, look: "\(model.settings.theme) \(model.settings.accent) \(model.settings.look.rawValue)")
            .preferredColorScheme(Theme.scheme(model.settings))
            .tint(Theme.accent)
            .font(DS.body)
    }
}

// MARK: - the window's view

struct HelpView: View {
    @ObservedObject var state: HelpState
    @ObservedObject var library: HelpLibrary
    /// The theme and accent, as a value: the colours come from `Theme`, which SwiftUI does not watch.
    let look: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 250)
            Divider()
            page.frame(maxWidth: .infinity, maxHeight: .infinity).background(DS.noteGround(scheme))
        }
        .frame(minWidth: Windows.helpMinimum.width, minHeight: Windows.helpMinimum.height)
        .environment(\.openURL, OpenURLAction { url in
            switch state.follow(url) {
            case .page: return .handled
            case .browser: return .systemAction
            case .nothing: return .discarded
            }
        })
    }

    // ── the topics ──
    var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search the help", text: $state.query).textFieldStyle(.plain)
                if !state.query.isEmpty {
                    Button { state.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).help("Clear the search")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12)))
            .padding(12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if let book = library.book {
                        let ids = Set(state.shown.map(\.id))
                        ForEach(book.groups, id: \.title) { g in
                            let topics = g.topics.filter { ids.contains($0.id) }
                            if !topics.isEmpty {
                                Text(g.title.uppercased()).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                                    .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 3)
                                ForEach(topics) { row($0) }
                            }
                        }
                        if let none = state.noMatch {
                            Text(none).font(DS.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 8).padding(.top, 12)
                        }
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(DS.panel(scheme))
    }

    func row(_ t: HelpTopic) -> some View {
        let on = state.selection == t.id
        return Button { state.go(t.id, remember: false) } label: {
            Text(t.title).lineLimit(2).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(on ? Theme.accent.opacity(scheme == .dark ? 0.38 : 0.28) : Color.clear, in: RoundedRectangle(cornerRadius: DS.radiusSmall))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // ── the page ──
    @ViewBuilder var page: some View {
        if let problem = library.problem {
            VStack(alignment: .leading, spacing: DS.gap) {
                Text("Help").font(DS.title)
                Text(problem).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, 32).padding(.vertical, 26)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let id = state.selection {
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id("top")
                        if state.canGoBack {
                            Button { state.back() } label: { Label("Back", systemImage: "chevron.left") }
                                .buttonStyle(.borderless).foregroundStyle(.tint).padding(.bottom, 10)
                        }
                        if let blocks = library.blocks[id] {
                            // (made afresh for a new theme or accent: its colours come from `Theme`, and with the
                            // same blocks SwiftUI would keep the page as it was drawn)
                            HelpPage(blocks: blocks, library: library).id(look)
                        } else {
                            Text(library.book?.topic(id)?.title ?? "Help").font(DS.title)
                            Text("This page is missing. Choose another one on the left.").foregroundStyle(.secondary).padding(.top, 10)
                        }
                    }
                    .frame(maxWidth: HelpPage.column, alignment: .leading)
                    .padding(.horizontal, 32).padding(.vertical, 26)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: state.selection) { scroller.scrollTo("top", anchor: .top) }
            }
        } else {
            Text("Choose a page on the left.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - drawing a page

struct HelpPage: View {
    /// The widest the page's column goes.
    static let column: CGFloat = 720
    let blocks: [HelpMarkdown.Block]
    let library: HelpLibrary
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, block in
                view(block, first: i == 0)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder func view(_ block: HelpMarkdown.Block, first: Bool) -> some View {
        switch block {
        case .heading(let level, let t):
            Text(HelpPage.inline(t))
                .font(level == 1 ? DS.title : level == 2 ? DS.heading : DS.section)
                .padding(.top, first ? 0 : level == 1 ? 10 : level == 2 ? 12 : 4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let t):
            Text(HelpPage.inline(t)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        case .bullets(let items):
            list(items, numbered: nil)
        case .numbered(let start, let items):
            list(items, numbered: start)
        case .note(let t):
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "info.circle.fill").foregroundStyle(Theme.accent)
                Text(HelpPage.inline(t)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: DS.radiusSmall))
            .overlay(RoundedRectangle(cornerRadius: DS.radiusSmall).strokeBorder(Theme.accent.opacity(0.28)))
        case .code(let t):
            ScrollView(.horizontal) {
                Text(t).font(DS.mono).fixedSize().padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.panel(scheme), in: RoundedRectangle(cornerRadius: DS.radiusSmall))
            .overlay(RoundedRectangle(cornerRadius: DS.radiusSmall).strokeBorder(DS.edge(scheme)))
        case .table(let header, let rows):
            HelpTable(header: header, rows: rows)
        case .picture(let file, let caption):
            HelpPicture(image: library.image(file), caption: caption)
        }
    }

    func list(_ items: [HelpMarkdown.Item], numbered start: Int?) -> some View {
        // the number of each item at the outer level (steps under an item are not counted)
        var n = (start ?? 1) - 1
        let marks: [String] = items.map { item in
            if item.level > 0 { return "–" }
            n += 1
            return start == nil ? "•" : "\(n)."
        }
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(marks[i]).foregroundStyle(.secondary).monospacedDigit().frame(minWidth: start == nil || item.level > 0 ? 10 : 20, alignment: .trailing)
                    Text(HelpPage.inline(item.text)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, item.level > 0 ? 28 : 4)
            }
        }
    }

    /// The words of a block: bold, italic, code and links read by the system; words that are not Markdown the
    /// system can read are shown as they are.
    static func inline(_ s: String) -> AttributedString {
        guard var a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return AttributedString(s) }
        for run in a.runs where run.link != nil {
            a[run.range].foregroundColor = Theme.accent
            a[run.range].underlineStyle = .single
        }
        return a
    }
}

/// A table: the header in semibold on a faint ground, a thin line under each row, the words wrapping inside their
/// cells. Each column is as wide as it needs; the table is never wider than the page's column.
private struct HelpTable: View {
    let header: [String]
    let rows: [[String]]
    @Environment(\.colorScheme) private var scheme
    @State private var headerHeight: CGFloat = 0

    private struct HeaderHeight: PreferenceKey {
        static let defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
    }

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(header.enumerated()), id: \.offset) { _, words in
                    cell(words).fontWeight(.semibold)
                        .background(GeometryReader { g in Color.clear.preference(key: HeaderHeight.self, value: g.size.height) })
                }
            }
            Divider()
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, words in cell(words) }
                }
                Divider()
            }
        }
        .background(alignment: .top) { Color.primary.opacity(scheme == .dark ? 0.07 : 0.045).frame(height: headerHeight) }
        .onPreferenceChange(HeaderHeight.self) { headerHeight = $0 }
        .padding(.vertical, 2)
    }

    private func cell(_ words: String) -> some View {
        Text(HelpPage.inline(words)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10).padding(.vertical, 6)
    }
}

/// A picture, drawn at half its size in pixels (the pictures are taken at 2x) and scaled down to the column when
/// wider, never up; with rounded corners, a thin edge and its caption under it. A missing one is a quiet box.
struct HelpPicture: View {
    let image: NSImage?
    let caption: String
    @Environment(\.colorScheme) private var scheme

    /// The size a picture is drawn at: half its pixels, scaled down (keeping its shape) to fit `column`.
    static func size(pixels: CGSize, column: CGFloat) -> CGSize {
        let natural = CGSize(width: pixels.width / 2, height: pixels.height / 2)
        guard natural.width > max(column, 0), natural.width > 0 else { return natural }
        let k = max(column, 0) / natural.width
        return CGSize(width: max(column, 0), height: (natural.height * k).rounded())
    }

    /// A picture's real pixels, whatever size its file says it is (its dpi is not trusted).
    static func pixels(of image: NSImage) -> CGSize {
        let reps = image.representations
        let w = reps.map(\.pixelsWide).max() ?? 0, h = reps.map(\.pixelsHigh).max() ?? 0
        return w > 0 && h > 0 ? CGSize(width: w, height: h) : CGSize(width: image.size.width * 2, height: image.size.height * 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let image {
                Fit(pixels: HelpPicture.pixels(of: image)) {
                    Image(nsImage: image).resizable().interpolation(.high)
                        .clipShape(RoundedRectangle(cornerRadius: DS.radiusSmall))
                        .overlay(RoundedRectangle(cornerRadius: DS.radiusSmall).strokeBorder(DS.edge(scheme)))
                }
                .accessibilityElement()
                .accessibilityLabel(Text(HelpMarkdown.plainText(caption)))
                .accessibilityAddTraits(.isImage)
            } else {
                Label("This picture is missing.", systemImage: "photo").font(DS.secondary).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 90)
                    .background(DS.hover(scheme), in: RoundedRectangle(cornerRadius: DS.radiusSmall))
                    .overlay(RoundedRectangle(cornerRadius: DS.radiusSmall).strokeBorder(DS.edge(scheme), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
            if !caption.isEmpty {
                Text(HelpPage.inline(caption)).font(DS.small).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(image != nil)   // (VoiceOver reads it as the picture's own words)
            }
        }
        .padding(.vertical, 4)
    }

    /// Lays the picture out at `HelpPicture.size` for the width it is offered.
    private struct Fit: Layout {
        let pixels: CGSize
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            HelpPicture.size(pixels: pixels, column: proposal.width ?? .infinity)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for v in subviews { v.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
        }
    }
}
