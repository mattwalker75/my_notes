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
