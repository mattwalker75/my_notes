// What the notes folder holds, as the app sees it: tabs at the top, directories and notes inside them. Every item is
// a folder on disk; `url` is that folder.
import Foundation

public enum NodeKind: String, Sendable { case tab, directory, note }

/// A tab, a directory or a note.
public struct Node: Identifiable, Equatable, Sendable {
    /// Stays the same when the item is renamed or moved (kept in its YAML file).
    public var id: String
    public var kind: NodeKind
    public var title: String
    public var tags: [String]
    /// The item's folder.
    public var url: URL
    /// What a tab or directory holds, in the person's order. Always empty for a note.
    public var children: [Node] = []
    /// A tab's colour (one of `TabColors.all`).
    public var color: String?
    /// When a note was last saved.
    public var modified: Date?
    /// A note's text without its styling (what search looks through).
    public var text: String = ""

    public var isContainer: Bool { kind != .note }
    /// Notes in here, at any depth.
    public var noteCount: Int { kind == .note ? 1 : children.reduce(0) { $0 + $1.noteCount } }
    /// Directories in here, at any depth.
    public var directoryCount: Int { children.reduce(0) { $0 + ($1.kind == .directory ? 1 : 0) + $1.directoryCount } }

    /// This item and everything in it, top first.
    public var all: [Node] { [self] + children.flatMap(\.all) }
}

public enum TabColors {
    public static let all = ["yellow", "pink", "blue", "green", "orange", "purple", "teal", "red"]
}

/// Everything in the notes folder.
public struct Library: Equatable, Sendable {
    public var root: URL
    public var tabs: [Node]
    public init(root: URL, tabs: [Node] = []) { self.root = root; self.tabs = tabs }

    public var all: [Node] { tabs.flatMap(\.all) }

    public func node(_ id: String?) -> Node? {
        guard let id else { return nil }
        return trail(to: id).last
    }

    /// From the tab down to the item: [tab, directory, …, item]. Empty when there is no such item.
    public func trail(to id: String) -> [Node] {
        func walk(_ n: Node) -> [Node]? {
            if n.id == id { return [n] }
            for c in n.children { if let t = walk(c) { return [n] + t } }
            return nil
        }
        for t in tabs { if let found = walk(t) { return found } }
        return []
    }

    public func parent(of id: String) -> Node? {
        let t = trail(to: id)
        return t.count >= 2 ? t[t.count - 2] : nil
    }

    public func tab(containing id: String) -> Node? { trail(to: id).first }
}

/// One note file as read from disk.
public struct NoteFile: Equatable, Sendable {
    public var id: String
    public var title: String
    public var tags: [String]
    public var created: Date?
    public var modified: Date?
    /// Pictures among the attached files are drawn inside the note (otherwise they are links like any other file).
    public var showPictures: Bool
    /// How wide those pictures are drawn, in points.
    public var pictureWidth: Int
    /// The text, in the note file's own plain form (Markup.swift).
    public var body: String

    public init(id: String = UUID().uuidString, title: String, tags: [String] = [], created: Date? = nil, modified: Date? = nil,
                showPictures: Bool = false, pictureWidth: Int = NoteFile.defaultPictureWidth, body: String = "") {
        self.id = id; self.title = title; self.tags = tags; self.created = created; self.modified = modified
        self.showPictures = showPictures; self.pictureWidth = pictureWidth; self.body = body
    }

    public static let defaultPictureWidth = 320
    public static let pictureWidths = 80...1200

    public var doc: Doc { Doc.parse(body) }

    static let stamp: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()

    public var yaml: YamlDoc {
        var y = YamlDoc()
        y["id"] = .string(id)
        y["title"] = .string(title)
        y["tags"] = .list(tags)
        if let created { y["created"] = .string(NoteFile.stamp.string(from: created)) }
        if let modified { y["modified"] = .string(NoteFile.stamp.string(from: modified)) }
        y["pictures"] = .string(showPictures ? "shown" : "links")
        y["picture_width"] = .string(String(pictureWidth))
        y["body"] = .block(body)
        return y
    }

    public init(yaml y: YamlDoc, fallbackTitle: String) {
        id = y.string("id").flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString
        title = y.string("title").flatMap { $0.isEmpty ? nil : $0 } ?? fallbackTitle
        tags = Tags.clean(y.list("tags"))
        created = y.string("created").flatMap(NoteFile.stamp.date)
        modified = y.string("modified").flatMap(NoteFile.stamp.date)
        showPictures = y.string("pictures") == "shown"
        let w = y.string("picture_width").flatMap(Int.init) ?? NoteFile.defaultPictureWidth
        pictureWidth = min(max(w, NoteFile.pictureWidths.lowerBound), NoteFile.pictureWidths.upperBound)
        body = y.string("body") ?? ""
    }
}

public enum Tags {
    /// Tags as they are kept: trimmed, no leading "#", no empties, no repeats (case ignored), in the order given.
    public static func clean(_ raw: [String]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for t in raw {
            var s = t.trimmingCharacters(in: .whitespacesAndNewlines)
            while s.hasPrefix("#") { s.removeFirst() }
            s = s.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || !seen.insert(s.lowercased()).inserted { continue }
            out.append(s)
        }
        return out
    }

    /// "deploy, check list  #urgent" → ["deploy", "check list", "urgent"] (commas or new lines separate tags).
    public static func parse(_ text: String) -> [String] {
        clean(text.components(separatedBy: CharacterSet(charactersIn: ",\n")))
    }
}
