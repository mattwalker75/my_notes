// The Quick Note window: a small window in front of whatever app is in use (the shortcut of Settings › General,
// the panel by the clock, File › Quick Note…). A thought is typed, Command-Return saves it as an ordinary note in
// the tab chosen in Settings, and the window goes away. It never brings My Notes' main window forward: the window
// is a panel that takes the keys without making My Notes the app in front, so the app that was in use stays so.
import SwiftUI
import AppKit
import MyNotesCore

/// What is typed in the Quick Note window. Kept while the window is put away with Esc (for this run of the app),
/// emptied when it is saved.
@MainActor
final class QuickNoteDraft: ObservableObject {
    @Published var text = ""
    /// Why the last Save did not work (said in the window; the words stay).
    @Published var problem: String?
    var isBlank: Bool { QuickNote.split(text) == nil }
}

@MainActor
enum QuickNoteWindow {
    static let draft = QuickNoteDraft()
    static let size = NSSize(width: 440, height: 260)
    private static var panel: QuickNotePanel?
    /// The model the window was made for (the app has one; each test has its own).
    private static weak var madeFor: AppModel?
    /// How the window is put on the screen. Tests change this, so no window flashes up while they run.
    static var orderFront: (NSWindow) -> Void = { $0.makeKeyAndOrderFront(nil) }

    /// The window, made the first time.
    static var window: NSWindow? { panel }
    static var isShowing: Bool { panel?.isVisible ?? false }

    /// Opens the window (or brings it forward), ready to type in, with what was typed last time if it was not saved.
    static func show(model: AppModel) {
        if madeFor !== model { panel?.orderOut(nil); panel = nil }
        let p = panel ?? make(model)
        panel = p; madeFor = model
        draft.problem = nil
        // the look follows the app's (a panel shown while another app is in front would otherwise take the Mac's)
        p.appearance = Theme.scheme(model.settings).map { NSAppearance(named: $0 == .dark ? .darkAqua : .aqua) } ?? nil
        if !p.isVisible { p.center() }
        orderFront(p)
        // the insertion point in the text box (SwiftUI makes the box's text view once the window is laid out)
        DispatchQueue.main.async { if let tv = textView(in: p.contentView) { p.makeFirstResponder(tv) } }
    }

    /// Save (Command-Return): the words become a note and the window goes away; when they can't be saved, the
    /// window says why and keeps them. Nothing typed: nothing happens.
    static func save(model: AppModel) {
        guard !draft.isBlank else { return }
        if let problem = model.saveQuickNote(draft.text) { draft.problem = problem; return }
        draft.text = ""
        draft.problem = nil
        panel?.orderOut(nil)
    }

    /// Cancel (Esc, or the window's red button): the window goes away and keeps what was typed for next time.
    static func cancel() {
        draft.problem = nil
        panel?.orderOut(nil)
    }

    private static func make(_ model: AppModel) -> QuickNotePanel {
        let p = QuickNotePanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        p.title = "Quick Note"
        p.isReleasedWhenClosed = false
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false   // (My Notes is usually not the app in front while it shows)
        p.becomesKeyOnlyIfNeeded = false
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        // only the red button (it does what Cancel does): this small window is not made smaller or larger
        p.standardWindowButton(.miniaturizeButton)?.isHidden = true
        p.standardWindowButton(.zoomButton)?.isHidden = true
        p.onSave = { [weak model] in if let model { save(model: model) } }
        p.onCancel = { cancel() }
        p.contentView = NSHostingView(rootView: QuickNoteView(draft: draft, onSave: { [weak model] in if let model { save(model: model) } }, onCancel: cancel).environmentObject(model))
        p.setContentSize(size)
        return p
    }

    private static func textView(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let tv = view as? NSTextView { return tv }
        for v in view.subviews { if let tv = textView(in: v) { return tv } }
        return nil
    }
}

/// The window itself: a panel that floats above other apps' windows. Esc and Command-Return are taken here, before
/// the text box sees them (a text box takes Esc for word completion and Return for a new line).
final class QuickNotePanel: NSPanel {
    var onSave: (() -> Void)?
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, QuickNotePanel.handles(keyCode: event.keyCode, modifiers: event.modifierFlags, composing: composing) {
            if event.keyCode == QuickNotePanel.escape { onCancel?() } else { onSave?() }
            return
        }
        super.sendEvent(event)
    }

    /// The red button keeps the words, like Cancel.
    override func performClose(_ sender: Any?) { onCancel?() }

    static let escape: UInt16 = 53
    static let returnKey: UInt16 = 36
    static let enterKey: UInt16 = 76

    /// Esc (not while letters are being put together with an input method: Esc belongs to that) and
    /// Command-Return. Every other key goes to the text box.
    static func handles(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, composing: Bool) -> Bool {
        let mods = modifiers.intersection([.command, .shift, .option, .control])
        if keyCode == escape { return mods.isEmpty && !composing }
        return (keyCode == returnKey || keyCode == enterKey) && mods == .command
    }

    private var composing: Bool { (firstResponder as? NSTextView)?.hasMarkedText() ?? false }
}

struct QuickNoteView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var draft: QuickNoteDraft
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        QuickNoteContent(draft: draft, place: model.quickNotePlace, onSave: onSave, onCancel: onCancel)
            .preferredColorScheme(Theme.scheme(model.settings))
            .tint(Theme.accent)
            .font(DS.body)
    }
}

private struct QuickNoteContent: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var draft: QuickNoteDraft
    let place: String
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft.text)
                    .font(DS.body)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 6)
                if draft.text.isEmpty {
                    Text("Type a thought. Its first line becomes the note's name.")
                        .font(DS.body).foregroundStyle(.tertiary)
                        .padding(.leading, 15).padding(.top, 10)
                        .allowsHitTesting(false)
                }
            }
            if let problem = draft.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(DS.small).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.bottom, 8)
            }
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down").foregroundStyle(.secondary)
                Text("Goes in: \(place)").font(DS.small).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .help("Where quick notes are saved. Choose another tab in Settings › General.")
                Spacer(minLength: 8)
                Button("Cancel", action: onCancel)
                    .help("Put this window away (Esc). What you typed is kept for the next time.")
                Button("Save", action: onSave)
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.isBlank)
                    .help("Save this as a note (Command-Return)")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(DS.bar(scheme))
        }
        .background(DS.noteGround(scheme))
        .frame(width: QuickNoteWindow.size.width, height: QuickNoteWindow.size.height)
    }
}
