// A note's text as the app understands it (paragraphs of styled runs), and the plain way it is written in the note
// file: one line per paragraph, Markdown-style, so the file reads well in any text editor.
//
//   plain text                         a paragraph
//       indented text                  four spaces in = one level of indent
//   - a bullet                         "- " starts a bullet; indent it for a sub-bullet
//   - [ ] to do   /   - [x] done       a checkbox
//   1. first   /   2. second           a numbered item (indent it for a numbered sub-item); the numbers are worked
//                                      out again from the order when the note is read. Only in a note file that
//                                      says `format: "2"`: before that, a line like this was ordinary words.
//   ## Steps   /   ### Details         a Heading / a Subheading: exactly two or three "#" and a space, where a list
//                                      mark would stand. Only in a note file that says `format: "3"`.
//   {center} text   /   {right} text   a centred / right-aligned paragraph (left needs nothing)
//   ---                                a line across the page
//   {table widths="200,120"}           a table: one line per row, cells between | marks; widths (and row heights)
//   | first cell | second cell |       in points; {bg=#FFEEAA} at the start of a cell colours it; <br> starts a new
//   | {bg=#FFEEAA} tinted | two<br>paragraphs |     paragraph inside a cell
//   {/table}
//   {side-by-side widths="220,220"}    things side by side: columns with no lines around them. After each {column}
//   {column}                           come that column's own lines — text, pictures, a table — and the last line
//   text, or a picture, or a table     is {/side-by-side}
//   {column}
//   more text
//   {/side-by-side}
//   **bold**  *italic*  <u>underline</u>
//   ==highlighted==  ~~struck through~~           only in a note file that says `format: "3"`; before that these
//                                                are the characters as typed
//   <font face="Georgia" size="18">…</font>      another typeface and / or size
//   [friendly name](https://example.com)         a link
//   [diagram.png](attachments/diagram.png)       a file kept in the note's attachments folder
//   [Rollback steps](note:6F2C…)                 a link to another note, by that note's id
//   \* \[ \< \\ \= \~ \#                         a backslash keeps the next character as it is. "=" and "~" get one
//                                                only where two of them would stand together; "#" only at the start
//                                                of a paragraph's words, before a space ("\## not a heading")
// The marks open in this order: font, u, ==, ~~, **, * and close in the reverse. A heading is never written bold
// (it is drawn bold because it is a heading). Text that uses none of format 3's marks is written exactly as before.
import Foundation

/// A stretch of text with one style.
public struct Run: Equatable, Sendable {
    public var text: String
    public var bold = false
    public var italic = false
    public var underline = false
    /// Marked with the highlighter (`==words==`, format 3).
    public var highlight = false
    /// With a line through it (`~~words~~`, format 3).
    public var strike = false
    /// The typeface's family name; nil = the app's standard one.
    public var face: String?
    /// The size in points; nil = the standard size.
    public var size: Double?
    /// Where a link goes: a web address, or `attachments/<file>` for a file of the note.
    public var link: String?

    public init(_ text: String, bold: Bool = false, italic: Bool = false, underline: Bool = false, highlight: Bool = false, strike: Bool = false,
                face: String? = nil, size: Double? = nil, link: String? = nil) {
        self.text = text; self.bold = bold; self.italic = italic; self.underline = underline; self.highlight = highlight; self.strike = strike
        self.face = face; self.size = size; self.link = link
    }

    func sameStyle(_ o: Run) -> Bool {
        bold == o.bold && italic == o.italic && underline == o.underline && highlight == o.highlight && strike == o.strike
            && face == o.face && size == o.size && link == o.link
    }
}

public indirect enum ParaKind: Equatable, Sendable {
    case plain
    case bullet
    case check(Bool)
    /// An item of a numbered list. Its number is not kept: it is its place in the list (`Doc.listNumbers`).
    case number
    /// A heading: level 1 = Heading (`## `), level 2 = Subheading (`### `). Only in format 3. A heading is not
    /// also a list item, and its words are never bold of their own (it is drawn bold).
    case heading(Int)
    /// A line across the page (no text of its own).
    case rule
    /// A table (the paragraph's own runs are not used).
    case table(NoteTable)
    /// Things side by side: columns with no lines around them, each holding its own paragraphs and tables.
    case columns(SideBySide)
}

/// Things side by side: one row of columns without borders. A column holds ordinary paragraphs, pictures, lines
/// across and tables — but not another side-by-side. Widths are in points.
public struct SideBySide: Equatable, Sendable {
    public static let defaultWidth = 220.0
    public static let maxColumns = 6

    public var widths: [Double]
    public var columns: [[Para]]

    public init(widths: [Double], columns: [[Para]]) { self.widths = widths; self.columns = columns }

    /// That many empty columns.
    public init(columns count: Int) {
        let c = max(1, min(SideBySide.maxColumns, count))
        widths = Array(repeating: SideBySide.defaultWidth, count: c)
        columns = Array(repeating: [Para()], count: c)
    }

    /// In good order: one width per column, sizes in range, every column with at least one paragraph, a paragraph
    /// after a table that ends a column, and no side-by-side inside a side-by-side.
    public var tidied: SideBySide {
        var cols = columns.isEmpty ? [[Para()]] : Array(columns.prefix(SideBySide.maxColumns))
        for i in cols.indices {
            let flat = cols[i].flatMap { p -> [Para] in
                if case .columns(let inner) = p.kind { return inner.columns.flatMap { $0 } }
                return [p]
            }
            let tidy = Doc(paras: flat).tidied.paras
            cols[i] = tidy.isEmpty ? [Para()] : tidy
        }
        var w = Array(widths.prefix(cols.count)) + Array(repeating: SideBySide.defaultWidth, count: max(0, cols.count - widths.count))
        w = w.map { min(max($0, NoteTable.widthRange.lowerBound), NoteTable.widthRange.upperBound) }
        return SideBySide(widths: w, columns: cols)
    }

    public mutating func insertColumn(at index: Int) {
        guard columns.count < SideBySide.maxColumns else { return }
        let i = max(0, min(columns.count, index))
        columns.insert([Para()], at: i); widths.insert(SideBySide.defaultWidth, at: min(i, widths.count))
    }
    public mutating func removeColumn(at index: Int) {
        guard columns.count > 1, columns.indices.contains(index) else { return }
        columns.remove(at: index); if widths.indices.contains(index) { widths.remove(at: index) }
    }
}

/// One cell of a table: one or more paragraphs, and an optional background colour ("#RRGGBB").
public struct TableCell: Equatable, Sendable {
    public var paras: [Para]
    public var background: String?
    public init(paras: [Para] = [Para()], background: String? = nil) { self.paras = paras; self.background = background }
    public var text: String { paras.map(\.text).joined(separator: "\n") }
}

/// A table: every row has one cell per column. Widths and heights are in points; a height of 0 means "as tall as
/// its text needs".
public struct NoteTable: Equatable, Sendable {
    public static let defaultWidth = 160.0
    public static let widthRange = 30.0...1200.0
    public static let heightRange = 0.0...1200.0
    public static let maxColumns = 20
    public static let maxRows = 200

    public var widths: [Double]
    public var heights: [Double]
    public var rows: [[TableCell]]

    public init(widths: [Double], heights: [Double] = [], rows: [[TableCell]]) { self.widths = widths; self.heights = heights; self.rows = rows }

    /// An empty table of that size.
    public init(rows: Int, columns: Int) {
        let c = max(1, min(NoteTable.maxColumns, columns)), r = max(1, min(NoteTable.maxRows, rows))
        widths = Array(repeating: NoteTable.defaultWidth, count: c)
        heights = Array(repeating: 0, count: r)
        self.rows = Array(repeating: Array(repeating: TableCell(), count: c), count: r)
    }

    public var columns: Int { widths.count }

    /// The same table in good order: at least one row and column, every row as wide as the table, sizes in range,
    /// cells holding ordinary paragraphs only.
    public var tidied: NoteTable {
        var w = widths.isEmpty ? Array(repeating: NoteTable.defaultWidth, count: max(1, rows.map(\.count).max() ?? 1)) : widths
        w = Array(w.prefix(NoteTable.maxColumns)).map { min(max($0, NoteTable.widthRange.lowerBound), NoteTable.widthRange.upperBound) }
        var r = rows.isEmpty ? [[]] : Array(rows.prefix(NoteTable.maxRows))
        for i in r.indices {
            r[i] = Array(r[i].prefix(w.count)) + Array(repeating: TableCell(), count: max(0, w.count - r[i].count))
            for j in r[i].indices {
                var paras = Doc(paras: r[i][j].paras.map { p -> Para in
                    switch p.kind {
                    case .table(let t): return Para(runs: [Run(t.rows.flatMap { $0 }.map(\.text).joined(separator: " "))])
                    case .columns(let c): return Para(runs: [Run(c.columns.flatMap { $0 }.map(\.text).joined(separator: " "))])
                    case .rule: return Para()
                    default: return p
                    }
                }).tidied.paras
                if paras.isEmpty { paras = [Para()] }
                r[i][j].paras = paras
                r[i][j].background = NoteTable.color(r[i][j].background)
            }
        }
        var h = Array(heights.prefix(r.count)) + Array(repeating: 0, count: max(0, r.count - heights.count))
        h = h.map { min(max($0, NoteTable.heightRange.lowerBound), NoteTable.heightRange.upperBound) }
        return NoteTable(widths: w, heights: h, rows: r)
    }

    /// "#RRGGBB" in capitals, or nil when it isn't a colour.
    public static func color(_ raw: String?) -> String? {
        guard var c = raw?.trimmingCharacters(in: .whitespaces).uppercased(), !c.isEmpty else { return nil }
        if !c.hasPrefix("#") { c = "#" + c }
        guard c.count == 7, c.dropFirst().allSatisfy({ $0.isHexDigit }) else { return nil }
        return c
    }

    // MARK: changing its shape

    public mutating func insertRow(at index: Int) {
        guard rows.count < NoteTable.maxRows else { return }
        let i = max(0, min(rows.count, index))
        rows.insert(Array(repeating: TableCell(), count: columns), at: i); heights.insert(0, at: min(i, heights.count))
    }
    public mutating func removeRow(at index: Int) {
        guard rows.count > 1, rows.indices.contains(index) else { return }
        rows.remove(at: index); if heights.indices.contains(index) { heights.remove(at: index) }
    }
    public mutating func insertColumn(at index: Int) {
        guard columns < NoteTable.maxColumns else { return }
        let i = max(0, min(columns, index))
        widths.insert(NoteTable.defaultWidth, at: i)
        for r in rows.indices { rows[r].insert(TableCell(), at: min(i, rows[r].count)) }
    }
    public mutating func removeColumn(at index: Int) {
        guard columns > 1, widths.indices.contains(index) else { return }
        widths.remove(at: index)
        for r in rows.indices where rows[r].indices.contains(index) { rows[r].remove(at: index) }
    }
    /// Makes the table that many rows and columns, adding empty ones at the end or removing from the end.
    public mutating func resize(rows wantRows: Int, columns wantColumns: Int) {
        let r = max(1, min(NoteTable.maxRows, wantRows)), c = max(1, min(NoteTable.maxColumns, wantColumns))
        while columns < c { insertColumn(at: columns) }
        while columns > c { removeColumn(at: columns - 1) }
        while rows.count < r { insertRow(at: rows.count) }
        while rows.count > r { removeRow(at: rows.count - 1) }
    }
}

public enum ParaAlign: String, Equatable, Sendable, CaseIterable { case left, center, right }

/// One heading of a note (`Doc.headings`): its level (1 = Heading, 2 = Subheading), its words, and which paragraph
/// of the text as it is shown it is (counted as `Doc.setCheck(textParagraph:)` counts).
public struct DocHeading: Equatable, Sendable {
    public var level: Int
    public var text: String
    public var paragraph: Int
    public init(level: Int, text: String, paragraph: Int) { self.level = level; self.text = text; self.paragraph = paragraph }
}

/// One paragraph (one line of the note file).
public struct Para: Equatable, Sendable {
    public var kind: ParaKind
    /// 0 = at the margin; each level is one step in.
    public var indent: Int
    public var align: ParaAlign
    public var runs: [Run]
    public init(kind: ParaKind = .plain, indent: Int = 0, align: ParaAlign = .left, runs: [Run] = []) { self.kind = kind; self.indent = indent; self.align = align; self.runs = runs }
    /// The paragraph's words (a table's: its cells, row by row).
    public var text: String {
        if case .table(let t) = kind { return t.rows.map { $0.map(\.text).joined(separator: "\t") }.joined(separator: "\n") }
        if case .columns(let c) = kind { return c.columns.map { $0.map(\.text).joined(separator: "\n") }.joined(separator: "\n") }
        return runs.map(\.text).joined()
    }

    /// Every run in this paragraph, a table's cells included.
    var allRuns: [Run] {
        if case .table(let t) = kind { return t.rows.flatMap { $0.flatMap { $0.paras.flatMap(\.allRuns) } } }
        if case .columns(let c) = kind { return c.columns.flatMap { $0.flatMap(\.allRuns) } }
        return runs
    }
}

/// A note's whole text.
public struct Doc: Equatable, Sendable {
    public static let attachmentsPrefix = "attachments/"
    public static let maxIndent = 8
    /// How a note's text is written. 1 = as first released; 2 (Dec 12 2026) = a line that starts "1. " is a numbered
    /// item; 3 (Dec 15 2026) = "## " / "### " start a Heading / Subheading, `==words==` are highlighted and
    /// `~~words~~` struck through. A note file says which it is in (`format:`; none = 1), so words typed like
    /// "2. Call the bank" or "## Steps" in a note from before stay exactly those words.
    public static let currentFormat = 3
    /// The levels a heading can have: 1 = Heading, 2 = Subheading.
    public static let headingLevels = 1...2

    /// The number each item of some paragraphs has, 0 for one that is not numbered. Counting starts at 1 and
    /// goes on down the list at one level; it starts again after anything at that level that is not a numbered
    /// item, and under each new parent. What is further in (sub-items, of any kind) does not interrupt it.
    public static func listNumbers(_ items: [(numbered: Bool, indent: Int)]) -> [Int] {
        var last: [Int: Int] = [:]   // level → the number last given there, in the list now running
        return items.map { item in
            for level in last.keys where level > item.indent { last[level] = nil }
            guard item.numbered else { last[item.indent] = nil; return 0 }
            last[item.indent, default: 0] += 1
            return last[item.indent] ?? 1
        }
    }

    static func numbers(of paras: [Para]) -> [Int] { listNumbers(paras.map { ($0.kind == .number, $0.indent) }) }

    public var paras: [Para]
    public init(paras: [Para] = []) { self.paras = paras }

    /// The text alone, one paragraph per line (what search looks through).
    public var plainText: String { paras.map(\.text).joined(separator: "\n") }

    /// Ticks or unticks the checkbox that is paragraph `number` of the text as it is shown — where each paragraph in
    /// a table cell counts as one, row by row — when that paragraph is a checkbox with those words. True when it was.
    public mutating func setCheck(textParagraph number: Int, done: Bool, words: String) -> Bool {
        var n = 0
        return Doc.setCheck(in: &paras, counting: &n, number: number, done: done, words: words) ?? false
    }

    /// Walks paragraphs in the order the text shows them: a table's cells row by row, columns one after another.
    /// nil = not reached yet.
    private static func setCheck(in paras: inout [Para], counting n: inout Int, number: Int, done: Bool, words: String) -> Bool? {
        for i in paras.indices {
            switch paras[i].kind {
            case .table(var t):
                for r in t.rows.indices { for c in t.rows[r].indices {
                    if let hit = setCheck(in: &t.rows[r][c].paras, counting: &n, number: number, done: done, words: words) { paras[i].kind = .table(t); return hit }
                } }
            case .columns(var cols):
                for c in cols.columns.indices {
                    if let hit = setCheck(in: &cols.columns[c], counting: &n, number: number, done: done, words: words) { paras[i].kind = .columns(cols); return hit }
                }
            default:
                if n == number {
                    guard case .check = paras[i].kind, paras[i].text == words else { return false }
                    paras[i].kind = .check(done); return true
                }
                n += 1
            }
        }
        return nil
    }

    /// The note's headings in the order the text shows them, with the number of their paragraph counted the way
    /// `setCheck(textParagraph:)` counts: each paragraph in a table cell counts as one, row by row, and the
    /// columns of things side by side one after another.
    public var headings: [DocHeading] {
        var out: [DocHeading] = []
        var n = 0
        func walk(_ paras: [Para]) {
            for p in paras {
                switch p.kind {
                case .table(let t): for row in t.rows { for cell in row { walk(cell.paras) } }
                case .columns(let c): for column in c.columns { walk(column) }
                case .heading(let level):
                    out.append(DocHeading(level: min(max(level, Doc.headingLevels.lowerBound), Doc.headingLevels.upperBound), text: p.text, paragraph: n))
                    n += 1
                default: n += 1
                }
            }
        }
        walk(paras)
        return out
    }

    /// The same text with tables and lines across the page turned into ordinary paragraphs (what can go inside a table cell).
    public var flattened: Doc {
        Doc(paras: paras.flatMap { p -> [Para] in
            switch p.kind {
            case .table(let t): return t.rows.flatMap { $0.flatMap(\.paras) }
            case .columns(let c): return Doc(paras: c.columns.flatMap { $0 }).flattened.paras
            case .rule: return []
            default: return [p]
            }
        })
    }

    /// The same text with things side by side turned into what their columns hold, one after another (tables kept):
    /// what can go inside a column.
    public var withoutColumns: Doc {
        Doc(paras: paras.flatMap { p -> [Para] in
            if case .columns(let c) = p.kind { return c.columns.flatMap { $0 } }
            return [p]
        })
    }

    /// The names of the attached files this text refers to.
    public var attachmentNames: Set<String> {
        var out = Set<String>()
        for p in paras { for r in p.allRuns { if let n = Doc.attachmentName(r.link) { out.insert(n) } } }
        return out
    }

    /// Takes every link to the attached file `name` out of the text, capitals ignored — wherever it is: in a
    /// paragraph, in a table's cell, in a column of things side by side (their words are not in the paragraph's
    /// own runs). True when there was one.
    @discardableResult
    public mutating func removeLinks(toFile name: String) -> Bool {
        Doc.removeLinks(toFile: name.lowercased(), in: &paras)
    }

    private static func removeLinks(toFile name: String, in paras: inout [Para]) -> Bool {
        var found = false
        for i in paras.indices {
            switch paras[i].kind {
            case .table(var t):
                var hit = false
                for r in t.rows.indices { for c in t.rows[r].indices where removeLinks(toFile: name, in: &t.rows[r][c].paras) { hit = true } }
                if hit { paras[i].kind = .table(t); found = true }
            case .columns(var cols):
                var hit = false
                for c in cols.columns.indices where removeLinks(toFile: name, in: &cols.columns[c]) { hit = true }
                if hit { paras[i].kind = .columns(cols); found = true }
            default:
                let before = paras[i].runs.count
                paras[i].runs.removeAll { attachmentName($0.link)?.lowercased() == name }
                if paras[i].runs.count != before { found = true }
            }
        }
        return found
    }

    /// `attachments/file.png` → `file.png`; nil for a web link.
    public static func attachmentName(_ link: String?) -> String? {
        guard let link, link.hasPrefix(attachmentsPrefix) else { return nil }
        let name = String(link.dropFirst(attachmentsPrefix.count))
        return name.isEmpty || name.contains("/") ? nil : (name.removingPercentEncoding ?? name)
    }

    /// The link text for an attached file.
    public static func attachmentLink(_ name: String) -> String {
        var allowed = CharacterSet.urlPathAllowed; allowed.remove(charactersIn: "()")
        return attachmentsPrefix + (name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name)
    }

    /// A link to another note is `note:` and that note's id — the id stays the same when the note is renamed or
    /// moved, so the link keeps working.
    public static let notePrefix = "note:"
    public static func noteLink(_ id: String) -> String { notePrefix + id }

    /// `note:6F2C…` → `6F2C…`; nil for any other link.
    public static func noteID(_ link: String?) -> String? {
        guard let link, link.hasPrefix(notePrefix) else { return nil }
        let id = String(link.dropFirst(notePrefix.count))
        return id.isEmpty ? nil : (id.removingPercentEncoding ?? id)
    }

    /// The ids of the notes this text links to.
    public var linkedNoteIDs: Set<String> {
        var out = Set<String>()
        for p in paras { for r in p.allRuns { if let id = Doc.noteID(r.link) { out.insert(id) } } }
        return out
    }

    /// The same text with adjacent runs of one style joined and empty runs dropped.
    public var tidied: Doc {
        var out = Doc(paras: paras.map { p in
            if case .table(let t) = p.kind { return Para(kind: .table(t.tidied)) }
            if case .columns(let c) = p.kind { return Para(kind: .columns(c.tidied)) }
            if p.kind == .rule { return Para(kind: .rule) }
            var kind = p.kind
            if case .heading(let level) = kind { kind = .heading(min(max(level, Doc.headingLevels.lowerBound), Doc.headingLevels.upperBound)) }
            var runs: [Run] = []
            for var r in p.runs where !r.text.isEmpty {
                // a heading is bold because it is a heading: bold of its own means nothing there
                if case .heading = kind { r.bold = false }
                if let last = runs.last, last.sameStyle(r), r.link == nil { runs[runs.count - 1].text += r.text } else { runs.append(r) }
            }
            return Para(kind: kind, indent: max(0, min(Doc.maxIndent, p.indent)), align: p.align, runs: runs)
        })
        // a table (or things side by side) is never the last thing: there is always a paragraph after it to click into
        switch out.paras.last?.kind {
        case .table?, .columns?: out.paras.append(Para())
        default: break
        }
        return out
    }

    // MARK: writing

    public var markup: String {
        Doc.lines(tidied.paras).joined(separator: "\n")
    }

    /// The lines some paragraphs are written as (a whole note, one column, or — joined another way — one cell):
    /// numbered items get their numbers here, from their order.
    static func lines(_ paras: [Para]) -> [String] {
        let numbers = numbers(of: paras)
        return paras.enumerated().flatMap { lines($0.element, number: numbers[$0.offset]) }
    }

    /// The lines a paragraph is written as: one, except for a table (a first line, one per row, a last line).
    static func lines(_ p: Para, number n: Int = 0) -> [String] {
        if case .columns(let c) = p.kind {
            var out = ["{side-by-side widths=\"" + c.widths.map(number).joined(separator: ",") + "\"}"]
            for column in c.columns { out.append("{column}"); out += lines(column) }
            return out + ["{/side-by-side}"]
        }
        guard case .table(let t) = p.kind else { return [line(p, number: n)] }
        var head = "{table widths=\"" + t.widths.map(number).joined(separator: ",") + "\""
        if t.heights.contains(where: { $0 > 0 }) { head += " heights=\"" + t.heights.map(number).joined(separator: ",") + "\"" }
        var out = [head + "}"]
        for row in t.rows {
            let cells = row.map { cell -> String in
                let numbers = numbers(of: cell.paras)
                let text = cell.paras.enumerated().map { line($0.element, inCell: true, number: numbers[$0.offset]) }.joined(separator: "<br>")
                return (cell.background.map { "{bg=\($0)} " } ?? "") + text
            }
            out.append("| " + cells.joined(separator: " | ") + " |")
        }
        return out + ["{/table}"]
    }

    static func line(_ p: Para, inCell: Bool = false, number n: Int = 0) -> String {
        if p.kind == .rule { return "---" }
        var out = String(repeating: "    ", count: p.indent)
        if p.align != .left { out += "{\(p.align.rawValue)} " }
        switch p.kind {
        case .plain, .rule, .table, .columns: break
        case .bullet: out += "- "
        case .check(let done): out += done ? "- [x] " : "- [ ] "
        case .number: out += "\(max(1, n)). "
        case .heading(let level): out += String(repeating: "#", count: min(max(level, Doc.headingLevels.lowerBound), Doc.headingLevels.upperBound) + 1) + " "
        }
        // inside a table cell the cell separator is escaped too
        let bar = inCell ? "|" : ""
        var marked: [Unicode.Scalar] = []
        // where the words have a "=" or "~": each gets a backslash only if it stands beside another of its kind (in
        // the words or a mark), which is known once the whole line is
        var loose: [Int] = []
        func add(_ s: String) { marked.append(contentsOf: s.unicodeScalars) }
        var bold = false, italic = false, underline = false, highlight = false, strike = false
        var face: String?, size: Double?
        func closeAll(_ r: Run?) {
            // closed in the reverse of the order they open in
            if italic && !(r?.italic ?? false) { add("*"); italic = false }
            if bold && !(r?.bold ?? false) { add("**"); bold = false }
            if strike && !(r?.strike ?? false) { add("~~"); strike = false }
            if highlight && !(r?.highlight ?? false) { add("=="); highlight = false }
            if underline && !(r?.underline ?? false) { add("</u>"); underline = false }
            if (face != nil || size != nil) && (r?.face != face || r?.size != size) { add("</font>"); face = nil; size = nil }
        }
        for r in p.runs {
            closeAll(r)
            if (r.face != nil || r.size != nil) && face == nil && size == nil {
                var tag = "<font"
                if let f = r.face { tag += " face=\"\(f.replacingOccurrences(of: "\"", with: ""))\"" }
                if let s = r.size { tag += " size=\"\(Doc.number(s))\"" }
                add(tag + ">"); face = r.face; size = r.size
            }
            if r.underline && !underline { add("<u>"); underline = true }
            if r.highlight && !highlight { add("=="); highlight = true }
            if r.strike && !strike { add("~~"); strike = true }
            if r.bold && !bold { add("**"); bold = true }
            if r.italic && !italic { add("*"); italic = true }
            if let link = r.link {
                var target = link.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ")", with: "\\)")
                if inCell { target = target.replacingOccurrences(of: "|", with: "\\|") }
                add("[" + Doc.escape(r.text, extra: "]" + bar) + "](" + target + ")")
            } else {
                for u in Doc.escape(r.text, extra: bar).unicodeScalars {
                    if u == "=" || u == "~" { loose.append(marked.count) }
                    marked.append(u)
                }
            }
        }
        closeAll(nil)
        var scalars = String.UnicodeScalarView()
        var next = 0
        for (i, u) in marked.enumerated() {
            if next < loose.count, loose[next] == i {
                next += 1
                if (i > 0 && marked[i - 1] == u) || (i + 1 < marked.count && marked[i + 1] == u) { scalars.append("\\") }
            }
            scalars.append(u)
        }
        var body = String(scalars)
        // a plain paragraph must not read back as a bullet, as indent, as a line across the page, or as one of the
        // marks in braces ({center}, {right}, {table…}, {/table}, {bg=…})
        if p.kind == .plain {
            let u = Array(body.unicodeScalars)
            // The reader takes every kind of blank off both ends of a line before it asks whether the line is one
            // across the page or the start of a table (a non-breaking space before, a tab after), so the same is
            // done here. One backslash at the very start is enough: the line then starts with neither "-" nor "{"
            // however many blanks come first, and the reader gives back the blank after the backslash as it is.
            let seen = body.trimmingCharacters(in: Doc.blanks)
            if (u.count >= 2 && u[0] == "-" && u[1] == " ") || body == "-" || seen == "---" || seen.unicodeScalars.first == "{"
                || u.first == " " || u.first == "\t" { body = "\\" + body }
            // …nor as a numbered item: "1. " at the start is written "1\. " (the usual Markdown way)
            if let mark = numberMark(u) {
                var v = String.UnicodeScalarView(); v.append(contentsOf: u[..<(mark.digits)]); v.append("\\"); v.append(contentsOf: u[mark.digits...])
                body = String(v)
            }
            // …nor as a heading: words that start with one or more "#" and then a space (or nothing) are written
            // "\## words", which is also what any Markdown reader takes for words
            var hashes = 0
            while hashes < u.count, u[hashes] == "#" { hashes += 1 }
            if hashes > 0, hashes == u.count || u[hashes] == " " { body = "\\" + body }
        }
        return out + body
    }

    /// A number as the note file has it: "18", not "18.0". (Only a number that fits is written as a whole one:
    /// making a whole number of one that is too large, or of infinity, stops the app.)
    static func number(_ d: Double) -> String { d.isFinite && abs(d) < 1e15 && d == d.rounded() ? String(Int(d)) : String(d) }

    /// The sizes a note's text can have, in points. A size outside it — only a file changed or damaged outside
    /// the app can hold one — is left out when the file is read: the text then has the standard size.
    static let sizeRange = 1.0...2000.0

    /// The mark of a numbered item at the start of a line's words: one to nine digits, a full stop, then a space
    /// or the end of the line ("12. " / "3."). How many digits, and how many characters the mark takes.
    static func numberMark(_ u: [Unicode.Scalar]) -> (digits: Int, length: Int)? {
        var d = 0
        while d < u.count, d < 10, u[d].value >= 0x30, u[d].value <= 0x39 { d += 1 }
        guard d >= 1, d <= 9, d < u.count, u[d] == "." else { return nil }
        if d + 1 == u.count { return (d, d + 1) }
        return u[d + 1] == " " ? (d, d + 2) : nil
    }

    /// Scalar by scalar, like the reader: "*" followed by an accent is one Character to Swift, but still a "*" in the file.
    static func escape(_ s: String, extra: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if u == "\n" { out.append(" "); continue }
            if u == "\\" || u == "*" || u == "[" || u == "<" || extra.unicodeScalars.contains(u) { out.append("\\") }
            out.append(u)
        }
        return String(out)
    }

    // MARK: reading

    /// - format: how the text was written (`NoteFile.format`). From 2 on, "1. " starts a numbered item; from 3 on,
    ///   "## " / "### " start a heading and "==" / "~~" mark highlighted / struck-through words.
    public static func parse(_ markup: String, format: Int = Doc.currentFormat) -> Doc {
        let lines = markup.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        return Doc(paras: parseLines(lines, format: format)).tidied
    }

    private static let blanks = CharacterSet.whitespaces

    /// The paragraphs some lines stand for (a whole note, or one column of things side by side).
    static func parseLines(_ lines: [String], format: Int = Doc.currentFormat) -> [Para] {
        var paras: [Para] = []
        var i = 0
        while i < lines.count {
            // Only a line whose first mark is "{" or "-" can be a table, things side by side or a line across the
            // page. Every other line goes straight to being read as a paragraph: that is nearly all of them, and
            // reading the text of every note is most of what loading a big notes folder costs (measured Dec 12 2026).
            let first = lines[i].unicodeScalars.first { !blanks.contains($0) }
            guard first == "{" || first == "-" else { paras.append(parseLine(lines[i], format: format)); i += 1; continue }
            let t = lines[i].trimmingCharacters(in: blanks)
            let low = t.lowercased()
            if low.hasPrefix("{side-by-side") && low.hasSuffix("}") && (low == "{side-by-side}" || low.hasPrefix("{side-by-side ")) {
                // things side by side: after each {column} line come that column's own lines, up to {/side-by-side}
                var columns: [[String]] = []
                i += 1
                while i < lines.count {
                    let l = lines[i].trimmingCharacters(in: .whitespaces).lowercased()
                    if l == "{/side-by-side}" { break }
                    if l == "{column}" { columns.append([]) }
                    else { if columns.isEmpty { columns.append([]) }; columns[columns.count - 1].append(lines[i]) }
                    i += 1
                }
                i += 1
                let widths = (attribute("widths", in: t) ?? "").split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                paras.append(Para(kind: .columns(SideBySide(widths: widths, columns: columns.map { parseLines($0, format: format) }))))
                continue
            }
            if low.hasPrefix("{table") && low.hasSuffix("}") && (low == "{table}" || low.hasPrefix("{table ")) {
                // a table: its rows are the lines up to {/table} (or the end, when that line is missing)
                var rowLines: [String] = []
                i += 1
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).lowercased() != "{/table}" { rowLines.append(lines[i]); i += 1 }
                i += 1
                paras.append(Para(kind: .table(parseTable(head: t, rows: rowLines, format: format))))
            } else if t == "---" {
                paras.append(Para(kind: .rule)); i += 1
            } else {
                paras.append(parseLine(lines[i], format: format)); i += 1
            }
        }
        return paras
    }

    static func parseTable(head: String, rows: [String], format: Int = Doc.currentFormat) -> NoteTable {
        func numbers(_ name: String) -> [Double] {
            (attribute(name, in: head) ?? "").split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        }
        var table = NoteTable(widths: numbers("widths"), heights: numbers("heights"), rows: [])
        for raw in rows {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            var pieces = split(Array(line.unicodeScalars), at: ["|"])
            // the marks at the two ends of the row are not cells
            if let f = pieces.first, f.allSatisfy({ $0 == " " }) { pieces.removeFirst() }
            if let l = pieces.last, l.allSatisfy({ $0 == " " }), !pieces.isEmpty { pieces.removeLast() }
            table.rows.append(pieces.map { parseCell($0, format: format) })
        }
        if table.widths.isEmpty { table.widths = Array(repeating: NoteTable.defaultWidth, count: max(1, table.rows.map(\.count).max() ?? 1)) }
        return table
    }

    static func parseCell(_ raw: [Unicode.Scalar], format: Int = Doc.currentFormat) -> TableCell {
        // exactly one space each side belongs to the | marks; any more is the cell's own (an indented paragraph)
        var u = raw
        if u.first == " " { u.removeFirst() }
        // (a last space with a backslash before it is the cell's own, kept by that backslash — unless the backslash
        // is itself one kept by another, as at the end of "C:\\Temp\\": an even number of them keeps nothing)
        if u.last == " " {
            var slashes = 0
            while slashes < u.count - 1, u[u.count - 2 - slashes] == "\\" { slashes += 1 }
            if slashes % 2 == 0 { u.removeLast() }
        }
        var cell = TableCell()
        var text = String(String.UnicodeScalarView(u))
        if text.lowercased().hasPrefix("{bg="), let end = text.firstIndex(of: "}") {
            cell.background = NoteTable.color(String(text[text.index(text.startIndex, offsetBy: 4)..<end]))
            text = String(text[text.index(after: end)...])
            if text.hasPrefix(" ") { text.removeFirst() }
        }
        cell.paras = split(Array(text.unicodeScalars), at: ["<", "b", "r", ">"]).map { parseLine(String(String.UnicodeScalarView($0)), format: format) }
        return cell
    }

    /// Splits at each place the scalars of `mark` appear, except where the first of them has a backslash before it.
    static func split(_ u: [Unicode.Scalar], at mark: [Unicode.Scalar]) -> [[Unicode.Scalar]] {
        var out: [[Unicode.Scalar]] = [[]]
        var k = 0
        while k < u.count {
            if u[k] == "\\", k + 1 < u.count { out[out.count - 1].append(u[k]); out[out.count - 1].append(u[k + 1]); k += 2; continue }
            if k + mark.count <= u.count, Array(u[k..<k + mark.count]) == mark { out.append([]); k += mark.count; continue }
            out[out.count - 1].append(u[k]); k += 1
        }
        return out
    }

    static func parseLine(_ raw: String, format: Int = Doc.currentFormat) -> Para {
        let numbered = format >= 2, marks3 = format >= 3
        // Unicode scalars, never Characters: Swift joins a space, "-" or "*" with a following accent, joiner or
        // variation selector into one Character, which would hide the markup (review, Dec 7 2026)
        var chars = Array(raw.unicodeScalars)
        func str(_ u: ArraySlice<Unicode.Scalar>) -> String { var v = String.UnicodeScalarView(); v.append(contentsOf: u); return String(v) }
        // indent: four spaces or one tab a level
        var spaces = 0, i = 0
        while i < chars.count, chars[i] == " " || chars[i] == "\t" { spaces += chars[i] == "\t" ? 4 : 1; i += 1 }
        let indent = min(Doc.maxIndent, spaces / 4)
        chars = Array(chars[i...])
        var kind = ParaKind.plain
        var align = ParaAlign.left
        func starts(_ s: String) -> Bool {
            let want = Array(s.unicodeScalars)
            return chars.count >= want.count && str(chars[0..<want.count]).lowercased() == s
        }
        func isAll(_ s: String) -> Bool { str(chars[...]).lowercased() == s }
        // (the marks are only looked for where one can be: after a "{", after a "-")
        if chars.first == "{" {
            for a in [ParaAlign.center, .right] {
                let mark = "{\(a.rawValue)}"
                if starts(mark + " ") { align = a; chars = Array(chars.dropFirst(mark.unicodeScalars.count + 1)); break }
                if isAll(mark) { align = a; chars = []; break }
            }
        }
        if chars.first == "-" {
            if starts("- [ ] ") || isAll("- [ ]") { kind = .check(false); chars = Array(chars.dropFirst(6)) }
            else if starts("- [x] ") || isAll("- [x]") { kind = .check(true); chars = Array(chars.dropFirst(6)) }
            else if starts("- ") { kind = .bullet; chars = Array(chars.dropFirst(2)) }
            else if isAll("-") { kind = .bullet; chars = [] }
        } else if numbered, let mark = numberMark(chars) {
            kind = .number; chars = Array(chars.dropFirst(mark.length))
        } else if marks3, chars.first == "#" {
            // a heading: exactly two or three "#", then a space or the end of the line
            var h = 0
            while h < chars.count, h < 4, chars[h] == "#" { h += 1 }
            if h == 2 || h == 3, h == chars.count || chars[h] == " " { kind = .heading(h - 1); chars = Array(chars.dropFirst(min(chars.count, h + 1))) }
        }

        var runs: [Run] = []
        var cur = Run("")
        // the words of the run being read, gathered here and made into its text once it ends
        var words = String.UnicodeScalarView()
        func flush() {
            if !words.isEmpty { cur.text = String(words); runs.append(cur); cur.text = ""; words = String.UnicodeScalarView() }
        }
        var k = 0
        while k < chars.count {
            let ch = chars[k]
            if ch == "\\", k + 1 < chars.count { words.append(chars[k + 1]); k += 2; continue }
            if ch == "*" {
                flush()
                if k + 1 < chars.count, chars[k + 1] == "*" { cur.bold.toggle(); k += 2 } else { cur.italic.toggle(); k += 1 }
                continue
            }
            if marks3, ch == "=" || ch == "~", k + 1 < chars.count, chars[k + 1] == ch {
                flush()
                if ch == "=" { cur.highlight.toggle() } else { cur.strike.toggle() }
                k += 2; continue
            }
            if ch == "<" {
                // (scalar by scalar: the ">" of a mark and an accent right after it are one Character to Swift,
                // so "</u>" + accent does not START WITH "</u>" as a String, and the mark was read as words)
                func here(_ mark: String) -> Bool {
                    let want = Array(mark.unicodeScalars)
                    return k + want.count <= chars.count && chars[k..<(k + want.count)].elementsEqual(want)
                }
                if here("<u>") { flush(); cur.underline = true; k += 3; continue }
                if here("</u>") { flush(); cur.underline = false; k += 4; continue }
                if here("</font>") { flush(); cur.face = nil; cur.size = nil; k += 7; continue }
                if here("<font"), let end = chars[k...].firstIndex(of: ">") {
                    let tag = str(chars[k..<end])
                    flush()
                    cur.face = Doc.attribute("face", in: tag)
                    cur.size = Doc.attribute("size", in: tag).flatMap(Double.init).flatMap { Doc.sizeRange.contains($0) ? $0 : nil }
                    k = end + 1; continue
                }
            }
            if ch == "[", let link = Doc.readLink(chars, at: k) {
                flush()
                var r = cur; r.text = link.text; r.link = link.target
                if !r.text.isEmpty { runs.append(r) }
                k = link.next; continue
            }
            words.append(ch); k += 1
        }
        flush()
        return Para(kind: kind, indent: indent, align: align, runs: runs)
    }

    /// `[text](target)` starting at `at`; nil when it isn't one.
    static func readLink(_ chars: [Unicode.Scalar], at: Int) -> (text: String, target: String, next: Int)? {
        var text = String.UnicodeScalarView(), k = at + 1
        while k < chars.count, chars[k] != "]" {
            if chars[k] == "\\", k + 1 < chars.count { text.append(chars[k + 1]); k += 2 } else { text.append(chars[k]); k += 1 }
        }
        guard k + 1 < chars.count, chars[k] == "]", chars[k + 1] == "(" else { return nil }
        var target = String.UnicodeScalarView(); k += 2
        while k < chars.count, chars[k] != ")" {
            if chars[k] == "\\", k + 1 < chars.count { target.append(chars[k + 1]); k += 2 } else { target.append(chars[k]); k += 1 }
        }
        guard k < chars.count, !target.isEmpty else { return nil }
        return (String(text), String(target), k + 1)
    }

    static func attribute(_ name: String, in tag: String) -> String? {
        guard let r = tag.range(of: name + "=\"") else { return nil }
        let tail = tag[r.upperBound...]
        guard let end = tail.firstIndex(of: "\"") else { return nil }
        let v = String(tail[..<end])
        return v.isEmpty ? nil : v
    }
}
