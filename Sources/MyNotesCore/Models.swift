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
    /// The name of the colour code a note is marked with (`ColorCode`), as its file says it. Notes only.
    public var colorCode: String?

    public var isContainer: Bool { kind != .note }
    /// Notes in here, at any depth.
    public var noteCount: Int { kind == .note ? 1 : children.reduce(0) { $0 + $1.noteCount } }
    /// Directories in here, at any depth.
    public var directoryCount: Int { children.reduce(0) { $0 + ($1.kind == .directory ? 1 : 0) + $1.directoryCount } }

    /// This item and everything in it, top first.
    public var all: [Node] { [self] + children.flatMap(\.all) }

    /// The colour codes (as `ColorCode.key`) of the notes in here, at any depth; for a note, its own. This is what a
    /// directory shows as dots: it has no colour of its own.
    public var colorCodeKeys: Set<String> {
        if kind == .note { return colorCode.map { [ColorCode.key($0)] } ?? [] }
        return children.reduce(into: Set<String>()) { $0.formUnion($1.colorCodeKeys) }
    }
}

/// A colour with a name of the person's own ("Current work" is blue) that a note can be marked with. The list is
/// kept in the notes folder's own file (`_my_notes.yaml`), one line each: `- "blue: Current work"`; a note names
/// its colour code in plain words (`color_code: "Current work"`). Names are unique, capitals ignored.
public struct ColorCode: Identifiable, Equatable, Sendable {
    public var name: String
    /// One of `ColorCode.colors`, or a colour of the person's own as "#RRGGBB".
    public var color: String

    public init(name: String, color: String) {
        self.name = ColorCode.cleanName(name)
        self.color = ColorCode.cleanColor(color)
    }

    public static let colors = ["blue", "purple", "pink", "red", "orange", "yellow", "green", "teal", "graphite"]
    /// The colour of a code whose line names none, or one the app doesn't know.
    public static let fallbackColor = "graphite"

    /// What two names are compared by: capitals and spaces at the ends don't make a name different.
    public static func key(_ name: String) -> String {
        cleanName(name).folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
    }
    public var key: String { ColorCode.key(name) }
    public var id: String { key }

    /// A name on one line, without spaces at its ends.
    public static func cleanName(_ raw: String) -> String {
        raw.components(separatedBy: .newlines).joined(separator: " ").replacingOccurrences(of: "\t", with: " ").trimmingCharacters(in: .whitespaces)
    }

    /// "Blue" → "blue", "#12abef" → "#12ABEF"; nil when it is neither a colour's name nor "#RRGGBB".
    static func knownColor(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if colors.contains(s) { return s }
        let hex = s.hasPrefix("#") ? String(s.dropFirst()) : ""
        if hex.utf8.count == 6, hex.utf8.allSatisfy({ ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) }) { return "#" + hex.uppercased() }
        return nil
    }
    public static func cleanColor(_ raw: String) -> String { knownColor(raw) ?? fallbackColor }

    /// The line it is kept as: the colour, then its name.
    var line: String { "\(color): \(name)" }

    /// A line of the list as written, or as typed by hand: "blue: Current work". A line with no colour in front (or
    /// one the app doesn't know) is all name, and grey.
    init?(line: String) {
        let t = ColorCode.cleanName(line)
        guard !t.isEmpty else { return nil }
        if let colon = t.firstIndex(of: ":"), let c = ColorCode.knownColor(String(t[..<colon])) {
            let n = ColorCode.cleanName(String(t[t.index(after: colon)...]))
            if !n.isEmpty { self.init(name: n, color: c); return }
        }
        self.init(name: t, color: ColorCode.fallbackColor)
    }

    /// The list as it is kept: no empty names, no name twice (the first one stays).
    public static func clean(_ raw: [ColorCode]) -> [ColorCode] {
        var seen = Set<String>(), out: [ColorCode] = []
        for c in raw {
            let tidy = ColorCode(name: c.name, color: c.color)
            if tidy.key.isEmpty || !seen.insert(tidy.key).inserted { continue }
            out.append(tidy)
        }
        return out
    }
}

public enum TabColors {
    public static let all = ["yellow", "pink", "blue", "green", "orange", "purple", "teal", "red"]
}

/// Everything in the notes folder.
public struct Library: Equatable, Sendable {
    public var root: URL
    public var tabs: [Node]
    /// The colour codes notes can be marked with, in the person's order.
    public var colorCodes: [ColorCode]
    public init(root: URL, tabs: [Node] = [], colorCodes: [ColorCode] = []) { self.root = root; self.tabs = tabs; self.colorCodes = colorCodes }

    /// The colour code of that name (nil for no name, or a name the list doesn't have).
    public func colorCode(named name: String?) -> ColorCode? {
        guard let name else { return nil }
        let key = ColorCode.key(name)
        return colorCodes.first { $0.key == key }
    }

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
    /// The name of the colour code the note is marked with (nil = none).
    public var colorCode: String?
    public var created: Date?
    public var modified: Date?
    /// Pictures among the attached files are drawn inside the note (otherwise they are links like any other file).
    public var showPictures: Bool
    /// How wide those pictures are drawn, in points.
    public var pictureWidth: Int
    /// How `body` is written (`Doc.currentFormat`; a file that doesn't say is 1). Kept as the file has it until the
    /// text itself is written again: what a line means depends on it.
    public var format: Int
    /// The text, in the note file's own plain form (Markup.swift).
    public var body: String

    public init(id: String = UUID().uuidString, title: String, tags: [String] = [], created: Date? = nil, modified: Date? = nil,
                showPictures: Bool = false, pictureWidth: Int = NoteFile.defaultPictureWidth, colorCode: String? = nil, format: Int = Doc.currentFormat, body: String = "") {
        self.id = id; self.title = title; self.tags = tags; self.created = created; self.modified = modified
        self.colorCode = colorCode; self.format = max(1, format)
        self.showPictures = showPictures; self.pictureWidth = pictureWidth; self.body = body
    }

    public static let defaultPictureWidth = 320
    public static let pictureWidths = 80...1200

    public var doc: Doc { Doc.parse(body, format: format) }

    static let stamp: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()

    /// A date as the files say it ("2026-12-07T15:42:10Z"). That exact form — the one the app writes — is read
    /// here directly, which is many times faster than the general reader and adds up over a whole notes folder;
    /// any other form (another time zone, typed by hand) goes to the general reader as before.
    static func date(_ s: String) -> Date? {
        let u = Array(s.utf8)
        func n(_ from: Int, _ count: Int) -> Int? {
            var v = 0
            for i in from..<from + count { guard u[i] >= 0x30, u[i] <= 0x39 else { return nil }; v = v * 10 + Int(u[i] - 0x30) }
            return v
        }
        if u.count == 20, u[4] == 0x2D, u[7] == 0x2D, u[10] == 0x54, u[13] == 0x3A, u[16] == 0x3A, u[19] == 0x5A,
           let y = n(0, 4), let mo = n(5, 2), let d = n(8, 2), let h = n(11, 2), let mi = n(14, 2), let sec = n(17, 2),
           (1...12).contains(mo), (1...31).contains(d), h < 24, mi < 60, sec < 60 {
            var t = tm()
            t.tm_year = Int32(y - 1900); t.tm_mon = Int32(mo - 1); t.tm_mday = Int32(d); t.tm_hour = Int32(h); t.tm_min = Int32(mi); t.tm_sec = Int32(sec)
            let seconds = timegm(&t)
            // a day the month doesn't have (Feb 30) comes back as another day: that is not a date, ask the general reader
            if Int(t.tm_mday) == d, Int(t.tm_mon) == mo - 1, y >= 1 { return Date(timeIntervalSince1970: TimeInterval(seconds)) }
        }
        return stamp.date(from: s)
    }

    public var yaml: YamlDoc {
        var y = YamlDoc()
        y["id"] = .string(id)
        y["title"] = .string(title)
        y["tags"] = .list(tags)
        // only a note that has one says so: a note without a colour code is written exactly as before there were any
        if let colorCode, !colorCode.isEmpty { y["color_code"] = .string(colorCode) }
        if let created { y["created"] = .string(NoteFile.stamp.string(from: created)) }
        if let modified { y["modified"] = .string(NoteFile.stamp.string(from: modified)) }
        y["pictures"] = .string(showPictures ? "shown" : "links")
        y["picture_width"] = .string(String(pictureWidth))
        // (a note still written the first way says nothing, exactly as it always did)
        if format > 1 { y["format"] = .string(String(format)) }
        y["body"] = .block(body)
        return y
    }

    public init(yaml y: YamlDoc, fallbackTitle: String) {
        id = y.string("id").flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString
        title = y.string("title").flatMap { $0.isEmpty ? nil : $0 } ?? fallbackTitle
        tags = Tags.clean(y.list("tags"))
        colorCode = y.string("color_code").map(ColorCode.cleanName).flatMap { $0.isEmpty ? nil : $0 }
        created = y.string("created").flatMap(NoteFile.date)
        modified = y.string("modified").flatMap(NoteFile.date)
        showPictures = y.string("pictures") == "shown"
        let w = y.string("picture_width").flatMap(Int.init) ?? NoteFile.defaultPictureWidth
        pictureWidth = min(max(w, NoteFile.pictureWidths.lowerBound), NoteFile.pictureWidths.upperBound)
        format = max(1, y.string("format").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? 1)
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
