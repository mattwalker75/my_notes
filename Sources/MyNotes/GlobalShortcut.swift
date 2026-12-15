// The one keyboard shortcut that works in every app while My Notes is running: it opens the Quick Note window
// (Settings › General). The Mac's own way for one app to have a shortcut for the whole system (Carbon's hot keys),
// which needs no permission from the person. Kept this small on purpose: a shortcut for the whole system can't be
// pressed from a test.
import Carbon.HIToolbox
import AppKit
import MyNotesCore

@MainActor
final class GlobalShortcut {
    static let shared = GlobalShortcut()
    /// What a press does.
    var action: (() -> Void)?
    private var registered: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Puts this shortcut in place of the one before (Off: none). False when the Mac refused it: another app has
    /// it already.
    func use(_ shortcut: QuickNoteShortcut) -> Bool {
        if let registered { UnregisterEventHotKey(registered); self.registered = nil }
        guard let (key, modifiers) = GlobalShortcut.keys(shortcut) else { return true }
        listen()
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x4D4E_5154 /* "MNQT" */, id: 1)
        let status = RegisterEventHotKey(key, modifiers, id, GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        guard status == noErr, let ref else { return false }
        registered = ref
        return true
    }

    /// The Mac tells the app about a press of its shortcut; from the first shortcut on, it is listened for.
    private func listen() {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { GlobalShortcut.shared.action?() } }
            return noErr
        }, 1, &pressed, nil, &handler)
    }

    /// The key and modifier keys of each choice, as the Mac's hot keys name them.
    static func keys(_ shortcut: QuickNoteShortcut) -> (UInt32, UInt32)? {
        let controlOptionCommand = UInt32(controlKey | optionKey | cmdKey)
        switch shortcut {
        case .off: return nil
        case .controlOptionCommandN: return (UInt32(kVK_ANSI_N), controlOptionCommand)
        case .controlOptionCommandQ: return (UInt32(kVK_ANSI_Q), controlOptionCommand)
        case .controlOptionCommandSpace: return (UInt32(kVK_Space), controlOptionCommand)
        case .shiftOptionCommandN: return (UInt32(kVK_ANSI_N), UInt32(shiftKey | optionKey | cmdKey))
        }
    }
}
