// A note's text as the app understands it (paragraphs of styled runs), and the plain way it is written in the note
// file: one line per paragraph, Markdown-style, so the file reads well in any text editor.
//
//   plain text                         a paragraph
//       indented text                  four spaces in = one level of indent
//   - a bullet                         "- " starts a bullet; indent it for a sub-bullet
//   - [ ] to do   /   - [x] done       a checkbox
//   {center} text   /   {right} text   a centred / right-aligned paragraph (left needs nothing)
//   **bold**  *italic*  <u>underline</u>
//   <font face="Georgia" size="18">…</font>      another typeface and / or size
//   [friendly name](https://example.com)         a link
//   [diagram.png](attachments/diagram.png)       a file kept in the note's attachments folder
//   \* \[ \< \\                                   a backslash keeps the next character as it is
import Foundation

/// A stretch of text with one style.
public struct Run: Equatable, Sendable {
    public var text: String
    public var bold = false
    public var italic = false
    public var underline = false
    /// The typeface's family name; nil = the app's standard one.
    public var face: String?
    /// The size in points; nil = the standard size.
    public var size: Double?
    /// Where a link goes: a web address, or `attachments/<file>` for a file of the note.
    public var link: String?

    public init(_ text: String, bold: Bool = false, italic: Bool = false, underline: Bool = false, face: String? = nil, size: Double? = nil, link: String? = nil) {
        self.text = text; self.bold = bold; self.italic = italic; self.underline = underline; self.face = face; self.size = size; self.link = link
    }

    func sameStyle(_ o: Run) -> Bool { bold == o.bold && italic == o.italic && underline == o.underline && face == o.face && size == o.size && link == o.link }
}

public enum ParaKind: Equatable, Sendable {
    case plain
    case bullet
    case check(Bool)
}

public enum ParaAlign: String, Equatable, Sendable, CaseIterable { case left, center, right }

/// One paragraph (one line of the note file).
public struct Para: Equatable, Sendable {
    public var kind: ParaKind
    /// 0 = at the margin; each level is one step in.
    public var indent: Int
    public var align: ParaAlign
    public var runs: [Run]
    public init(kind: ParaKind = .plain, indent: Int = 0, align: ParaAlign = .left, runs: [Run] = []) { self.kind = kind; self.indent = indent; self.align = align; self.runs = runs }
    public var text: String { runs.map(\.text).joined() }
}

/// A note's whole text.
public struct Doc: Equatable, Sendable {
    public static let attachmentsPrefix = "attachments/"
    public static let maxIndent = 8

    public var paras: [Para]
    public init(paras: [Para] = []) { self.paras = paras }

    /// The text alone, one paragraph per line (what search looks through).
    public var plainText: String { paras.map(\.text).joined(separator: "\n") }

    /// The names of the attached files this text refers to.
    public var attachmentNames: Set<String> {
        var out = Set<String>()
        for p in paras { for r in p.runs { if let n = Doc.attachmentName(r.link) { out.insert(n) } } }
        return out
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

    /// The same text with adjacent runs of one style joined and empty runs dropped.
    public var tidied: Doc {
        Doc(paras: paras.map { p in
            var runs: [Run] = []
            for r in p.runs where !r.text.isEmpty {
                if let last = runs.last, last.sameStyle(r), r.link == nil { runs[runs.count - 1].text += r.text } else { runs.append(r) }
            }
            return Para(kind: p.kind, indent: max(0, min(Doc.maxIndent, p.indent)), align: p.align, runs: runs)
        })
    }

    // MARK: writing

    public var markup: String {
        tidied.paras.map(Doc.line).joined(separator: "\n")
    }

    static func line(_ p: Para) -> String {
        var out = String(repeating: "    ", count: p.indent)
        if p.align != .left { out += "{\(p.align.rawValue)} " }
        switch p.kind {
        case .plain: break
        case .bullet: out += "- "
        case .check(let done): out += done ? "- [x] " : "- [ ] "
        }
        var body = ""
        var bold = false, italic = false, underline = false
        var face: String?, size: Double?
        func closeAll(_ r: Run?) {
            // closed in the reverse of the order they open in
            if italic && !(r?.italic ?? false) { body += "*"; italic = false }
            if bold && !(r?.bold ?? false) { body += "**"; bold = false }
            if underline && !(r?.underline ?? false) { body += "</u>"; underline = false }
            if (face != nil || size != nil) && (r?.face != face || r?.size != size) { body += "</font>"; face = nil; size = nil }
        }
        for r in p.runs {
            closeAll(r)
            if (r.face != nil || r.size != nil) && face == nil && size == nil {
                body += "<font"
                if let f = r.face { body += " face=\"\(f.replacingOccurrences(of: "\"", with: ""))\"" }
                if let s = r.size { body += " size=\"\(Doc.number(s))\"" }
                body += ">"; face = r.face; size = r.size
            }
            if r.underline && !underline { body += "<u>"; underline = true }
            if r.bold && !bold { body += "**"; bold = true }
            if r.italic && !italic { body += "*"; italic = true }
            if let link = r.link {
                body += "[" + Doc.escape(r.text, extra: "]") + "](" + link.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ")", with: "\\)") + ")"
            } else {
                body += Doc.escape(r.text, extra: "")
            }
        }
        closeAll(nil)
        // a plain paragraph must not read back as a bullet, as indent or as an alignment
        if p.kind == .plain {
            let u = Array(body.unicodeScalars), low = body.lowercased()
            if (u.count >= 2 && u[0] == "-" && u[1] == " ") || body == "-" { body = "\\" + body }
            if p.align == .left, low.hasPrefix("{center}") || low.hasPrefix("{right}") { body = "\\" + body }
            if let first = body.unicodeScalars.first, first == " " || first == "\t" { body = "\\" + body }
        }
        return out + body
    }

    static func number(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(d) }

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

    public static func parse(_ markup: String) -> Doc {
        let lines = markup.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        return Doc(paras: lines.map(parseLine)).tidied
    }

    static func parseLine(_ raw: String) -> Para {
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
        for a in [ParaAlign.center, .right] {
            let mark = "{\(a.rawValue)}"
            if starts(mark + " ") { align = a; chars = Array(chars.dropFirst(mark.unicodeScalars.count + 1)); break }
            if isAll(mark) { align = a; chars = []; break }
        }
        if starts("- [ ] ") || isAll("- [ ]") { kind = .check(false); chars = Array(chars.dropFirst(6)) }
        else if starts("- [x] ") || isAll("- [x]") { kind = .check(true); chars = Array(chars.dropFirst(6)) }
        else if starts("- ") { kind = .bullet; chars = Array(chars.dropFirst(2)) }
        else if isAll("-") { kind = .bullet; chars = [] }

        var runs: [Run] = []
        var cur = Run("")
        func flush() { if !cur.text.isEmpty { runs.append(cur) }; cur.text = "" }
        var k = 0
        while k < chars.count {
            let ch = chars[k]
            if ch == "\\", k + 1 < chars.count { cur.text.unicodeScalars.append(chars[k + 1]); k += 2; continue }
            if ch == "*" {
                flush()
                if k + 1 < chars.count, chars[k + 1] == "*" { cur.bold.toggle(); k += 2 } else { cur.italic.toggle(); k += 1 }
                continue
            }
            if ch == "<" {
                let tail = str(chars[k...])
                if tail.hasPrefix("<u>") { flush(); cur.underline = true; k += 3; continue }
                if tail.hasPrefix("</u>") { flush(); cur.underline = false; k += 4; continue }
                if tail.hasPrefix("</font>") { flush(); cur.face = nil; cur.size = nil; k += 7; continue }
                if tail.hasPrefix("<font"), let end = chars[k...].firstIndex(of: ">") {
                    let tag = str(chars[k..<end])
                    flush()
                    cur.face = Doc.attribute("face", in: tag)
                    cur.size = Doc.attribute("size", in: tag).flatMap(Double.init)
                    k = end + 1; continue
                }
            }
            if ch == "[", let link = Doc.readLink(chars, at: k) {
                flush()
                var r = cur; r.text = link.text; r.link = link.target
                if !r.text.isEmpty { runs.append(r) }
                k = link.next; continue
            }
            cur.text.unicodeScalars.append(ch); k += 1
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
