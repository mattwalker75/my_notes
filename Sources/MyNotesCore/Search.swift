// Search across every tab: each word typed must be found in the item's title, its tags, or (for a note) its text.
// A word that starts with "#" looks only at tags. Case and accents are ignored. Results say where the item is.
import Foundation

public struct SearchHit: Identifiable, Equatable, Sendable {
    public var id: String
    public var kind: NodeKind
    public var title: String
    /// "My work › project 1 › deployment information" — where the item is (the item itself left out).
    public var place: String
    /// A line of the note's text around the first word found there; empty when the match is in the title or tags.
    public var snippet: String
    /// The tags that matched.
    public var tags: [String]
    var rank: Int
}

public enum Search {
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    public static func words(_ query: String) -> [String] {
        query.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map { fold(String($0)) }.filter { !$0.isEmpty && $0 != "#" }
    }

    public static func run(_ query: String, in library: Library, limit: Int = 200) -> [SearchHit] {
        let words = words(query)
        guard !words.isEmpty else { return [] }
        var hits: [SearchHit] = []
        func visit(_ node: Node, place: [String]) {
            let title = fold(node.title), tags = node.tags.map(fold), text = node.kind == .note ? fold(node.text) : ""
            var matchedTags: [String] = [], inTitle = 0, inText = false, all = true
            for w in words {
                if w.hasPrefix("#") {
                    let t = String(w.dropFirst())
                    if let i = tags.firstIndex(where: { $0.contains(t) }) { matchedTags.append(node.tags[i]) } else { all = false; break }
                } else if title.contains(w) { inTitle += 1 }
                else if let i = tags.firstIndex(where: { $0.contains(w) }) { matchedTags.append(node.tags[i]) }
                else if text.contains(w) { inText = true }
                else { all = false; break }
            }
            if all {
                var seen = Set<String>()
                let rank = inTitle == words.count ? 0 : (inTitle > 0 ? 1 : (matchedTags.isEmpty ? 3 : 2))
                hits.append(SearchHit(id: node.id, kind: node.kind, title: node.title, place: place.joined(separator: " › "),
                                      snippet: inText ? snippet(node.text, words: words) : "",
                                      tags: matchedTags.filter { seen.insert($0).inserted }, rank: rank))
            }
            for c in node.children { visit(c, place: place + [node.title]) }
        }
        for t in library.tabs { visit(t, place: []) }
        // titles first, then tags, then text; within each, in the order the window shows them
        let ordered = hits.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element)
        return Array(ordered.prefix(limit))
    }

    /// The line of `text` that holds the first of `words`, shortened around it.
    static func snippet(_ text: String, words: [String]) -> String {
        for line in text.components(separatedBy: "\n") {
            let folded = fold(line)
            for w in words where !w.hasPrefix("#") {
                guard let r = folded.range(of: w) else { continue }
                let at = folded.distance(from: folded.startIndex, to: r.lowerBound)
                let chars = Array(line)
                // folding can change a line's length by a character or two; stay inside it
                let start = max(0, min(chars.count, at) - 40), end = min(chars.count, start + 140)
                var s = String(chars[start..<end]).trimmingCharacters(in: .whitespaces)
                if start > 0 { s = "…" + s }
                if end < chars.count { s += "…" }
                return s
            }
        }
        return ""
    }
}

/// A search option: every note with one colour code, or one tag, from every tab (the button beside the search box).
public enum SearchFilter: Equatable, Sendable {
    /// Notes marked with the colour code of that name (capitals ignored, as colour code names are).
    case colorCode(String)
    /// Notes with that tag (capitals and accents ignored).
    case tag(String)

    /// What two filters are compared by: the same colour code or tag, capitals (and for a tag, accents) ignored.
    public var key: String {
        switch self {
        case .colorCode(let name): return "colour:" + ColorCode.key(name)
        case .tag(let tag): return "tag:" + Tags.key(tag)
        }
    }

    public func holds(_ node: Node) -> Bool {
        guard node.kind == .note else { return false }
        switch self {
        case .colorCode(let name): return node.colorCode.map(ColorCode.key) == ColorCode.key(name)
        case .tag(let tag): return node.tags.contains { Tags.same($0, tag) }
        }
    }
}

extension Search {
    /// Every note the filter holds, from every tab, most recently changed first (notes never saved last, in the
    /// order the window shows them). Words typed narrow the list to the notes that also match them, the same way
    /// the search box does; a note found by its text then shows the line the words are in. Each hit shows all the
    /// note's tags.
    public static func run(_ query: String, filter: SearchFilter, in library: Library, limit: Int = 1000) -> [SearchHit] {
        let narrowed: [String: SearchHit]? = words(query).isEmpty ? nil
            : Dictionary(run(query, in: library, limit: Int.max).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var found: [(hit: SearchHit, modified: Date?)] = []
        func visit(_ node: Node, place: [String]) {
            if filter.holds(node) {
                if let narrowed {
                    if var hit = narrowed[node.id] { hit.tags = node.tags; found.append((hit, node.modified)) }
                } else {
                    found.append((SearchHit(id: node.id, kind: node.kind, title: node.title, place: place.joined(separator: " › "),
                                            snippet: "", tags: node.tags, rank: 0), node.modified))
                }
            }
            for c in node.children { visit(c, place: place + [node.title]) }
        }
        for t in library.tabs { visit(t, place: []) }
        let ordered = found.enumerated().sorted { a, b in
            switch (a.element.modified, b.element.modified) {
            case let (x?, y?) where x != y: return x > y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.offset < b.offset
            }
        }.map(\.element.hit)
        return Array(ordered.prefix(limit))
    }

    /// How many notes are marked with each colour code, by `ColorCode.key`: one look through the library in memory.
    public static func colorCodeCounts(_ library: Library) -> [String: Int] {
        var counts: [String: Int] = [:]
        for node in library.all where node.kind == .note { if let c = node.colorCode { counts[ColorCode.key(c), default: 0] += 1 } }
        return counts
    }
}
