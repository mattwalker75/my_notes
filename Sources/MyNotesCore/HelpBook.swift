// The built-in help: a folder of plain Markdown pages (Help/ at the top of the repo, Contents/Resources/Help inside
// the built app), so it works with no internet and the same pages read well on GitHub. The app shows them in its
// Help window (Sources/MyNotes/HelpWindow.swift).
//
//   Help/index.md          the contents: a "# " title and any paragraphs (for GitHub only), then for each group a
//                          "## Group title" heading and a list in which every item is one link: "- [Page title](topic.md)"
//   Help/<topic>.md        one page per topic; a topic's name is small letters, digits and dashes
//   Help/pictures/<file>   the pictures the pages show (PNG, taken at 2x)
//
// A link to another page is an ordinary relative link, `[the words](keys.md)`, so it works on GitHub too
// (`help:keys` is accepted as well). A picture is a line of its own: `![caption](pictures/name.png)`.
//
// `HelpMarkdown` splits a page into the blocks the window draws: headings, paragraphs, bullet and numbered lists,
// notes (`> …`), fenced code, tables and pictures. The words inside a block (bold, italic, code, links) are left as
// Markdown for the window to draw — nothing in a page can run or load anything. Nothing here reads the notes folder.
import Foundation

public struct HelpTopic: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let group: String
    public init(id: String, title: String, group: String) { self.id = id; self.title = title; self.group = group }
}

public struct HelpGroup: Sendable, Equatable {
    public let title: String
    public let topics: [HelpTopic]
    public init(title: String, topics: [HelpTopic]) { self.title = title; self.topics = topics }
}

/// Why the help pages could not be read, as a sentence.
public enum HelpError: LocalizedError, Equatable {
    /// There is no index.md in this folder.
    case notFound(String)
    case unreadable(String)
    /// A mistake on one line of index.md.
    case index(line: Int, String)
    case noGroups

    public var errorDescription: String? {
        switch self {
        case .notFound(let folder): return "There is no \(HelpBook.indexName) in \(folder), so there are no help pages there."
        case .unreadable(let folder): return "The help pages' \(HelpBook.indexName) in \(folder) could not be read."
        case .index(let line, let what): return "Help/\(HelpBook.indexName), line \(line): \(what)"
        case .noGroups: return "Help/\(HelpBook.indexName) has no group of pages. A group starts with a line like “## Getting started”, with its pages listed under it."
        }
    }
}

public struct HelpBook: Sendable {
    public static let indexName = "index.md"
    public static let picturesName = "pictures"
    /// The folder the pages are in.
    public let folder: URL
    public let groups: [HelpGroup]
    public var topics: [HelpTopic] { groups.flatMap(\.topics) }
    public var picturesFolder: URL { folder.appendingPathComponent(HelpBook.picturesName, isDirectory: true) }

    public init(folder: URL, groups: [HelpGroup]) { self.folder = folder; self.groups = groups }

    /// Reads `index.md` in `folder`.
    public static func load(_ folder: URL) throws -> HelpBook {
        let url = folder.appendingPathComponent(indexName)
        guard FileManager.default.fileExists(atPath: url.path) else { throw HelpError.notFound(folder.path) }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw HelpError.unreadable(folder.path) }
        return try read(index: text, folder: folder)
    }

    /// Reads the contents page, strictly: every item of a group's list is exactly one link to `<topic>.md`, no page
    /// is listed twice, there is no list before the first group and at least one group, and no group is empty.
    /// Everything that is not a "## " heading or a list item (the title, paragraphs) is left alone.
    public static func read(index text: String, folder: URL) throws -> HelpBook {
        var groups: [(title: String, line: Int, topics: [HelpTopic])] = []
        var seen: [String: Int] = [:]
        var inFence = false
        for (n, raw) in HelpMarkdown.lines(text).enumerated() {
            let line = n + 1
            let s = raw.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("```") { inFence.toggle(); continue }
            if inFence { continue }
            if s.hasPrefix("## ") {
                let title = String(s.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                guard !title.isEmpty else { throw HelpError.index(line: line, "a group's heading has no words after “##”.") }
                groups.append((title, line, []))
                continue
            }
            guard let item = HelpMarkdown.bullet(s) else { continue }
            guard !groups.isEmpty else {
                throw HelpError.index(line: line, "a list comes before the first group. Put a group's heading, like “## Getting started”, above it.")
            }
            guard let link = HelpMarkdown.wholeLink(item), !link.words.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw HelpError.index(line: line, "“\(s)” is not one link to a page. Each item of a group is written like “- [Page title](page-name.md)”.")
            }
            let target = link.target
            let id = target.hasSuffix(".md") ? String(target.dropLast(3)) : ""
            guard isTopicId(id), id != "index" else {
                throw HelpError.index(line: line, "“\(target)” is not the name of a page. A page's name is written in small letters, digits and dashes, and ends in .md, like “the-window.md”.")
            }
            if let first = seen[id] { throw HelpError.index(line: line, "the page “\(target)” is listed twice (it is on line \(first) too).") }
            seen[id] = line
            groups[groups.count - 1].topics.append(HelpTopic(id: id, title: link.words.trimmingCharacters(in: .whitespaces), group: groups[groups.count - 1].title))
        }
        guard !groups.isEmpty else { throw HelpError.noGroups }
        if let empty = groups.first(where: { $0.topics.isEmpty }) {
            throw HelpError.index(line: empty.line, "the group “\(empty.title)” lists no pages.")
        }
        return HelpBook(folder: folder, groups: groups.map { HelpGroup(title: $0.title, topics: $0.topics) })
    }

    /// "the-window" — small letters, digits and dashes (it is also a file name).
    public static func isTopicId(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
    }

    public func topic(_ id: String) -> HelpTopic? { topics.first { $0.id == id } }
    public func pageURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).md") }

    /// The page's text, or nil when it is missing (or `id` is not a page's name).
    public func page(_ id: String) -> String? {
        guard HelpBook.isTopicId(id), id != "index" else { return nil }
        return try? String(contentsOf: pageURL(id), encoding: .utf8)
    }

    /// A picture's file, only ever inside Help/pictures: a name with "/", "\", ".." or a leading "." is refused.
    /// (Whether the file is there is not checked.)
    public func pictureURL(_ name: String) -> URL? {
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains("\\"), !name.contains("..") else { return nil }
        return picturesFolder.appendingPathComponent(name, isDirectory: false)
    }

    /// "pictures/the-window.png" → "the-window.png"; nil for a picture written anywhere else.
    public static func pictureName(ofTarget target: String) -> String? {
        var t = target
        if t.hasPrefix("./") { t.removeFirst(2) }
        guard t.hasPrefix(picturesName + "/") else { return nil }
        return String(t.dropFirst(picturesName.count + 1))
    }

    /// Topics whose title or page holds every word of `query` (any capitals, any accents). No words: every topic.
    /// Works only from `pages` in memory: it never reads the folder.
    public func search(_ query: String, pages: [String: String]) -> [HelpTopic] {
        let words = query.split(whereSeparator: { $0.isWhitespace }).map { HelpBook.fold(String($0)) }
        guard !words.isEmpty else { return topics }
        return topics.filter { t in
            let hay = HelpBook.fold(t.title + "\n" + HelpMarkdown.plainText(pages[t.id] ?? ""))
            return words.allSatisfy { hay.contains($0) }
        }
    }
    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }

    /// What is wrong with the pages, as sentences (empty when all is well): a topic without a page, a page that does
    /// not begin with its title, a link to a page the contents do not list, a link that is neither a page nor a web
    /// address, a picture that is not in Help/pictures, a picture file no page shows, a page the contents do not
    /// list, a picture written in the middle of a line.
    public func problems() -> [String] {
        var out: [String] = []
        let ids = Set(topics.map(\.id))
        var shown = Set<String>()
        let fm = FileManager.default
        for t in topics {
            guard let text = page(t.id) else { out.append("The contents list “\(t.title)”, but there is no \(t.id).md."); continue }
            let first = HelpMarkdown.lines(text).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
            if !(first ?? "").hasPrefix("# ") { out.append("\(t.id).md does not begin with its title (a line starting “# ”).") }
            for link in HelpMarkdown.links(in: text) {
                if let to = HelpMarkdown.topic(ofLink: link) {
                    if !ids.contains(to) { out.append("\(t.id).md links to “\(link)”, a page the contents do not list.") }
                } else if !HelpMarkdown.isWebAddress(link) {
                    out.append("\(t.id).md links to “\(link)”, which is neither a help page nor a web address.")
                }
            }
            for target in HelpMarkdown.pictures(in: text) {
                if let name = HelpBook.pictureName(ofTarget: target), let url = pictureURL(name), fm.fileExists(atPath: url.path) { shown.insert(name) }
                else { out.append("\(t.id).md shows the picture “\(target)”, which is not in Help/\(HelpBook.picturesName).") }
            }
            for line in HelpMarkdown.picturesInsideLines(text) {
                out.append("\(t.id).md, line \(line): a picture is in the middle of a line. A picture goes on a line of its own.")
            }
        }
        let pictures = (try? fm.contentsOfDirectory(atPath: picturesFolder.path)) ?? []
        for name in pictures.sorted() where !name.hasPrefix(".") && !shown.contains(name) {
            out.append("Help/\(HelpBook.picturesName)/\(name) is not shown by any page.")
        }
        let files = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in files.sorted() where name.hasSuffix(".md") && name != HelpBook.indexName && !ids.contains(String(name.dropLast(3))) {
            out.append("Help/\(name) is not in the contents (\(HelpBook.indexName)), so it can't be reached.")
        }
        return out
    }
}

public enum HelpMarkdown {
    public enum Block: Sendable, Equatable {
        case heading(level: Int, text: String)
        case paragraph(String)
        /// Items of a bullet list; `level` 0 = flush, 1 = under the item before it.
        case bullets([Item])
        /// Items of a numbered list, counted from `start`.
        case numbered(start: Int, items: [Item])
        /// `> …` lines: a note in a box.
        case note(String)
        /// A fenced code block (``` … ```), shown as it is.
        case code(String)
        /// A table: its header's cells, and its rows (each as many cells as the header).
        case table(header: [String], rows: [[String]])
        /// A picture on a line of its own: its file in Help/pictures, and the words shown under it.
        case picture(file: String, caption: String)
    }
    public struct Item: Sendable, Equatable {
        public let level: Int
        public let text: String
        public init(level: Int, text: String) { self.level = level; self.text = text }
    }

    /// The text's lines, whatever line ends it was written with.
    static func lines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
    }

    /// The page a link goes to: "keys.md", "./keys.md", "help:keys", "help://keys" → "keys" (anything after "#" is
    /// dropped). Nil for every other link.
    public static func topic(ofLink link: String) -> String? {
        var t = link
        if let hash = t.firstIndex(of: "#") { t = String(t[..<hash]) }
        if t.lowercased().hasPrefix("help:") {
            t = String(t.dropFirst(5))
            if t.hasPrefix("//") { t.removeFirst(2) }
            return HelpBook.isTopicId(t) ? t : nil
        }
        if t.hasPrefix("./") { t.removeFirst(2) }
        guard t.hasSuffix(".md") else { return nil }
        let id = String(t.dropLast(3))
        return HelpBook.isTopicId(id) ? id : nil
    }

    /// An http or https address (opened by the Mac, in the browser).
    public static func isWebAddress(_ link: String) -> Bool {
        let l = link.lowercased()
        return l.hasPrefix("http://") || l.hasPrefix("https://")
    }

    /// `[words](target)` and `![caption](target)`: the words may hold one level of brackets (a link in a caption).
    private static let linkPattern = #"(!?)\[((?:[^\[\]]|\[[^\[\]]*\])*)\]\(([^()\s]*)\)"#
    private static let linkRE = try! NSRegularExpression(pattern: linkPattern)
    private static let wholeLinkRE = try! NSRegularExpression(pattern: #"^\[((?:[^\[\]]|\[[^\[\]]*\])*)\]\(([^()\s]*)\)$"#)
    private static let wholePictureRE = try! NSRegularExpression(pattern: #"^!\[((?:[^\[\]]|\[[^\[\]]*\])*)\]\(([^()\s]*)\)$"#)
    private static let codeSpanRE = try! NSRegularExpression(pattern: "`[^`]*`")

    private static func groups(_ re: NSRegularExpression, _ s: String) -> [String]? {
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (1..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }

    /// A line (an item's words) that is exactly one link.
    static func wholeLink(_ s: String) -> (words: String, target: String)? {
        groups(wholeLinkRE, s).map { ($0[0], $0[1]) }
    }

    /// A line that is nothing but a picture: its caption and where it is.
    public static func picture(inLine line: String) -> (caption: String, target: String)? {
        groups(wholePictureRE, line.trimmingCharacters(in: .whitespaces)).map { ($0[0], $0[1]) }
    }

    /// Splits a page into blocks. Lines inside a fenced block are kept exactly; everything else is joined into
    /// paragraphs and list items (a line that is indented under an item continues it). A table is a line starting
    /// with "|" followed by a separator line (|---|---|), then every following line that starts with "|". A
    /// picture is a line that is nothing but `![caption](pictures/name.png)`.
    public static func blocks(_ text: String) -> [Block] {
        var out: [Block] = []
        var para: [String] = []
        var note: [String] = []
        var items: [(level: Int, text: String)] = []
        var listKind: (numbered: Bool, start: Int)?
        var code: [String]?
        var lastBlank = false

        func flushPara() { if !para.isEmpty { out.append(.paragraph(para.joined(separator: " "))); para = [] } }
        func flushNote() { if !note.isEmpty { out.append(.note(note.joined(separator: " "))); note = [] } }
        func flushList() {
            guard let k = listKind, !items.isEmpty else { listKind = nil; items = []; return }
            let its = items.map { Item(level: $0.level, text: $0.text) }
            out.append(k.numbered ? .numbered(start: k.start, items: its) : .bullets(its))
            listKind = nil; items = []
        }
        func flushAll() { flushPara(); flushNote(); flushList() }

        let all = lines(text)
        var i = 0
        while i < all.count {
            let raw = all[i]
            i += 1
            if var c = code {
                if raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") { out.append(.code(c.joined(separator: "\n"))); code = nil }
                else { c.append(raw); code = c }
                continue
            }
            let line = raw.trimmingCharacters(in: .whitespaces)
            let indent = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            if line.hasPrefix("```") { flushAll(); code = []; continue }
            if line.isEmpty { flushPara(); flushNote(); lastBlank = true; continue }
            defer { lastBlank = false }
            if let h = heading(line) { flushAll(); out.append(.heading(level: h.level, text: h.text)); continue }
            if let p = picture(inLine: line) {
                flushAll()
                out.append(.picture(file: HelpBook.pictureName(ofTarget: p.target) ?? p.target, caption: p.caption.trimmingCharacters(in: .whitespaces)))
                continue
            }
            if line.hasPrefix("|"), i < all.count, isSeparator(all[i]) {
                flushAll()
                let header = cells(line)
                i += 1
                var rows: [[String]] = []
                while i < all.count {
                    let row = all[i].trimmingCharacters(in: .whitespaces)
                    guard row.hasPrefix("|") else { break }
                    var c = cells(row)
                    if c.count < header.count { c += Array(repeating: "", count: header.count - c.count) }
                    rows.append(Array(c.prefix(header.count)))
                    i += 1
                }
                out.append(.table(header: header, rows: rows))
                continue
            }
            if line.hasPrefix(">") {
                flushPara(); flushList()
                note.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            let b = bullet(line), n = numbered(line)
            if b != nil || n != nil {
                flushPara(); flushNote()
                let itemText = b ?? n?.text ?? ""
                // indented under an item: a step inside it (drawn smaller, with a dash), whatever kind of list it is
                if indent >= 2, listKind != nil, !items.isEmpty { items.append((1, itemText)); continue }
                let isNumbered = b == nil
                if let k = listKind, k.numbered != isNumbered { flushList() }
                if listKind == nil { listKind = (isNumbered, n?.number ?? 1) }
                items.append((0, itemText))
                continue
            }
            // a line under a list item (indented, or straight after it) continues the item; after a blank line,
            // a line that is not indented starts a paragraph
            if listKind != nil, !items.isEmpty {
                if indent >= 2 || !lastBlank { items[items.count - 1].text += " " + line; continue }
                flushList()
            }
            if !note.isEmpty { note.append(line); continue }
            para.append(line)
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"))) }
        flushAll()
        return out
    }

    static func heading(_ line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...3).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard rest.first == " " else { return nil }
        return (hashes, rest.trimmingCharacters(in: .whitespaces))
    }
    static func bullet(_ line: String) -> String? {
        for m in ["- ", "* ", "• "] where line.hasPrefix(m) { return String(line.dropFirst(m.count)).trimmingCharacters(in: .whitespaces) }
        return nil
    }
    static func numbered(_ line: String) -> (number: Int, text: String)? {
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count <= 3, let n = Int(digits) else { return nil }
        let rest = line.dropFirst(digits.count)
        guard rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return (n, String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces))
    }

    /// The line under a table's header: bars, dashes, colons and spaces only, starting with a bar.
    static func isSeparator(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespaces)
        return s.hasPrefix("|") && s.contains("-") && s.unicodeScalars.allSatisfy { "|-: \t".unicodeScalars.contains($0) }
    }

    /// A table line's cells, trimmed: "\|" is a bar inside a cell; the bars at the two ends are not cells.
    static func cells(_ line: String) -> [String] {
        var s = Substring(line.trimmingCharacters(in: .whitespaces))
        if s.hasPrefix("|") { s = s.dropFirst() }
        var out: [String] = []
        var cell = ""
        var escaped = false
        for ch in s.unicodeScalars {
            if escaped {
                if ch != "|" { cell.unicodeScalars.append("\\") }
                cell.unicodeScalars.append(ch); escaped = false; continue
            }
            if ch == "\\" { escaped = true; continue }
            if ch == "|" { out.append(cell); cell = ""; continue }
            cell.unicodeScalars.append(ch)
        }
        if escaped { cell.unicodeScalars.append("\\") }
        // (after the closing bar there is nothing but spaces)
        if !cell.trimmingCharacters(in: .whitespaces).isEmpty || out.isEmpty { out.append(cell) }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The text without fenced code and `code` spans (a link written there is shown, not followed), line for line.
    private static func outsideCode(_ text: String) -> [String] {
        var inFence = false
        return lines(text).map { raw in
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inFence.toggle(); return "" }
            if inFence { return "" }
            return codeSpanRE.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: (raw as NSString).length), withTemplate: "")
        }
    }

    private static func targets(in text: String, pictures: Bool) -> [String] {
        outsideCode(text).flatMap { line -> [String] in
            let ns = line as NSString
            return linkRE.matches(in: line, range: NSRange(location: 0, length: ns.length)).compactMap { m in
                let bang = ns.substring(with: m.range(at: 1)) == "!"
                return bang == pictures ? ns.substring(with: m.range(at: 3)) : nil
            }
        }
    }

    /// Every link's target in the text, `[words](target)` (not pictures, and not links written inside code).
    public static func links(in text: String) -> [String] { targets(in: text, pictures: false) }

    /// Every picture's target in the text, `![caption](target)`.
    public static func pictures(in text: String) -> [String] { targets(in: text, pictures: true) }

    /// The lines (counted from 1) where a picture is written among other words, not on a line of its own.
    public static func picturesInsideLines(_ text: String) -> [Int] {
        outsideCode(text).enumerated().compactMap { n, line in
            let ns = line as NSString
            let hasPicture = linkRE.matches(in: line, range: NSRange(location: 0, length: ns.length)).contains { ns.substring(with: $0.range(at: 1)) == "!" }
            return hasPicture && picture(inLine: line) == nil ? n + 1 : nil
        }
    }

    /// The words of a page without its Markdown marks (for searching): a link's and a picture's words are kept,
    /// their addresses dropped; a table's cells are kept, its bars and separator lines dropped.
    public static func plainText(_ text: String) -> String {
        var s = lines(text).filter { !isSeparator($0) }.joined(separator: "\n")
        // (twice: a link inside a picture's caption)
        for _ in 0..<2 {
            s = linkRE.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "$2")
        }
        for mark in ["**", "__", "`", "#", "[", "]", ">", "*", "|", "_"] { s = s.replacingOccurrences(of: mark, with: mark == "_" || mark == "|" ? " " : "") }
        return s
    }
}
