// A web address as a person types it → the address a link keeps.
import Foundation

public enum Links {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// The web addresses in some text: where each one is, and the address a link to it keeps. Only what says it is
    /// a web address counts — it starts with http://, https:// or www. — so a file name ("notes.txt") or an
    /// e-mail address is never taken for one. A full stop or bracket after an address is not part of it.
    public static func webAddresses(in text: String) -> [(range: NSRange, address: String)] {
        guard let detector, !text.isEmpty else { return [] }
        let ns = text as NSString
        var out: [(range: NSRange, address: String)] = []
        for m in detector.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) {
            let shown = ns.substring(with: m.range), low = shown.lowercased()
            guard low.hasPrefix("http://") || low.hasPrefix("https://") || low.hasPrefix("www."),
                  let scheme = m.url?.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  let address = normalize(shown) ?? m.url?.absoluteString else { continue }
            out.append((m.range, address))
        }
        return out
    }

    /// The address when `text` is one web address and nothing else (spaces around it don't count).
    public static func loneWebAddress(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = webAddresses(in: t)
        guard found.count == 1, found[0].range == NSRange(location: 0, length: (t as NSString).length) else { return nil }
        return found[0].address
    }

    /// "example.com" → "https://example.com"; "localhost:3030/page" → "http://localhost:3030/page" (a host with a
    /// port, a bare machine name or a number address is almost always a plain-http server at home or at work);
    /// an address that already says how to open it (https://…, mailto:…) is kept. nil when it can't be an address.
    public static func normalize(_ raw: String) -> String? {
        let a = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, !a.contains(" "), !a.contains("\n") else { return nil }
        let lower = a.lowercased()
        if lower.range(of: #"^[a-z][a-z0-9+.\-]*://"#, options: .regularExpression) != nil {
            return URL(string: a) != nil && a.count > (a.range(of: "://")!.upperBound.utf16Offset(in: a)) ? a : nil
        }
        for scheme in ["mailto:", "tel:", "sms:", "facetime:"] where lower.hasPrefix(scheme) {
            return a.count > scheme.count && URL(string: a) != nil ? a : nil
        }
        // no scheme: the part before the first "/" is the host, maybe with a port
        let hostPart = a.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? a
        let pieces = hostPart.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard let host = pieces.first, !host.isEmpty, pieces.count <= 2 else { return nil }
        if pieces.count == 2, Int(pieces[1]) == nil { return nil }   // "word:word" is not a host and a port
        let isNumbers = host.allSatisfy { $0.isNumber || $0 == "." }
        let plain = pieces.count == 2 || !host.contains(".") || isNumbers || lower.hasPrefix("localhost")
        let full = (plain ? "http://" : "https://") + a
        return URL(string: full) != nil ? full : nil
    }
}
