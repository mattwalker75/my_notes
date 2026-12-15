// The small part of YAML the note files use, written and read without any library: one flat list of `key: value`
// lines where a value is a quoted string, a list of strings, or a block of text (`key: |2-` followed by the text,
// each line two spaces in; `key: |2+` when the text ends with empty lines). Everything this writes is valid YAML
// that any YAML tool or text editor can open; the reader also accepts the plain forms a person would type by hand
// (unquoted values, `[a, b]` lists, comments).
import Foundation

public enum YamlValue: Equatable, Sendable {
    case string(String)
    case list([String])
    /// Text of several lines, kept exactly (empty lines at its end included).
    case block(String)
}

/// The keys and values of one file, in order.
public struct YamlDoc: Equatable, Sendable {
    public var entries: [(key: String, value: YamlValue)] = []
    public init() {}

    public static func == (a: YamlDoc, b: YamlDoc) -> Bool {
        a.entries.count == b.entries.count && zip(a.entries, b.entries).allSatisfy { $0.key == $1.key && $0.value == $1.value }
    }

    public subscript(key: String) -> YamlValue? {
        get { entries.first { $0.key == key }?.value }
        set {
            if let i = entries.firstIndex(where: { $0.key == key }) {
                if let newValue { entries[i].value = newValue } else { entries.remove(at: i) }
            } else if let newValue { entries.append((key, newValue)) }
        }
    }

    /// The value as one string (a block's text, a string; nil for a list or a missing key).
    public func string(_ key: String) -> String? {
        switch self[key] {
        case .string(let s): return s
        case .block(let s): return s
        default: return nil
        }
    }

    /// The value as a list (a single string counts as a list of one; an empty string as none).
    public func list(_ key: String) -> [String] {
        switch self[key] {
        case .list(let l): return l
        case .string(let s): return s.isEmpty ? [] : [s]
        default: return []
        }
    }

    // MARK: writing

    /// The file's text.
    public var text: String {
        var out = ""
        for (key, value) in entries {
            switch value {
            case .string(let s): out += "\(key): \(Yaml.quote(s))\n"
            case .list(let items):
                if items.isEmpty { out += "\(key): []\n" } else {
                    out += "\(key):\n"
                    for i in items { out += "  - \(Yaml.quote(i))\n" }
                }
            case .block(let s):
                let clean = Yaml.cleanBlock(s)
                if clean.isEmpty { out += "\(key): \"\"\n"; continue }
                // "2" = the text is exactly two spaces in (so a first line that starts with spaces is kept);
                // "-" = no newline after the last line. A text that ends with empty lines (Return left at the end
                // of a note) keeps them with "+": the line break after the last line written is the first of
                // them, so one fewer empty line follows (that is how any YAML tool reads it, and this reader too).
                var lines = clean.components(separatedBy: "\n")
                let keep = lines.last == ""
                if keep { lines.removeLast() }
                out += keep ? "\(key): |2+\n" : "\(key): |2-\n"
                for line in lines { out += line.isEmpty ? "\n" : "  \(line)\n" }
            }
        }
        return out
    }

    // MARK: reading

    public static func parse(_ text: String) -> YamlDoc {
        var doc = YamlDoc()
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i]; i += 1
            // looked at byte by byte: a space followed by an accent or joiner is ONE character to Swift, and counting
            // characters made such a line look less indented than it is (a note was cut short there; review, Dec 7 2026)
            if line.isEmpty || line.hasPrefix("#") || Yaml.leadingSpaces(line) > 0 || line.utf8.first == 0x09 || line.hasPrefix("---") { continue }
            guard let colon = Yaml.keyEnd(line) else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let rest = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if key.isEmpty { continue }
            if rest.hasPrefix("|") || rest.hasPrefix(">") {
                // a block: the indentation is given ("|2") or is that of the first line with text
                var indent = rest.dropFirst().compactMap { $0.wholeNumberValue }.first ?? 0
                let keep = rest.contains("+")
                var block: [String] = []
                while i < lines.count {
                    let l = lines[i]
                    let lead = Yaml.leadingSpaces(l)
                    if l.utf8.allSatisfy({ $0 == 0x20 || $0 == 0x09 }) { block.append(""); i += 1; continue }
                    if indent == 0 { indent = lead }
                    if lead < indent || indent == 0 { break }
                    block.append(String(decoding: l.utf8.dropFirst(indent), as: UTF8.self)); i += 1
                }
                if !keep { while block.last == "" { block.removeLast() } }
                var text = block.joined(separator: "\n")
                // kept: every line ends with its line break. At the end of the file the empty piece after the file's
                // last line break already stands for the last one; when another key follows, it is added here.
                if keep && !block.isEmpty && i < lines.count { text += "\n" }
                doc.entries.append((key, .block(text)))
            } else if rest.isEmpty {
                var items: [String] = []
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix("- ") || t == "-" { items.append(Yaml.scalar(String(t.dropFirst(1)))); i += 1 }
                    else if t.isEmpty { i += 1 }
                    else { break }
                }
                doc.entries.append((key, items.isEmpty ? .string("") : .list(items)))
            } else if rest.hasPrefix("[") && rest.hasSuffix("]") {
                let inner = String(rest.dropFirst().dropLast())
                doc.entries.append((key, .list(Yaml.splitInline(inner).map(Yaml.scalar).filter { !$0.isEmpty })))
            } else {
                doc.entries.append((key, .string(Yaml.scalar(rest))))
            }
        }
        return doc
    }
}

enum Yaml {
    /// How many plain spaces a line starts with (bytes, so a space is a space whatever follows it).
    static func leadingSpaces(_ line: String) -> Int { line.utf8.prefix { $0 == 0x20 }.count }

    /// `"…"` with the few escapes a double-quoted YAML string needs.
    static func quote(_ s: String) -> String {
        var out = "\""
        for ch in s.unicodeScalars {
            switch ch {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            case "\r": out += "\\r"
            default:
                if ch.value < 0x20 || ch.value == 0x7F { out += String(format: "\\x%02X", ch.value) } else { out.unicodeScalars.append(ch) }
            }
        }
        return out + "\""
    }

    /// A block's text as it can be written: no control characters except tab, and a line of only spaces is an empty
    /// line. Empty lines at the end are kept: they are part of the note (Matt, Dec 15 2026).
    static func cleanBlock(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        t.unicodeScalars.removeAll { ($0.value < 0x20 && $0 != "\n" && $0 != "\t") || $0.value == 0x7F || $0.value == 0x85 || $0.value == 0x2028 || $0.value == 0x2029 }
        let lines = t.components(separatedBy: "\n").map { line -> String in
            // a line of only spaces would read back as an empty line anyway
            line.utf8.allSatisfy { $0 == 0x20 } ? "" : line
        }
        return lines.joined(separator: "\n")
    }

    /// Where a line's key ends (the first ": " or a colon at the end), nil when the line has no key.
    static func keyEnd(_ line: String) -> String.Index? {
        var i = line.startIndex
        while i < line.endIndex {
            if line[i] == ":" {
                let next = line.index(after: i)
                if next == line.endIndex || line[next] == " " { return i }
            }
            i = line.index(after: i)
        }
        return nil
    }

    /// One value as written: quoted either way, or plain.
    static func scalar(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.count >= 2, s.hasPrefix("\""), s.hasSuffix("\"") {
            var out = ""; var esc = false
            let inner = s.dropFirst().dropLast()
            var it = inner.makeIterator()
            while let ch = it.next() {
                if esc {
                    switch ch {
                    case "n": out.append("\n")
                    case "t": out.append("\t")
                    case "r": out.append("\r")
                    case "x":
                        let hex = String([it.next(), it.next()].compactMap { $0 })
                        if let v = UInt32(hex, radix: 16), let u = Unicode.Scalar(v) { out.unicodeScalars.append(u) }
                    default: out.append(ch)
                    }
                    esc = false
                } else if ch == "\\" { esc = true } else { out.append(ch) }
            }
            return out
        }
        if s.count >= 2, s.hasPrefix("'"), s.hasSuffix("'") {
            return s.dropFirst().dropLast().replacingOccurrences(of: "''", with: "'")
        }
        // a plain value: a trailing comment is not part of it
        if let hash = s.range(of: " #") { return String(s[..<hash.lowerBound]).trimmingCharacters(in: .whitespaces) }
        return s
    }

    /// Splits `a, "b, c", d` at the commas outside quotes.
    static func splitInline(_ s: String) -> [String] {
        var parts: [String] = []; var cur = ""; var quote: Character?
        for ch in s {
            if let q = quote { cur.append(ch); if ch == q { quote = nil } }
            else if ch == "\"" || ch == "'" { quote = ch; cur.append(ch) }
            else if ch == "," { parts.append(cur); cur = "" }
            else { cur.append(ch) }
        }
        if !cur.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(cur) }
        return parts
    }
}
