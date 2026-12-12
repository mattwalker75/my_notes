// The small sheets: a name for something new or renamed, tags, a link, a note's earlier versions, and restoring a backup.
import SwiftUI
import MyNotesCore

struct SheetView: View {
    @EnvironmentObject var model: AppModel
    let sheet: Sheet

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
        case .link: LinkSheet()
        case .editLink(let index): LinkSheet(editing: index)
        case .versions: VersionsSheet()
        case .newTable: TableSheet(editing: nil)
        case .tableSize(let index): TableSheet(editing: index)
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

private struct TagsSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        SheetFrame(title: "Tags for “\(model.library.node(id)?.title ?? "")”") {
            Text("Tags are extra words search looks at. Separate them with commas.").font(DS.secondary).foregroundStyle(.secondary)
            TextField("deploy, checklist, urgent", text: $text).textFieldStyle(.roundedBorder).focused($focused).onSubmit(go)
            let tags = Tags.parse(text)
            if !tags.isEmpty { HStack(spacing: 6) { ForEach(tags.prefix(8), id: \.self) { TagChip(text: $0) } } }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save", action: go).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { text = (model.library.node(id)?.tags ?? []).joined(separator: ", "); focused = true }
    }

    private func go() { dismiss(); model.setTags(id, Tags.parse(text)) }
}

/// Adds a link, or (with `editing`) changes the one at that place in the note: its friendly name and, for a web
/// link, the address it goes to. An attached file's link always goes to its file, so only its name can change.
private struct LinkSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var editing: Int?
    @State private var name = ""
    @State private var address = ""
    @State private var fileName: String?
    @FocusState private var focus: Int?

    var body: some View {
        SheetFrame(title: editing == nil ? "Add a Link" : (fileName == nil ? "Edit Link" : "Edit Name")) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Name")
                    TextField("Name shown in the note", text: $name).textFieldStyle(.roundedBorder).focused($focus, equals: 0).onSubmit(go)
                }
                GridRow {
                    Text(fileName == nil ? "Address" : "File")
                    if let fileName {
                        Text(fileName).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    } else {
                        TextField("https://…", text: $address).textFieldStyle(.roundedBorder).focused($focus, equals: 1).onSubmit(go)
                    }
                }
            }
            if fileName != nil {
                Text("The name is what the link says in the note. While pictures are shown in the note, a picture's name is what you see when they are switched to links.")
                    .font(DS.small).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editing == nil ? "Add" : "Save", action: go).keyboardShortcut(.defaultAction).disabled(fileName == nil && target == nil)
            }
        }
        .onAppear {
            if let editing, let info = model.editor.linkInfo(at: editing) {
                name = info.name; fileName = info.fileName
                address = info.fileName == nil ? info.target : ""
                focus = 0
                return
            }
            name = model.editor.selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
            if let s = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), s.hasPrefix("http://") || s.hasPrefix("https://"), !s.contains(" ") { address = s }
            focus = name.isEmpty ? 0 : 1
        }
    }

    /// The address as it will be kept ("example.com" → "https://example.com", "localhost:3030" → "http://localhost:3030").
    private var target: String? { Links.normalize(address) }

    private func go() {
        guard fileName != nil || target != nil else { return }
        dismiss()
        model.editor.focus()
        if let editing { model.editor.changeLink(at: editing, name: name, target: target) }
        else if let target { model.editor.insertLink(name: name.trimmingCharacters(in: .whitespacesAndNewlines), target: target) }
    }
}

/// A new table's size, or (with `editing`) the size of the table at that place in the note: rows and columns are
/// added or taken away at the end. Single rows and columns are added and removed from the table's right-click menu.
private struct TableSheet: View {
    @EnvironmentObject var model: AppModel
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
                    model.editor.focus()
                    if let editing { model.editor.resizeTable(at: editing, rows: r, columns: c) } else { model.editor.insertTable(rows: r, columns: c) }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            if let editing, let size = model.editor.tableSize(at: editing) { rows = size.rows; columns = size.columns; had = size }
        }
    }
}

private struct VersionsSheet: View {
    @EnvironmentObject var model: AppModel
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
        versions = model.versions
        picked = versions.first { $0.id == id } ?? versions.first
    }

    /// The sheet stays open after a restore: the version at the top is now what the note said a moment ago, ready to
    /// be deleted if it was the mistake.
    private func restorePicked() {
        guard let v = picked else { return }
        let when = VersionsSheet.time.string(from: v.date)
        let before = Set(versions.map(\.id))
        model.restore(v)
        versions = model.versions
        let added = versions.first { !before.contains($0.id) }
        picked = added ?? versions.first
        said = added == nil ? "The note already said what the version from \(when) says."
            : "The note is back to the version from \(when). What it said just before is selected in the list: delete it if you don't want to keep it."
    }

    private func deletePicked() {
        guard let v = picked, let i = versions.firstIndex(of: v) else { return }
        guard model.deleteVersion(v, when: VersionsSheet.time.string(from: v.date)) else { return }
        said = nil
        versions = model.versions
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
