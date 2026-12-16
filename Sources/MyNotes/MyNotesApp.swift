// The app: one main window (tabs, folder tree, the note), Settings, and the separate preview and reading windows.
import SwiftUI
import AppKit
import MyNotesCore

@main
struct MyNotesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    /// Whether the item by the clock is there. Written only when it really changes: macOS writes the value it was
    /// given straight back, and a plain binding to the settings turned that into "the settings changed" → every
    /// scene rebuilt → written back again, without end (the app crashed at launch, Dec 7 2026).
    private var menuBarShown: Binding<Bool> {
        Binding(get: { model.settings.menuBarItem }, set: { if $0 != model.settings.menuBarItem { model.settings.menuBarItem = $0 } })
    }

    var body: some Scene {
        Window("My Notes", id: "main") {
            MainWindow()
                .environmentObject(model)
                .preferredColorScheme(Theme.scheme(model.settings))
                .tint(Theme.accent)
                .font(DS.body)
                .frame(minWidth: 900, minHeight: 280)
                .onAppear {
                    AppDelegate.mayQuit = { model.leaveEverything() }
                    AppDelegate.save = { model.saveEverything() }
                    HelpMenuKey.install { model.showHelp() }
                    model.startAutomaticBackups()
                    DevHooks.run(model)
                }
        }
        .defaultSize(width: 1240, height: 800)
        .commands { AppCommands(model: model) }

        // the optional item by the clock (Settings › General): search, recent notes, new note, open, quit
        MenuBarExtra(isInserted: menuBarShown) {
            MenuBarPanel()
                .environmentObject(model)
                .preferredColorScheme(Theme.scheme(model.settings))
                .tint(Theme.accent)
        } label: {
            Image(systemName: "note.text").accessibilityLabel("My Notes")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(model)
                .preferredColorScheme(Theme.scheme(model.settings))
                .tint(Theme.accent)
                .font(DS.body)
        }
    }
}

/// The app's menus. Each menu is a type of its own, and each menu's items are small views of their own: written as
/// one long list inside the App, SwiftUI's type for the menus became deep enough to overflow the stack when the
/// menus were rebuilt while a window was opening (a crash found Dec 7 2026).
struct AppCommands: Commands {
    @ObservedObject var model: AppModel
    var body: some Commands {
        CommandGroup(replacing: .newItem) { FileItems(model: model) }
        CommandGroup(replacing: .saveItem) {
            Button("Save Now") { model.saveEverything() }.keyboardShortcut("s").disabled(!model.anyNoteOpen)
        }
        CommandGroup(after: .pasteboard) { FindItems(model: model) }
        CommandMenu("Format") {
            FormatStyleItems(model: model)
            Divider()
            FormatParagraphItems(model: model)
            Divider()
            FormatInsertItems(model: model)
        }
        CommandGroup(after: .toolbar) { ViewItems(model: model) }
        CommandMenu("Go") { GoItems(model: model) }
        // (the Help menu itself stays the Mac's, with its search field on top)
        CommandGroup(replacing: .help) { HelpItems(model: model) }
    }
}

private struct HelpItems: View {
    let model: AppModel
    var body: some View {
        // ⌘? (SwiftUI drops "?" as a menu key: `HelpMenuKey` puts it on this item and catches the press)
        Button(HelpMenuKey.title) { model.showHelp() }
        Divider()
        Button("Keyboard Shortcuts") { model.showHelp(HelpPages.keys) }
    }
}

private struct FileItems: View {
    @ObservedObject var model: AppModel
    var body: some View {
                Button("New Note…") { if let t = model.targetContainer { model.sheet = .newNote(parent: t.id) } }.keyboardShortcut("n").disabled(model.currentTab == nil)
                Button("New Directory…") { if let t = model.targetContainer { model.sheet = .newDirectory(parent: t.id) } }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(model.currentTab == nil)
                Button("New Tab…") { model.sheet = .newTab }.keyboardShortcut("t").disabled(model.missingFolder != nil)
                // (no key here: the quick note shortcut of Settings › General works in every app, this one included,
                // and as a menu key too it would open the window twice)
                Button("Quick Note…") { model.showQuickNote() }
                Divider()
                Button("Open Note in a New Window") { if let id = model.openNoteID { model.saveNow(); Windows.showNote(id, model: model) } }.keyboardShortcut("o", modifiers: [.command, .shift]).disabled(model.openNoteID == nil)
                Button("Duplicate This Note") { if let id = model.frontNoteID { model.duplicate(id) } }.keyboardShortcut("d").disabled(!model.anyNoteOpen)
                // the row selected in the folder tree, while the tree has the keys (asked first, to the Trash)
                Button("Delete…") { if let id = model.selected { model.delete(id) } }.keyboardShortcut(.delete, modifiers: .command).disabled(!(model.treeHasKeys && model.selected != nil))
                Divider()
                Button("Export as PDF…") { if let id = model.frontNoteID { model.exportPDF(id) } }.keyboardShortcut("e", modifiers: [.command, .shift]).disabled(!model.anyNoteOpen)
                Button("Print…") { if let id = model.frontNoteID { model.printNote(id) } }.keyboardShortcut("p").disabled(!model.anyNoteOpen)
                Divider()
                // (off while the notes folder is not where it was: nothing to back up, nowhere to restore into)
                Button("Back Up Everything…") { model.backUp(nil) }.disabled(model.missingFolder != nil)
                Button("Restore From a Backup…") { model.chooseBackupToRestore() }.disabled(model.missingFolder != nil)
    }
}

/// Edit › Find: inside the note in the window in front (Go › Search… looks through every note).
private struct FindItems: View {
    let model: AppModel
    var body: some View {
        Divider()
        Button("Find in This Note…") { FindInNote.run(.showFindInterface, model: model) }.keyboardShortcut("f")
        Button("Find and Replace…") { FindInNote.run(.showReplaceInterface, model: model) }.keyboardShortcut("f", modifiers: [.command, .option])
        Button("Find Next") { FindInNote.run(.nextMatch, model: model) }.keyboardShortcut("g")
        Button("Find Previous") { FindInNote.run(.previousMatch, model: model) }.keyboardShortcut("g", modifiers: [.command, .shift])
        Button("Use Selection for Find") { FindInNote.run(.setSearchString, model: model) }.keyboardShortcut("e")
    }
}

private struct ViewItems: View {
    @ObservedObject var model: AppModel
    var body: some View {
                Button(model.settings.foldersHidden ? "Show Folders" : "Hide Folders") { model.toggleFolders() }.keyboardShortcut("s", modifiers: [.command, .control])
                Divider()
                Button("Make the Note Larger") { model.zoom(1) }.keyboardShortcut("+", modifiers: .command).disabled(model.settings.noteZoom >= AppSettings.zoomRange.upperBound)
                Button("Make the Note Smaller") { model.zoom(-1) }.keyboardShortcut("-", modifiers: .command).disabled(model.settings.noteZoom <= AppSettings.zoomRange.lowerBound)
                Button("Actual Size") { model.zoom(0) }.keyboardShortcut("0", modifiers: .command).disabled(model.settings.noteZoom == 100)
                Divider()
    }
}

private struct GoItems: View {
    @ObservedObject var model: AppModel
    var body: some View {
                Button("Search…") { model.focusSearch += 1 }.keyboardShortcut("f", modifiers: [.command, .shift])
                Divider()
                Button("Back") { model.goBack() }.keyboardShortcut(.leftArrow, modifiers: [.command, .control]).disabled(!model.canGoBack)
                Button("Forward") { model.goForward() }.keyboardShortcut(.rightArrow, modifiers: [.command, .control]).disabled(!model.canGoForward)
                Menu("Recent Notes") {
                    ForEach(model.recentNotes()) { note in
                        let place = model.place(of: note.id)
                        Button(place.isEmpty ? note.title : "\(note.title)  —  \(place)") { model.reveal(note.id) }
                    }
                }
                .disabled(model.recentNotes(1).isEmpty)
                Divider()
                ForEach(Array(model.library.tabs.prefix(9).enumerated()), id: \.element.id) { i, tab in
                    Button(tab.title) { model.selectTab(tab.id) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
    }
}

private struct FormatStyleItems: View {
    let model: AppModel
    var body: some View {
        Button("Bold") { model.format { $0.toggleBold() } }.keyboardShortcut("b")
        Button("Italic") { model.format { $0.toggleItalic() } }.keyboardShortcut("i")
        Button("Underline") { model.format { $0.toggleUnderline() } }.keyboardShortcut("u")
        ForEach(StyleKeys.marks) { item in Button(item.title) { model.format(item.run) }.keyboardShortcut(item.key, modifiers: item.modifiers) }
        Divider()
        ForEach(StyleKeys.styles) { item in Button(item.title) { model.format(item.run) }.keyboardShortcut(item.key, modifiers: item.modifiers) }
        Divider()
        // ⌘+ / ⌘− belong to the view scale (View menu), as in other apps; changing the text itself takes Option too
        Button("Bigger Text") { model.format { $0.setSize($0.state.size + 1) } }.keyboardShortcut("+", modifiers: [.command, .option])
        Button("Smaller Text") { model.format { $0.setSize($0.state.size - 1) } }.keyboardShortcut("-", modifiers: [.command, .option])
    }
}

/// The Format menu's items for strikethrough, the highlighter and the paragraph's style, with their keys: one list,
/// which the menu is made from and a test presses.
enum StyleKeys {
    struct Item: Identifiable {
        let title: String
        let key: KeyEquivalent
        let modifiers: EventModifiers
        let run: @MainActor (EditorController) -> Void
        var id: String { title }
        /// The same keys as a menu item of AppKit has them.
        var flags: NSEvent.ModifierFlags {
            var f: NSEvent.ModifierFlags = []
            if modifiers.contains(.command) { f.insert(.command) }
            if modifiers.contains(.shift) { f.insert(.shift) }
            if modifiers.contains(.option) { f.insert(.option) }
            if modifiers.contains(.control) { f.insert(.control) }
            return f
        }
    }
    /// After Underline.
    static let marks: [Item] = [
        Item(title: "Strikethrough", key: "x", modifiers: [.command, .shift]) { $0.toggleStrikethrough() },
        Item(title: "Highlight", key: "h", modifiers: [.command, .shift]) { $0.toggleHighlight() },
    ]
    /// After a divider.
    static let styles: [Item] = [
        Item(title: "Heading", key: "1", modifiers: [.command, .option]) { $0.setHeading(1) },
        Item(title: "Subheading", key: "2", modifiers: [.command, .option]) { $0.setHeading(2) },
        Item(title: "Ordinary Text", key: "0", modifiers: [.command, .option]) { $0.setHeading(0) },
    ]
}

private struct FormatParagraphItems: View {
    let model: AppModel
    var body: some View {
        Button("Bulleted List") { model.format { $0.toggleBullets() } }.keyboardShortcut("l", modifiers: [.command, .shift])
        Button("Numbered List") { model.format { $0.toggleNumbers() } }.keyboardShortcut("7", modifiers: [.command, .shift])
        Button("Checklist") { model.format { $0.toggleChecklist() } }.keyboardShortcut("c", modifiers: [.command, .shift])
        Button("Untick Every Box") { model.frontHost?.untickEveryBox() }
        Button("Move In") { model.format { $0.indent() } }.keyboardShortcut("]")
        Button("Move Out") { model.format { $0.outdent() } }.keyboardShortcut("[")
        Divider()
        Button("Align Left") { model.format { $0.setAlign(.left) } }.keyboardShortcut("{", modifiers: .command)
        Button("Centre") { model.format { $0.setAlign(.center) } }.keyboardShortcut("|", modifiers: .command)
        Button("Align Right") { model.format { $0.setAlign(.right) } }.keyboardShortcut("}", modifiers: .command)
    }
}

private struct FormatInsertItems: View {
    let model: AppModel
    var body: some View {
        Button("Add a Link…") { model.frontHost?.present(.link) }.keyboardShortcut("k")
        Button("Link to Another Note…") { model.frontHost?.present(.noteLink) }.keyboardShortcut("k", modifiers: [.command, .option])
        Button("Attach Files…") { model.frontHost?.chooseFilesToAttach() }.keyboardShortcut("a", modifiers: [.command, .shift])
        Button("Earlier Versions…") { model.frontHost?.present(.versions) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Leaves every open note as when its window is closed (saved; unused attached files removed); set by the main
    /// window. False: a note could not be saved and the person chose to stay with it, so the app does not quit.
    @MainActor static var mayQuit: (() -> Bool)?
    /// Saves what is typed and nothing else (the app lost focus). Not `mayQuit`: that also removes attached files
    /// the text no longer links to, which must wait until the note is really left (review, Dec 7 2026).
    @MainActor static var save: (() -> Void)?

    func applicationWillFinishLaunching(_ n: Notification) {
        // one copy at a time: two copies writing the same notes folder would overwrite each other
        guard let id = Bundle.main.bundleIdentifier, !id.isEmpty,
              let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) else { return }
        other.activate()
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // (false: a note could not be saved and the person chose to stay with it)
        MainActor.assumeIsolated { AppDelegate.mayQuit?() ?? true } ? .terminateNow : .terminateCancel
    }

    func applicationDidResignActive(_ n: Notification) { MainActor.assumeIsolated { AppDelegate.save?() } }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows, let main = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" }) { main.makeKeyAndOrderFront(nil); return false }
        return true
    }
}

/// For development runs on a scratch folder (never with the real one): `MYNOTES_SAMPLE=1` fills an empty notes folder
/// with an example, `MYNOTES_SEARCH=<words>` types into the search box (the full list is in Docs/Development.md).
@MainActor
enum DevHooks {
    private static var ran = false
    static func run(_ model: AppModel) {
        guard !ran else { return }
        ran = true
        // after the window's own update has finished: a hook that opens a window must not do it from inside that update
        DispatchQueue.main.async { runNow(model) }
    }

    private static func runNow(_ model: AppModel) {
        let env = ProcessInfo.processInfo.environment
        guard !(env[Home.environmentKey] ?? "").isEmpty else { return }
        if env["MYNOTES_SAMPLE"] == "1" { Sample.addIfEmpty(model) }
        if let look = env["MYNOTES_LOOK"].flatMap(Look.init(rawValue:)) { model.settings.look = look }
        if let theme = env["MYNOTES_THEME"], ColorTheme(rawValue: theme) != nil { model.settings.theme = theme }
        if let page = env["MYNOTES_PAGE"] { model.settings.paperView = page == "1" }
        if let z = env["MYNOTES_ZOOM"].flatMap(Int.init) { model.settings.noteZoom = min(max(z, AppSettings.zoomRange.lowerBound), AppSettings.zoomRange.upperBound) }
        if let size = env["MYNOTES_WINDOW"]?.split(separator: "x").compactMap({ Double($0) }), size.count == 2,
           let w = NSApp.windows.first(where: { $0.title == "My Notes" && $0.isVisible }) {
            w.setContentSize(NSSize(width: size[0], height: size[1]))   // the window's size for this run (no smaller than it allows)
        }
        if let f = env["MYNOTES_FOLDERS"] { model.settings.foldersHidden = f == "0" }
        if let q = env["MYNOTES_SEARCH"], !q.isEmpty { model.query = q }
        if let title = env["MYNOTES_NOTE"], let n = model.library.all.first(where: { $0.kind == .note && $0.title == title }) { model.reveal(n.id) }
        // MYNOTES_FILTER=tag:deploy or colour:Current work: the search results start with that search option on
        // (after MYNOTES_NOTE, which would put it away; words from MYNOTES_SEARCH narrow it)
        if let f = env["MYNOTES_FILTER"], let colon = f.firstIndex(of: ":") {
            let kind = f[..<colon].lowercased(), name = String(f[f.index(after: colon)...])
            if kind == "tag" { model.showFiltered(.tag(name)) } else if kind == "colour" || kind == "color" { model.showFiltered(.colorCode(name)) }
        }
        if let on = env["MYNOTES_MENUBAR"] { model.settings.menuBarItem = on == "1" }
        // MYNOTES_PDF=<file>: the open note is exported as a PDF there (what File › Export as PDF… writes)
        // (with MYNOTES_SHEET=pdfPreview the window that follows an export is shown too)
        if let pdf = env["MYNOTES_PDF"], !pdf.isEmpty, let id = model.openNoteID, model.savePDF(id, to: URL(fileURLWithPath: pdf)), env["MYNOTES_SHEET"] == "pdfPreview" {
            Windows.showExport(URL(fileURLWithPath: pdf), noteTitle: model.openNote?.title ?? "", model: model)
        }
        if env["MYNOTES_SHORTCUT_TAKEN"] == "1" { model.pretendShortcutTaken() }
        if let pane = env["MYNOTES_SETTINGS"], !pane.isEmpty {
            // the Settings scene can't be opened from code on every macOS: for pictures, the same view in a plain window
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 720), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Settings"; w.isReleasedWhenClosed = false
            // (MYNOTES_SETTINGS=quickNotes: General, scrolled down to its Quick notes card)
            model.settingsPane = pane == "1" || pane == "quickNotes" ? "general" : pane
            if pane == "quickNotes" { SettingsView.startAt = "quickNotes" }
            w.contentView = NSHostingView(rootView: SettingsView().environmentObject(model).preferredColorScheme(Theme.scheme(model.settings)).tint(Theme.accent).font(DS.body))
            w.center(); w.makeKeyAndOrderFront(nil)
        }
        if let s = env["MYNOTES_SHEET"] {
            switch s {
            case "versions": model.sheet = .versions
            case "link": model.sheet = .link
            case "noteLink": model.sheet = .noteLink
            case "recent": model.showingRecent = true
            // the window as when the notes folder is not where it was (no file is touched); when it really is missing
            // (a settings.json naming a folder that is not there), Look Again is pressed once, so the line under the
            // buttons shows too
            case "missingFolder": if model.missingFolder == nil { model.pretendFolderMissing() } else { model.lookAgain() }
            case "newNote": if let t = model.targetContainer { model.sheet = .newNote(parent: t.id) }
            // (MYNOTES_TAG_TYPED=<words>: the sheet starts as if they were typed and Return pressed)
            case "tags": if let id = model.openNoteID { model.typedForPicture = env["MYNOTES_TAG_TYPED"]; model.sheet = .tags(id) }
            case "find": if let tv = model.editor.textView { FindInNote.run(.showFindInterface, in: tv) }
            // (with MYNOTES_SAMPLE=1 the window starts with a line of example words)
            case "quickNote":
                if env["MYNOTES_SAMPLE"] == "1", QuickNoteWindow.draft.text.isEmpty {
                    QuickNoteWindow.draft.text = "Ask the garage about winter tyres\nThey said to ring after Thursday."
                }
                model.showQuickNote()
            // the Help window (MYNOTES_HELP=<folder> reads the pages from there), at MYNOTES_HELP_TOPIC, with
            // MYNOTES_HELP_SEARCH typed in its search box, at MYNOTES_HELP_WINDOW=<width>x<height> (it may then be
            // taller than the screen, so a whole page can be pictured)
            case "help":
                model.showHelp(env["MYNOTES_HELP_TOPIC"].flatMap { $0.isEmpty ? nil : $0 })
                if let words = env["MYNOTES_HELP_SEARCH"], !words.isEmpty { HelpState.shared.query = words }
                if let size = env["MYNOTES_HELP_WINDOW"]?.split(separator: "x").compactMap({ Double($0) }), size.count == 2,
                   let w = Windows.window(key: Windows.helpKey) as? HelpNSWindow {
                    w.anySize = true
                    w.setContentSize(NSSize(width: max(size[0], Windows.helpMinimum.width), height: max(size[1], Windows.helpMinimum.height)))
                }
            // the formatting bar's list of the open note's headings, open
            case "headings": model.editor.showingHeadings = true
            case "noteWindow": if let id = model.openNoteID { Windows.showNote(id, model: model) }
            case "noteWindowEdit": if let id = model.openNoteID { Windows.showNote(id, model: model, editing: true) }
            case "menubar":
                // the menu bar panel can't be opened from code: for pictures, the same view in a plain window
                let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: MenuBarPanel.width, height: MenuBarPanel.height), styleMask: [.titled, .closable], backing: .buffered, defer: false)
                w.title = "Menu bar panel"; w.isReleasedWhenClosed = false
                w.contentView = NSHostingView(rootView: MenuBarPanel().environmentObject(model).preferredColorScheme(Theme.scheme(model.settings)).tint(Theme.accent))
                w.center(); w.makeKeyAndOrderFront(nil)
            case "preview", "previewClose":
                // attaches a small picture to the open note and opens its preview; "previewClose" then closes that window
                if let note = model.openNoteNode, let tiff = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)?.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]),
                   let name = try? model.store.attach(png, named: "sample picture.png", to: note.url) {
                    model.editor.insertFiles([name]); model.saveNow()
                    model.preview(name)
                    if s == "previewClose" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                            for w in NSApp.windows where w.title == name { w.performClose(nil) }
                        }
                    }
                }
            default: break
            }
        }
        // MYNOTES_UNSAVED=1: every save fails (no file is touched), so the open note, and a note's own window opened
        // with MYNOTES_SHEET=noteWindowEdit, show "Not saved yet" under the title
        if env["MYNOTES_UNSAVED"] == "1" {
            model.pretendSavesFail = "The disk said no to this save (a development run that pretends saves fail)."
            model.saveNow(telling: false)
            for s in model.sessions.values { s.saveNow(telling: false) }
        }
        // MYNOTES_SNAP=<folder>: after a moment, each of the app's own windows is drawn into a PNG there (only this
        // app's windows, never the screen), then the app quits
        if let folder = env["MYNOTES_SNAP"], !folder.isEmpty {
            let wait = Double(env["MYNOTES_SNAP_WAIT"] ?? "") ?? 2.5
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                for (i, w) in NSApp.windows.enumerated() where w.isVisible {
                    guard let view = w.contentView?.superview ?? w.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    let name = (w.title.isEmpty ? "window" : w.title).replacingOccurrences(of: "/", with: "-")
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(i)-\(name).png"))
                }
                // a sheet still showing keeps the app from quitting: put it away first
                for w in NSApp.windows { if let sheet = w.attachedSheet { w.endSheet(sheet) } }
                model.sheet = nil
                // (saves work again, or quitting would ask about a note that can't be saved)
                model.pretendSavesFail = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
            }
        }
    }
}
