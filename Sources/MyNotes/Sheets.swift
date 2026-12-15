// The small sheets: a name for something new or renamed, tags, a link, a note's earlier versions, and restoring a backup.
import SwiftUI
import MyNotesCore

struct SheetView: View {
    @EnvironmentObject var model: AppModel
    let sheet: Sheet
    /// The note the sheet is for, when it is one in a window of its own (nil = the main window's note).
    var host: (any NoteHost)?

    var body: some View {
        switch sheet {
        case .newTab:
            NameSheet(title: "New Tab", label: "Name", initial: "", button: "Create", check: { model.tabNameProblem($0) }) { model.createTab($0) }
        case .newDirectory(let parent):
            NameSheet(title: "New Directory", label: "Name", initial: "", button: "Create", note: place(parent),
                      check: { model.nameProblem($0, kind: .directory, in: parent) }) { model.createDirectory($0, in: parent) }
        case .newNote(let parent):
            NameSheet(title: "New Note", label: "Title", initial: "", button: "Create", note: place(parent),
                      check: { model.nameProblem($0, kind: .note, in: parent) }) { model.createNote($0, in: parent) }
        case .rename(let id):
            NameSheet(title: "Rename", label: "Name", initial: model.library.node(id)?.title ?? "", button: "Rename",
                      check: { name in
                          guard let node = model.library.node(id) else { return nil }
                          return node.kind == .tab ? model.tabNameProblem(name, except: id)
                              : model.nameProblem(name, kind: node.kind, in: model.library.parent(of: id)?.id, except: id)
                      }) { model.rename(id, to: $0) }
        case .tags(let id): TagsSheet(id: id)
        case .link: LinkSheet(host: host ?? model)
        case .noteLink: LinkSheet(host: host ?? model, startAtNote: true)
        case .editLink(let index): LinkSheet(host: host ?? model, editing: index)
        case .versions: VersionsSheet(host: host ?? model)
        case .newTable: TableSheet(host: host ?? model, editing: nil)
        case .tableSize(let index): TableSheet(host: host ?? model, editing: index)
        case .restore(let url, let info): RestoreSheet(zip: url, info: info)
        }
    }

    private func place(_ id: String) -> String {
        "In " + model.library.trail(to: id).map(\.title).joined(separator: " › ")
    }
}

private struct SheetFrame<Content: View>: View {
    let title: String
    var width: CGFloat = 420
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: DS.gap) {
            Text(title).font(DS.heading)
            content
        }
        .padding(20)
        .frame(width: width)
    }
}

private struct NameSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let label: String
    let initial: String
    let button: String
    var note: String?
    /// Why the name typed can't be used (nil = it can); said under the box, and the button waits.
    var check: ((String) -> String?)?
    let action: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    /// True from the moment Create / Rename is pressed. The name is not checked again after that: the sheet is still
    /// on screen for a moment while it closes, and by then the new item exists — so the check said "there is already
    /// one called that" about the very thing just made (Matt's bug, Dec 7 2026).
    @State private var done = false
    private var trouble: String? { done || clean.isEmpty ? nil : check?(clean) }

    var body: some View {
        let trouble = trouble   // asked once each time the sheet is drawn
        SheetFrame(title: title) {
            if let note { Text(note).font(DS.secondary).foregroundStyle(.secondary) }
            TextField(label, text: $text).textFieldStyle(.roundedBorder).focused($focused).onSubmit(go)
            if let trouble { Label(trouble, systemImage: "exclamationmark.triangle.fill").font(DS.small).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(button, action: go).keyboardShortcut(.defaultAction).disabled(clean.isEmpty || trouble != nil)
            }
        }
        .onAppear { text = initial; focused = true }
    }

    private var clean: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func go() {
        guard !done, !clean.isEmpty, trouble == nil else { return }
        let name = clean
        done = true
        dismiss()
        action(name)
    }
}

/// The tags of a note (or a tab or directory): the ones it has, each with an ✕; a box to add one; and every tag in
/// use in the notes folder to choose from, narrowed as letters are typed. A tag typed that is nearly one there is
/// already ("cars" when there is "car") is asked about before it is added, so the same thing isn't tagged two ways.
/// What is typed and chosen is worked out by `TagPicker` (the core), where the tests can reach it.
private struct TagsSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var picker = TagPicker(tags: [], known: [])
    @State private var text = ""
    @State private var done = false
    /// How tall the note's own tags are, set out in rows (their area scrolls past a few rows).
    @State private var ownHeight: CGFloat = 24
    @FocusState private var focused: Bool

    private var typed: Bool { !Tags.parse(text).isEmpty }

    var body: some View {
        SheetFrame(title: "Tags for “\(model.library.node(id)?.title ?? "")”", width: 480) {
            Text("Tags are extra words search looks at. Choose from your tags, so one thing isn't tagged two ways.")
                .font(DS.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if picker.tags.isEmpty {
                Text("No tags here yet.").font(DS.secondary).foregroundStyle(.secondary)
            } else {
                // at most about four rows high, then it scrolls: a note with a great many tags would otherwise
                // make the sheet taller than the screen, its Save button out of reach
                ScrollView {
                    FlowRows { ForEach(picker.tags, id: \.self) { tag in OwnTag(text: tag) { picker.remove(tag) } } }
                        .padding(.horizontal, 1)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { ownHeight = $0 }
                }
                .frame(height: min(ownHeight, 120))
            }
            HStack(spacing: 8) {
                TextField("Add a tag", text: $text).textFieldStyle(.roundedBorder).focused($focused).onSubmit(add)
                Button("Add") { text = picker.add(text) }.disabled(!typed || picker.question != nil)
                    .keyboardShortcut(typed && picker.question == nil ? .defaultAction : nil)
            }
            if let q = picker.question {
                VStack(alignment: .leading, spacing: 8) {
                    Label { Text("You already have the tag “\(q.existing)”.") } icon: { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange) }
                        .font(DS.secondary)
                    HStack(spacing: 8) {
                        Button("Use “\(q.existing)”") { text = picker.useExisting(text) }.keyboardShortcut(.defaultAction)
                        Button("Add “\(q.typed)” Anyway") { text = picker.addAnyway(text) }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: DS.radiusSmall))
            }
            Text("Your tags").font(DS.section).padding(.top, 2)
            YourTags(picker: $picker, text: text)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(typed || picker.question != nil ? nil : .defaultAction)
            }
        }
        .onAppear {
            picker = TagPicker(tags: model.library.node(id)?.tags ?? [], known: Tags.inUse(model.library).map(\.tag))
            if let t = model.typedForPicture { model.typedForPicture = nil; text = picker.add(t) }
            focused = true
        }
        .onChange(of: text) { _, now in picker.typing(now) }
    }

    /// Return or Add: what was typed goes on (or the question is asked). Return while the question shows means
    /// Use (the button lit as the one Return presses), so a tag is never doubled by pressing Return twice. Return
    /// with nothing typed saves. (Return in the box reaches only this, never the sheet's lit button.)
    private func add() {
        if picker.question != nil { text = picker.useExisting(text); return }
        if !typed { save(); return }
        text = picker.add(text)
    }

    private func save() {
        guard !done else { return }
        // words still in the box are added first; one that is nearly a tag there already is asked about instead
        if typed { text = picker.add(text); if picker.question != nil { return } }
        done = true
        dismiss()
        model.setTags(id, picker.tags)
    }
}

/// One of the tags the note has, with an ✕ to take it off.
private struct OwnTag: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    let remove: () -> Void
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "tag").font(.system(size: 9, weight: .semibold))
            Text(text).font(.system(size: 12, weight: .medium)).lineLimit(1)
            Button(action: remove) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                .buttonStyle(.plain).help("Take “\(text)” off").accessibilityLabel("Take \(text) off")
        }
        .padding(.leading, 8).padding(.trailing, 7).padding(.vertical, 3)
        .background(Theme.accent.opacity(scheme == .dark ? 0.30 : 0.16), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.35)))
    }
}

/// Every tag in use, to click: those this note has are ticked. Narrowed to what is being typed.
private struct YourTags: View {
    @Binding var picker: TagPicker
    let text: String
    var body: some View {
        let shown = picker.shown(for: text)
        ScrollView {
            if picker.known.isEmpty {
                Text("No tags yet. Type one above.").font(DS.secondary).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            } else if shown.isEmpty {
                // (while a tag is asked about, Return means Use, so it isn't offered as the way to add it)
                Text(picker.question == nil ? "None of your tags is like that. Press Return to add it as a new tag." : "None of your tags is like that.")
                    .font(DS.secondary).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                FlowRows {
                    ForEach(shown, id: \.self) { tag in
                        ChoiceTag(text: tag, on: picker.has(tag)) { picker.toggle(tag) }
                    }
                }
                .padding(1)
            }
        }
        .frame(height: 140)
    }
}

/// One of "Your tags": a click puts it on the note, or takes it off when it is ticked.
private struct ChoiceTag: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    let on: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: on ? "checkmark" : "tag").font(.system(size: 9, weight: .semibold))
                Text(text).font(.system(size: 12, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(on ? Color.secondary : Color.primary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(hover ? DS.hover(scheme).opacity(2) : DS.hover(scheme), in: Capsule())
            .overlay(Capsule().strokeBorder(DS.edge(scheme)))
            .opacity(on ? 0.75 : 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(on ? "Take “\(text)” off" : "Put “\(text)” on")
    }
}

/// Adds a link, or (with `editing`) changes the one at that place in the note: its friendly name and where it goes.
/// A link goes to a web address or to another note (chosen from a list, found by typing part of its name). An
/// attached file's link always goes to its file, so only its name can change.
private struct LinkSheet: View {
    @EnvironmentObject var model: AppModel
    /// The note this is for: the main window's, or one in a window of its own.
    let host: any NoteHost
    @Environment(\.dismiss) private var dismiss
    var editing: Int?
    /// Opened from "Link to Another Note…": the sheet starts at the list of notes.
    var startAtNote = false
    @State private var name = ""
    @State private var address = ""
    @State private var fileName: String?
    /// Where the link goes: a web address, or another note.
    @State private var toNote = false
    @State private var noteWords = ""
    @State private var pickedNote: String?
    @FocusState private var focus: Int?

    var body: some View {
        let notes = toNote && fileName == nil ? model.notesToLink(matching: noteWords, from: host.hostedNoteID) : []
        SheetFrame(title: editing == nil ? "Add a Link" : (fileName == nil ? "Edit Link" : "Edit Name"), width: 460) {
            if fileName == nil {
                Picker("", selection: $toNote) {
                    Text("To a web address").tag(false)
                    Text("To another note").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Name")
                    TextField(toNote ? (pickedNote.flatMap { model.noteTitle($0) } ?? "Name shown in the note") : "Name shown in the note", text: $name)
                        .textFieldStyle(.roundedBorder).focused($focus, equals: 0).onSubmit(go)
                }
                GridRow {
                    Text(fileName != nil ? "File" : (toNote ? "Note" : "Address"))
                    if let fileName {
                        Text(fileName).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    } else if toNote {
                        TextField("Type part of the note's name to find it", text: $noteWords).textFieldStyle(.roundedBorder).focused($focus, equals: 2).onSubmit(go)
                    } else {
                        TextField("https://…", text: $address).textFieldStyle(.roundedBorder).focused($focus, equals: 1).onSubmit(go)
                    }
                }
            }
            if fileName != nil {
                Text("The name is what the link says in the note. While pictures are shown in the note, a picture's name is what you see when they are switched to links.")
                    .font(DS.small).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if toNote {
                NoteList(notes: notes, picked: $pickedNote, empty: Search.words(noteWords).isEmpty ? "There are no other notes to link to yet." : "No note has those words in its name or its text.", choose: go)
                Text("Click a note, then Add (or double-click it). Left empty, the link's name is the note's name. The link keeps working when that note is renamed or moved.")
                    .font(DS.small).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editing == nil ? "Add" : "Save", action: go).keyboardShortcut(.defaultAction).disabled(fileName == nil && target == nil)
            }
        }
        .onAppear {
            if let editing, let info = host.editor.linkInfo(at: editing) {
                name = info.name; fileName = info.fileName
                if let id = Doc.noteID(info.target) { toNote = true; pickedNote = id } else { address = info.fileName == nil ? info.target : "" }
                focus = 0
                return
            }
            name = host.editor.selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
            toNote = startAtNote
            if let s = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), s.hasPrefix("http://") || s.hasPrefix("https://"), !s.contains(" ") { address = s }
            focus = toNote ? 2 : (name.isEmpty ? 0 : 1)
        }
        .onChange(of: toNote) { _, now in if fileName == nil { focus = now ? 2 : 1 } }
        // typing narrows the list, and the note at the top of it is the one Return takes
        .onChange(of: noteWords) { _, words in if !Search.words(words).isEmpty { pickedNote = model.notesToLink(matching: words, from: host.hostedNoteID).first?.id } }
    }

    /// Where the link will go, as it is kept: "example.com" → "https://example.com", "localhost:3030" →
    /// "http://localhost:3030"; another note → "note:" and its id. nil while there is nowhere yet.
    private var target: String? { toNote ? pickedNote.flatMap { model.noteTitle($0) == nil ? nil : Doc.noteLink($0) } : Links.normalize(address) }

    private func go() {
        guard fileName != nil || target != nil else { return }
        var shown = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if shown.isEmpty, fileName == nil, toNote, let id = pickedNote { shown = model.noteTitle(id) ?? "" }
        dismiss()
        host.editor.focus()
        if let editing { host.editor.changeLink(at: editing, name: shown, target: fileName == nil ? target : nil) }
        else if let target { host.editor.insertLink(name: shown, target: target) }
    }
}

/// The notes to choose from in the link sheet: each with where it is, the chosen one lit. One fixed height, so the
/// sheet does not jump about while the list changes with what is typed.
private struct NoteList: View {
    @EnvironmentObject var model: AppModel
    let notes: [Node]
    @Binding var picked: String?
    let empty: String
    let choose: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                if notes.isEmpty { Text(empty).font(DS.secondary).foregroundStyle(.secondary).padding(8) }
                ForEach(notes) { note in
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text").font(.system(size: 13)).foregroundStyle(model.colorCode(of: note)?.tint ?? Color.secondary).frame(width: 18)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(note.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Text(model.library.trail(to: note.id).dropLast().map(\.title).joined(separator: " › ")).font(DS.small).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(note.id == picked ? Theme.accent.opacity(0.3) : Color.clear, in: RoundedRectangle(cornerRadius: DS.radiusSmall))
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { picked = note.id; choose() }
                    .onTapGesture { picked = note.id }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(note.title)
                }
            }
            .padding(4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 196)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: DS.radiusSmall))
        .overlay(RoundedRectangle(cornerRadius: DS.radiusSmall).strokeBorder(Color.primary.opacity(0.12)))
    }
}

/// A new table's size, or (with `editing`) the size of the table at that place in the note: rows and columns are
/// added or taken away at the end. Single rows and columns are added and removed from the table's right-click menu.
private struct TableSheet: View {
    @EnvironmentObject var model: AppModel
    /// The note this is for: the main window's, or one in a window of its own.
    let host: any NoteHost
    @Environment(\.dismiss) private var dismiss
    var editing: Int?
    @State private var rows = 3
    @State private var columns = 3
    @State private var had: (rows: Int, columns: Int)?

    var body: some View {
        SheetFrame(title: editing == nil ? "Add a Table" : "Table Size", width: 360) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Rows")
                    TextField("", value: $rows, format: .number).textFieldStyle(.roundedBorder).frame(width: 60).multilineTextAlignment(.trailing)
                    Stepper("", value: $rows, in: 1...NoteTable.maxRows).labelsHidden()
                }
                GridRow {
                    Text("Columns")
                    TextField("", value: $columns, format: .number).textFieldStyle(.roundedBorder).frame(width: 60).multilineTextAlignment(.trailing)
                    Stepper("", value: $columns, in: 1...NoteTable.maxColumns).labelsHidden()
                }
            }
            if let had, rows < had.rows || columns < had.columns {
                Label("Rows and columns are taken away from the end, with what is in them.", systemImage: "exclamationmark.triangle.fill")
                    .font(DS.small).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(editing == nil ? "You can add or remove rows and columns later: right-click in the table. Drag its lines to make a column wider or a row taller."
                     : "Rows and columns are added at the end. To add or remove one in the middle, right-click in the table.")
                    .font(DS.small).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editing == nil ? "Add" : "Save") {
                    let r = min(max(rows, 1), NoteTable.maxRows), c = min(max(columns, 1), NoteTable.maxColumns)
                    dismiss()
                    host.editor.focus()
                    if let editing { host.editor.resizeTable(at: editing, rows: r, columns: c) } else { host.editor.insertTable(rows: r, columns: c) }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            if let editing, let size = host.editor.tableSize(at: editing) { rows = size.rows; columns = size.columns; had = size }
        }
    }
}

private struct VersionsSheet: View {
    @EnvironmentObject var model: AppModel
    /// The note this is for: the main window's, or one in a window of its own.
    let host: any NoteHost
    @Environment(\.dismiss) private var dismiss
    /// Read from the disk when the sheet opens and after each restore or delete.
    @State private var versions: [NoteVersion] = []
    @State private var picked: NoteVersion?
    /// Said after a restore, so it is clear what happened and which version is the one just replaced.
    @State private var said: String?
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .medium; f.doesRelativeDateFormatting = true; return f }()

    var body: some View {
        SheetFrame(title: "Earlier Versions", width: 720) {
            if versions.isEmpty {
                Text(model.settings.versionsToKeep == 0
                     ? "Earlier versions are turned off (Settings › General keeps 0)."
                     : "No earlier versions. One is kept each time you come back to a note and change it.")
                    .font(DS.secondary).foregroundStyle(.secondary).padding(.vertical, 20)
            } else {
                HStack(alignment: .top, spacing: DS.gap) {
                    List(versions, selection: Binding(get: { picked?.id }, set: { id in picked = versions.first { $0.id == id } })) { v in
                        Text(VersionsSheet.time.string(from: v.date)).tag(v.id)
                    }
                    .frame(width: 230, height: 340)
                    ScrollView {
                        Text(picked.map { model.versionText($0).plainText } ?? "Choose a version to read it.")
                            .font(DS.secondary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    }
                    .frame(height: 340)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: DS.radiusSmall))
                    .overlay(RoundedRectangle(cornerRadius: DS.radiusSmall).strokeBorder(Color.primary.opacity(0.1)))
                }
                if let said { Text(said).font(DS.small.weight(.semibold)) }
                Text("Restoring keeps what the note says now as a version first, so you can go back; delete that version afterwards if you don't want it. Up to \(model.settings.versionsToKeep) are kept (Settings › General).")
                    .font(DS.small).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if !versions.isEmpty {
                    Button("Delete This Version…", role: .destructive) { deletePicked() }.disabled(picked == nil)
                        .help("Deletes only the version selected in the list; the note itself is not changed")
                }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                if !versions.isEmpty {
                    Button("Restore This Version") { restorePicked() }.disabled(picked == nil)
                }
            }
        }
        .onAppear { reload(select: nil) }
    }

    private func reload(select id: String?) {
        versions = host.versions
        picked = versions.first { $0.id == id } ?? versions.first
    }

    /// The sheet stays open after a restore: the version at the top is now what the note said a moment ago, ready to
    /// be deleted if it was the mistake.
    private func restorePicked() {
        guard let v = picked else { return }
        let when = VersionsSheet.time.string(from: v.date)
        let before = Set(versions.map(\.id))
        host.restore(v)
        versions = host.versions
        let added = versions.first { !before.contains($0.id) }
        picked = added ?? versions.first
        said = added == nil ? "The note already said what the version from \(when) says."
            : "The note is back to the version from \(when). What it said just before is selected in the list: delete it if you don't want to keep it."
    }

    private func deletePicked() {
        guard let v = picked, let i = versions.firstIndex(of: v) else { return }
        guard model.deleteVersion(v, when: VersionsSheet.time.string(from: v.date)) else { return }
        said = nil
        versions = host.versions
        picked = versions.isEmpty ? nil : versions[min(i, versions.count - 1)]
    }
}

private struct RestoreSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let zip: URL
    let info: BackupInfo
    @State private var asCopy = false
    @State private var ending = "restore"
    @State private var destination = ""   // "" = where it was
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; return f }()

    /// A backup of a directory or note can go into another tab or directory.
    private var canChoosePlace: Bool { info.scope.split(separator: "/").count > 1 }
    private var places: [(id: String, label: String)] {
        model.library.all.filter(\.isContainer).map { n in (n.id, model.library.trail(to: n.id).map(\.title).joined(separator: " › ")) }
    }

    var body: some View {
        SheetFrame(title: "Restore From a Backup", width: 520) {
            VStack(alignment: .leading, spacing: 4) {
                Text(info.isEverything ? "A backup of everything" : "A backup of “\(info.title.isEmpty ? info.scope : info.title)”").font(DS.section)
                Text([info.made.map { "Made \(RestoreSheet.time.string(from: $0))" }, info.notes == 1 ? "1 note" : "\(info.notes) notes"].compactMap { $0 }.joined(separator: " · "))
                    .font(DS.secondary).foregroundStyle(.secondary)
            }
            Picker("", selection: $asCopy) {
                Text("Put it back where it was").tag(false)
                Text("Bring it in as a copy").tag(true)
            }
            .pickerStyle(.radioGroup).labelsHidden()
            if asCopy {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        Text("Name ending")
                        TextField("restore", text: $ending).textFieldStyle(.roundedBorder).frame(width: 180)
                    }
                    if canChoosePlace {
                        GridRow {
                            Text("Put it in")
                            Picker("", selection: $destination) {
                                Text("Where it was").tag("")
                                ForEach(places, id: \.id) { Text($0.label).tag($0.id) }
                            }
                            .labelsHidden().frame(maxWidth: 300)
                        }
                    }
                }
                Text(info.isEverything
                     ? "Every tab in the backup comes in as a new tab whose name ends with “\(cleanEnding)”. Nothing you have now is changed."
                     : "It comes in under a name that ends with “\(cleanEnding)”. Nothing you have now is changed.")
                    .font(DS.small).foregroundStyle(.secondary)
            } else {
                Text("Only what is missing is put back. A note that is still there is left exactly as it is, even if the backup's copy is different.")
                    .font(DS.small).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Restore") {
                    dismiss()
                    let into = destination.isEmpty ? nil : model.library.node(destination)?.url
                    model.restore(zip, mode: asCopy ? .copy(ending: cleanEnding, into: into) : .whereItWas)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var cleanEnding: String {
        let e = ending.trimmingCharacters(in: CharacterSet(charactersIn: " _"))
        return e.isEmpty ? "restore" : e
    }
}
