// Settings: where notes are kept and how many earlier versions, the look, and backups.
import SwiftUI
import MyNotesCore

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    /// Development hook only (`MYNOTES_SETTINGS=quickNotes`): the card General starts scrolled to, for a picture.
    static var startAt: String?
    var body: some View {
        // the pane showing is the model's ("general", "appearance", "colours" or "backups"), so the main window
        // can open Settings at one of them (Edit Colour Codes…)
        TabView(selection: $model.settingsPane) {
            GeneralPane().tabItem { Label("General", systemImage: "gearshape") }.tag("general")
            AppearancePane().tabItem { Label("Appearance", systemImage: "paintbrush") }.tag("appearance")
            ColourCodesPane().tabItem { Label("Colour Codes", systemImage: "paintpalette") }.tag("colours")
            BackupsPane().tabItem { Label("Backups", systemImage: "externaldrive") }.tag("backups")
        }
        .frame(width: 640, height: 720)
    }
}

private struct Pane<Content: View>: View {
    /// The card to start scrolled to (a development hook; nil = the top).
    var startAt: String?
    @ViewBuilder var content: Content
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: DS.gap) { content }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear { if let startAt { DispatchQueue.main.async { proxy.scrollTo(startAt, anchor: .top) } } }
        }
    }
}

private struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(DS.small).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

private struct GeneralPane: View {
    @EnvironmentObject var model: AppModel

    /// The tab chosen for quick notes, by its id ("" = the tab named Quick Notes, also when the chosen one is gone).
    private var quickNoteTab: Binding<String> {
        Binding(get: { model.settings.quickNoteTab.flatMap { id in model.library.tabs.contains { $0.id == id } ? id : nil } ?? "" },
                set: { let id = $0.isEmpty ? nil : $0; if id != model.settings.quickNoteTab { model.settings.quickNoteTab = id } })
    }

    var body: some View {
        Pane(startAt: SettingsView.startAt) {
            SectionLabel("Notes folder")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.store.root.path).font(DS.mono).textSelection(.enabled).lineLimit(2)
                    HStack {
                        Button("Choose…") { model.chooseNotesFolder() }
                        Button("Show in Finder") { model.showNotesFolder() }
                    }
                    Hint("Your notes are ordinary folders and text files in this folder: one folder per tab, directory and note, laid out the same way as in the window. Choosing another folder does not move the notes you have.")
                }
            }
            SectionLabel("Earlier versions")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Keep the last")
                        TextField("", value: $model.settings.versionsToKeep, format: .number).textFieldStyle(.roundedBorder).frame(width: 64).multilineTextAlignment(.trailing)
                        Stepper("", value: $model.settings.versionsToKeep, in: AppSettings.versionsRange).labelsHidden()
                        Text("versions of each note")
                    }
                    .onChange(of: model.settings.versionsToKeep) { _, v in
                        let c = min(max(v, AppSettings.versionsRange.lowerBound), AppSettings.versionsRange.upperBound)
                        if c != v { model.settings.versionsToKeep = c }
                    }
                    Hint("A version is kept each time you come back to a note and change it. The oldest are removed beyond this number; 0 keeps none. A lower number takes effect for a note the next time it is saved.")
                }
            }
            SectionLabel("Deleting")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Allow deleting tabs and directories that still hold notes", isOn: $model.settings.allowDeletingWithData)
                    Hint("Off, a tab or directory must be empty before it can be deleted, so a group of notes can't go by accident. Turn this on only to remove a lot at once, then turn it off again. Deleted things go to the Mac's Trash either way.")
                }
            }
            SectionLabel("Menu bar")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Show My Notes by the clock in the menu bar", isOn: $model.settings.menuBarItem)
                    Hint("A small panel for searching your notes, reopening a recent one or starting a new one without finding the window first. It is there while My Notes is open, also when its window is closed.")
                }
            }
            SectionLabel("Quick notes").id("quickNotes")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                        GridRow {
                            Text("Quick note shortcut")
                            Picker("", selection: $model.settings.quickNoteShortcut) {
                                ForEach(QuickNoteShortcut.allCases, id: \.self) { Text($0.label).tag($0) }
                            }
                            .labelsHidden().frame(width: 220)
                        }
                        if model.shortcutRefused {
                            GridRow {
                                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                                Label("Another app already uses \(model.settings.quickNoteShortcut.label), so it does nothing here. Choose another one.", systemImage: "exclamationmark.triangle.fill")
                                    .font(DS.small).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        GridRow {
                            Text("Quick notes go in")
                            Picker("", selection: quickNoteTab) {
                                Text("A tab named “\(QuickNote.tabTitle)”").tag("")
                                Divider()
                                ForEach(model.library.tabs, id: \.id) { Text($0.title).tag($0.id) }
                            }
                            .labelsHidden().frame(width: 220)
                        }
                    }
                    Hint("Press the shortcut in any app and a small window opens in front. Type a thought and press Command-Return: it is saved as a note, named after its first line. It works while My Notes is open, also when its window is closed. You can also open the window from the panel by the clock and from File › Quick Note…")
                }
            }
            SectionLabel("New notes")
            Card {
                Toggle("Show pictures inside new notes (each note has its own switch in the formatting bar)", isOn: $model.settings.showPicturesInNewNotes)
            }
        }
    }
}

private struct AppearancePane: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Pane {
            SectionLabel("Colour theme")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                        ForEach(ColorTheme.allCases) { theme in ThemeSwatch(theme: theme, on: model.settings.theme == theme.rawValue) { model.settings.theme = theme.rawValue } }
                    }
                    if model.settings.theme == ColorTheme.standard.rawValue {
                        Picker("", selection: $model.settings.look) {
                            ForEach(Look.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360)
                        Hint("Standard uses the Mac's own colours: light, dark, or whichever the Mac is using.")
                    } else {
                        Hint("This theme is \((ColorTheme(rawValue: model.settings.theme)?.palette?.dark ?? false) ? "dark" : "light") by itself. Choose Standard to follow the Mac's light or dark look. The accent colour below works with every theme.")
                    }
                }
            }
            SectionLabel("Accent colour")
            Card {
                HStack(spacing: 10) {
                    ForEach(Accent.allCases) { a in
                        Button { model.settings.accent = a.rawValue } label: {
                            Circle().fill(Color(nsColor: a.nsColor)).frame(width: 24, height: 24)
                                .overlay { if model.settings.accent == a.rawValue { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) } }
                        }
                        .buttonStyle(.plain).help(a.label).accessibilityLabel(a.label)
                    }
                }
            }
            SectionLabel("Text in notes")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("Standard typeface", selection: $model.settings.standardFace) {
                            Text("The Mac's own").tag("")
                            ForEach(RichText.faces, id: \.self) { Text($0).tag($0) }
                        }
                        .frame(maxWidth: 320)
                        Picker("Size", selection: $model.settings.standardSize) {
                            ForEach([12.0, 13, 14, 15, 16, 18, 20], id: \.self) { Text(Doc.sizeLabel($0)).tag($0) }
                        }
                        .frame(maxWidth: 130)
                    }
                    Hint("What text looks like until you choose another typeface or size for it in a note.")
                }
            }
            SectionLabel("Size of the note")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Button { model.zoom(-1) } label: { Image(systemName: "minus") }.help("Smaller").disabled(model.settings.noteZoom <= AppSettings.zoomRange.lowerBound)
                        Slider(value: Binding(get: { Double(model.settings.noteZoom) }, set: { model.settings.noteZoom = Int(($0 / 10).rounded()) * 10 }),
                               in: Double(AppSettings.zoomRange.lowerBound)...Double(AppSettings.zoomRange.upperBound))
                            .frame(maxWidth: 280)
                        Button { model.zoom(1) } label: { Image(systemName: "plus") }.help("Larger").disabled(model.settings.noteZoom >= AppSettings.zoomRange.upperBound)
                        Text("\(model.settings.noteZoom)%").monospacedDigit().frame(width: 50, alignment: .trailing)
                        Button("Actual Size") { model.zoom(0) }.disabled(model.settings.noteZoom == 100)
                    }
                    Hint("Draws everything in a note larger or smaller: text, lists, checkboxes and pictures. Only the view changes; the notes themselves and the sizes you chose in them stay as they are. Also in the View menu, and with Command-plus and Command-minus.")
                }
            }
            SectionLabel("End of the note")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Show where a note ends", isOn: $model.settings.showEndOfNote)
                    Hint("Draws a faint line with the words “End of note” under the last line. If there are blank lines at the end of a note, the mark is below them, so you can tell at a glance whether you are looking at the real end.")
                }
            }
            SectionLabel("Note view")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("", selection: $model.settings.paperView) {
                        Text("Plain — the note fills the window").tag(false)
                        Text("Page — the note is a sheet of paper on a desk").tag(true)
                    }
                    .pickerStyle(.radioGroup).labelsHidden()
                }
            }
        }
    }
}

// MARK: - colour codes

private struct ColourCodesPane: View {
    @EnvironmentObject var model: AppModel
    /// A new colour code being typed. It joins the list once it has a name.
    @State private var draft: ColorCode?

    var body: some View {
        Pane {
            SectionLabel("Your colour codes")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Hint("A colour code is a colour with a name of your own. Give one to a note by right-clicking it in the folder tree and choosing Colour Code. Removing a colour code here only takes the colour off the notes that had it; the notes themselves are not changed.")
                        .padding(.bottom, 4)
                    ForEach(model.colorCodes) { code in CodeRow(code: code) }
                    if draft != nil { DraftRow(draft: $draft) }
                    HStack {
                        if model.colorCodes.isEmpty && draft == nil { Text("You have no colour codes yet.").font(DS.secondary).foregroundStyle(.secondary) }
                        Spacer()
                        Button { draft = ColorCode(name: "", color: model.nextColorCodeColor) } label: { Label("Add a Colour Code", systemImage: "plus") }
                            .disabled(draft != nil)
                    }
                }
            }
            SectionLabel("In the folder tree")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Show on a directory the colours of the notes inside it", isOn: $model.settings.directoryColors)
                    Hint("A directory has no colour of its own. It shows a small dot for each colour used by a note inside it, in its sub-directories too, so you can see where your colour-coded notes are without opening everything.")
                }
            }
        }
        // the Mac's colour window (Other…) goes when this pane does
        .onDisappear { ColorWindow.shared.close() }
        .background(NoStartingFocus())
    }
}

/// When this pane opens, the Mac gives the keys to its first box — the first colour code's name, with the name
/// selected — so that a stray key would have renamed that colour code (and rewritten its notes). The keys are
/// taken off again: a name is only changed by someone who clicks in its box.
private struct NoStartingFocus: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // (now, and once more when the window has finished opening: the Mac chooses its first box in between)
            for delay in [0.0, 0.2] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let window = self?.window, window.firstResponder is NSText else { return }
                    window.makeFirstResponder(nil)
                }
            }
        }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}

/// One colour code in the list: its colour (click to change), its name (type to change), how many notes have it.
private struct CodeRow: View {
    @EnvironmentObject var model: AppModel
    let code: ColorCode
    @State private var name = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        let n = model.notesMarked(code.name)
        CodeFields(color: code.color, name: $name, placeholder: "Name", used: n == 0 ? "Not used yet" : (n == 1 ? "On 1 note" : "On \(n) notes"),
                   focused: $focused, problem: problem, removeHelp: "Remove this colour code",
                   pick: { model.setColor($0, ofColorCode: code.name) }, commit: commit, remove: { model.removeColorCode(code.name) })
            .onAppear { name = code.name }
            .onChange(of: code.name) { _, new in if !focused { name = new } }
            .onChange(of: name) { _, typed in problem = model.colorCodeNameProblem(typed, except: code.name) }
            .onChange(of: focused) { _, now in if !now { commit() } }
    }

    /// Return, or leaving the box: the code gets the name typed. An empty or taken name is refused, and the box
    /// shows the code's real name again.
    private func commit() {
        let typed = ColorCode.cleanName(name)
        guard !typed.isEmpty, typed != code.name, model.renameColorCode(code.name, to: typed) == nil else { name = code.name; return }
    }
}

/// The colour code being added: it joins the list with its Add button or Return, once it has a name. (Not when the
/// name box merely loses the keys: choosing its colour does that too.)
private struct DraftRow: View {
    @EnvironmentObject var model: AppModel
    @Binding var draft: ColorCode?
    @State private var name = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        CodeFields(color: draft?.color ?? ColorCode.fallbackColor, name: $name, placeholder: "A name, for example “Reference”", used: "",
                   focused: $focused, problem: problem, removeHelp: "Don't add this one",
                   isNew: true, add: ColorCode.cleanName(name).isEmpty || problem != nil ? nil : commit,
                   pick: { if draft != nil { draft = ColorCode(name: "", color: $0) } }, commit: commit, remove: { draft = nil })
            .onAppear { DispatchQueue.main.async { focused = true } }
            .onChange(of: name) { _, typed in problem = model.colorCodeNameProblem(typed) }
    }

    private func commit() {
        let typed = ColorCode.cleanName(name)
        guard !typed.isEmpty, let d = draft else { return }
        if let why = model.addColorCode(name: typed, color: d.color) { problem = why } else { draft = nil }
    }
}

/// What a row of the list is made of, for a colour code that exists and for the one being added.
private struct CodeFields: View {
    let color: String
    @Binding var name: String
    let placeholder: String
    let used: String
    var focused: FocusState<Bool>.Binding
    let problem: String?
    let removeHelp: String
    /// The row being added has an Add button (`add` nil = nothing to add yet); a code in the list has none.
    var isNew = false
    var add: (() -> Void)?
    let pick: (String) -> Void
    let commit: () -> Void
    let remove: () -> Void
    @State private var choosing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                Button { choosing.toggle() } label: {
                    HStack(spacing: 4) {
                        Circle().fill(CodeColor.color(color)).frame(width: 16, height: 16)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                    }
                }
                .help("Choose the colour").accessibilityLabel("Colour: \(CodeColor.label(color))")
                .popover(isPresented: $choosing, arrowEdge: .bottom) {
                    SwatchPicker(selected: color) { choosing = false; pick($0) } other: {
                        choosing = false
                        ColorWindow.shared.open(from: color, pick: pick)
                    }
                }
                TextField(placeholder, text: $name).textFieldStyle(.roundedBorder).frame(width: 250).focused(focused).onSubmit(commit)
                    .accessibilityLabel("Name of the colour code")
                Spacer()
                Text(used).font(DS.small).foregroundStyle(.secondary).lineLimit(1)
                if isNew { Button("Add") { add?() }.disabled(add == nil).help("Add this colour code to your list") }
                Button(action: remove) { Image(systemName: "trash") }.buttonStyle(.borderless).help(removeHelp).accessibilityLabel(removeHelp)
            }
            if let problem { Text(problem).font(DS.small).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

/// The colours to choose from: the nine the app has, and "Other…" for any colour (the Mac's colour window).
private struct SwatchPicker: View {
    let selected: String
    let pick: (String) -> Void
    let other: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            ForEach(ColorCode.colors, id: \.self) { c in
                Button { pick(c) } label: {
                    Circle().fill(CodeColor.color(c)).frame(width: 22, height: 22)
                        .padding(3)
                        .overlay { if c == selected { Circle().strokeBorder(CodeColor.color(c), lineWidth: 2) } }
                }
                .buttonStyle(.plain).help(CodeColor.label(c)).accessibilityLabel(CodeColor.label(c))
            }
            Button("Other…", action: other).padding(.leading, 4).help("Any colour, from the Mac's colour window")
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }
}

/// The Mac's own colour window, for a colour code's "Other…". The colour chosen there is handed back as "#RRGGBB".
@MainActor
final class ColorWindow: NSObject {
    static let shared = ColorWindow()
    private var pick: ((String) -> Void)?

    func open(from color: String, pick: @escaping (String) -> Void) {
        self.pick = pick
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.isContinuous = false   // one colour when the mouse is let go, not every one on the way there
        panel.color = CodeColor.base(color)
        panel.setTarget(self)
        panel.setAction(#selector(chosen(_:)))
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func chosen(_ panel: NSColorPanel) { pick?(CodeColor.hex(panel.color)) }

    /// Closes the colour window if this opened it, and stops listening to it.
    func close() {
        guard pick != nil else { return }
        pick = nil
        NSColorPanel.shared.setTarget(nil); NSColorPanel.shared.setAction(nil)
        NSColorPanel.shared.close()
    }
}

/// A small picture of a theme (its bar, tree and note colours) to click.
private struct ThemeSwatch: View {
    @Environment(\.colorScheme) private var scheme
    let theme: ColorTheme
    let on: Bool
    let action: () -> Void

    var body: some View {
        let p = theme.palette
        Button(action: action) {
            VStack(spacing: 5) {
                VStack(spacing: 0) {
                    (p?.bar ?? Color(white: scheme == .dark ? 0.2 : 0.9)).frame(height: 11)
                    HStack(spacing: 0) {
                        (p?.panel ?? Color(white: scheme == .dark ? 0.14 : 0.95)).frame(width: 28)
                        ZStack(alignment: .topLeading) {
                            p?.note ?? Color(nsColor: .textBackgroundColor)
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(0..<3, id: \.self) { i in
                                    RoundedRectangle(cornerRadius: 1).fill((p.map { $0.dark ? Color.white : Color.black } ?? Color.primary).opacity(0.45)).frame(width: i == 2 ? 26 : 46, height: 2.5)
                                }
                            }
                            .padding(7)
                        }
                    }
                }
                .frame(height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(on ? Theme.accent : Color.primary.opacity(0.18), lineWidth: on ? 2.5 : 1))
                Text(theme.label).font(.system(size: 12, weight: on ? .semibold : .regular))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(theme.label) theme")
    }
}

private struct BackupsPane: View {
    @EnvironmentObject var model: AppModel
    @State private var scope = ""

    private var places: [(id: String, label: String)] {
        model.library.all.map { n in (n.id, model.library.trail(to: n.id).map(\.title).joined(separator: " › ")) }
    }

    var body: some View {
        Pane {
            SectionLabel("Back up now")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("What", selection: $scope) {
                            Text("Everything").tag("")
                            ForEach(places, id: \.id) { Text($0.label).tag($0.id) }
                        }
                        .frame(maxWidth: 360)
                        Button("Back Up…") { model.backUp(scope.isEmpty ? nil : scope) }
                    }
                    Hint("A backup is an ordinary .zip file holding the same folders as your notes folder. You can back up everything, or one tab, directory or note (also from its right-click menu).")
                }
            }
            SectionLabel("Restore")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Button("Restore From a Backup…") { model.chooseBackupToRestore() }
                    Hint("Restoring never replaces anything. You choose between putting back only what is missing, or bringing the backup in as a copy under another name or in another place.")
                }
            }
            SectionLabel("Automatic backups")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    BackupStatusLine(status: BackupStatus(model.settings))
                    Toggle("Back up everything automatically", isOn: $model.settings.autoBackup)
                    HStack {
                        Picker("How often", selection: $model.settings.backupEvery) {
                            ForEach(BackupEvery.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .frame(maxWidth: 240)
                        Text("Keep the last")
                        TextField("", value: $model.settings.backupsToKeep, format: .number).textFieldStyle(.roundedBorder).frame(width: 56).multilineTextAlignment(.trailing)
                        Stepper("", value: $model.settings.backupsToKeep, in: AppSettings.backupsRange).labelsHidden()
                    }
                    .disabled(!model.settings.autoBackup)
                    .onChange(of: model.settings.backupsToKeep) { _, v in
                        let c = min(max(v, AppSettings.backupsRange.lowerBound), AppSettings.backupsRange.upperBound)
                        if c != v { model.settings.backupsToKeep = c }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.backupFolder.path).font(DS.mono).textSelection(.enabled).lineLimit(2)
                        HStack {
                            Button("Choose Folder…") { model.chooseBackupFolder() }
                            Button("Show in Finder") { model.showBackupFolder() }
                            Button("Back Up Now") { model.runAutomaticBackupIfDue(force: true) }
                        }
                    }
                    Hint(status)
                }
            }
            .onChange(of: model.settings.autoBackup) { _, on in if on { model.runAutomaticBackupIfDue() } }
        }
    }

    private var status: String {
        // (the backups on a disk that is not plugged in can't be counted: none is said to be there)
        BackupStatus.hint(inFolder: Backup.missingDisk(for: model.backupFolder) == nil ? model.automaticBackups.count : nil)
    }
}

/// The line at the top of Settings › Backups › Automatic backups: a symbol and how automatic backups stand.
struct BackupStatusLine: View {
    let status: BackupStatus

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(colour).font(.system(size: 14, weight: .semibold))
            Text(status.words).foregroundStyle(status.state == .off || status.state == .noneYet ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch status.state {
        case .off: return "pause.circle"
        case .noneYet: return "clock"
        case .good: return "checkmark.circle.fill"
        case .trouble: return "exclamationmark.triangle.fill"
        }
    }

    private var colour: Color {
        switch status.state {
        case .off, .noneYet: return .secondary
        case .good: return .green
        case .trouble: return .orange
        }
    }
}
