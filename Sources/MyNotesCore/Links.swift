// A web address as a person types it → the address a link keeps.
import Foundation

public enum Links {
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
