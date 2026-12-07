// The app: one main window (tabs, folder tree, the note), Settings, and the separate preview and reading windows.
import SwiftUI
import AppKit
import MyNotesCore

@main
struct MyNotesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("My Notes", id: "main") {
            MainWindow()
                .environmentObject(model)
                .preferredColorScheme(model.settings.look.colorScheme)
                .tint(Theme.accent)
                .font(DS.body)
                .frame(minWidth: 900, minHeight: 560)
                .onAppear {
                    AppDelegate.beforeQuit = { model.leaveOpenNote() }
                    model.startAutomaticBackups()
                    DevHooks.run(model)
                }
        }
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note…") { if let t = model.targetContainer { model.sheet = .newNote(parent: t.id) } }.keyboardShortcut("n").disabled(model.currentTab == nil)
                Button("New Directory…") { if let t = model.targetContainer { model.sheet = .newDirectory(parent: t.id) } }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(model.currentTab == nil)
                Button("New Tab…") { model.sheet = .newTab }.keyboardShortcut("t")
                Divider()
                Button("Open Note in a New Window") { if let id = model.openNoteID { model.saveNow(); Windows.showNote(id, model: model) } }.keyboardShortcut("o", modifiers: [.command, .shift]).disabled(model.openNoteID == nil)
                Divider()
                Button("Back Up Everything…") { model.backUp(nil) }
                Button("Restore From a Backup…") { model.chooseBackupToRestore() }
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Now") { model.saveNow() }.keyboardShortcut("s").disabled(model.openNoteID == nil)
            }
            CommandMenu("Format") {
                Button("Bold") { model.editor.toggleBold() }.keyboardShortcut("b")
                Button("Italic") { model.editor.toggleItalic() }.keyboardShortcut("i")
                Button("Underline") { model.editor.toggleUnderline() }.keyboardShortcut("u")
                Divider()
                Button("Bigger Text") { model.editor.setSize(model.editor.state.size + 1) }.keyboardShortcut("+")
                Button("Smaller Text") { model.editor.setSize(model.editor.state.size - 1) }.keyboardShortcut("-")
                Divider()
                Button("Bulleted List") { model.editor.toggleBullets() }.keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Checklist") { model.editor.toggleChecklist() }.keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Move In") { model.editor.indent() }.keyboardShortcut("]")
                Button("Move Out") { model.editor.outdent() }.keyboardShortcut("[")
                Divider()
                Button("Align Left") { model.editor.setAlign(.left) }.keyboardShortcut("{", modifiers: .command)
                Button("Centre") { model.editor.setAlign(.center) }.keyboardShortcut("|", modifiers: .command)
                Button("Align Right") { model.editor.setAlign(.right) }.keyboardShortcut("}", modifiers: .command)
                Divider()
                Button("Add a Link…") { model.sheet = .link }.keyboardShortcut("k")
                Button("Attach Files…") { model.chooseFilesToAttach() }.keyboardShortcut("a", modifiers: [.command, .shift])
                Button("Earlier Versions…") { model.sheet = .versions }
            }
            CommandGroup(after: .toolbar) {
                Button("Make the Note Larger") { model.zoom(1) }.keyboardShortcut("+", modifiers: [.command, .option]).disabled(model.settings.noteZoom >= AppSettings.zoomRange.upperBound)
                Button("Make the Note Smaller") { model.zoom(-1) }.keyboardShortcut("-", modifiers: [.command, .option]).disabled(model.settings.noteZoom <= AppSettings.zoomRange.lowerBound)
                Button("Actual Size") { model.zoom(0) }.keyboardShortcut("0", modifiers: [.command, .option]).disabled(model.settings.noteZoom == 100)
                Divider()
            }
            CommandMenu("Go") {
                Button("Search…") { model.focusSearch += 1 }.keyboardShortcut("f", modifiers: [.command, .shift])
                Divider()
                ForEach(Array(model.library.tabs.prefix(9).enumerated()), id: \.element.id) { i, tab in
                    Button(tab.title) { model.selectTab(tab.id) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .preferredColorScheme(model.settings.look.colorScheme)
                .tint(Theme.accent)
                .font(DS.body)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Saves the open note; set by the main window.
    @MainActor static var beforeQuit: (() -> Void)?

    func applicationWillFinishLaunching(_ n: Notification) {
        // one copy at a time: two copies writing the same notes folder would overwrite each other
        guard let id = Bundle.main.bundleIdentifier, !id.isEmpty,
              let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) else { return }
        other.activate()
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { AppDelegate.beforeQuit?() }
        return .terminateNow
    }

    func applicationDidResignActive(_ n: Notification) { MainActor.assumeIsolated { AppDelegate.beforeQuit?() } }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows, let main = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" }) { main.makeKeyAndOrderFront(nil); return false }
        return true
    }
}

/// For development runs on a scratch folder (never with the real one): `MYNOTES_SAMPLE=1` fills an empty notes folder
/// with an example, `MYNOTES_OPEN=<search words>` types into the search box.
@MainActor
enum DevHooks {
    private static var ran = false
    static func run(_ model: AppModel) {
        guard !ran else { return }
        ran = true
        let env = ProcessInfo.processInfo.environment
        guard !(env[Home.environmentKey] ?? "").isEmpty else { return }
        if env["MYNOTES_SAMPLE"] == "1" { Sample.addIfEmpty(model) }
        if let look = env["MYNOTES_LOOK"].flatMap(Look.init(rawValue:)) { model.settings.look = look }
        if let page = env["MYNOTES_PAGE"] { model.settings.paperView = page == "1" }
        if let z = env["MYNOTES_ZOOM"].flatMap(Int.init) { model.settings.noteZoom = min(max(z, AppSettings.zoomRange.lowerBound), AppSettings.zoomRange.upperBound) }
        if let q = env["MYNOTES_SEARCH"], !q.isEmpty { model.query = q }
        if env["MYNOTES_SETTINGS"] == "1" {
            // the Settings scene can't be opened from code on every macOS: for pictures, the same view in a plain window
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Settings"; w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView().environmentObject(model).preferredColorScheme(model.settings.look.colorScheme).tint(Theme.accent).font(DS.body))
            w.center(); w.makeKeyAndOrderFront(nil)
        }
        if let s = env["MYNOTES_SHEET"] {
            switch s {
            case "versions": model.sheet = .versions
            case "link": model.sheet = .link
            case "newNote": if let t = model.targetContainer { model.sheet = .newNote(parent: t.id) }
            case "tags": if let id = model.openNoteID { model.sheet = .tags(id) }
            case "noteWindow": if let id = model.openNoteID { Windows.showNote(id, model: model) }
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
                NSApp.terminate(nil)
            }
        }
    }
}
