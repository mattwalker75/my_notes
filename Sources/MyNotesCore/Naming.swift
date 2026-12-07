// How a title becomes a folder name: spaces (and the characters a folder name can't hold: / : \\) become underscores, and an
// ending says what the folder is ("My work" → `My_work_tab`, "How I deploy" → `How_I_deploy_note`). The exact title
// is kept inside the folder's YAML file, so nothing is lost by this.
import Foundation

public enum Naming {
    public static let tabSuffix = "_tab"
    public static let noteSuffix = "_note"
    public static let noteFile = "note.yaml"
    public static let tabFile = "_tab.yaml"
    public static let directoryFile = "_directory.yaml"
    public static let rootFile = "_my_notes.yaml"
    public static let attachments = "attachments"
    public static let versions = "versions"

    /// A title as the main part of a folder or file name.
    public static func base(_ title: String) -> String {
        var s = ""
        for u in title.precomposedStringWithCanonicalMapping.unicodeScalars {
            if u == " " || u == "\t" || u == "\n" || u == "/" || u == ":" || u == "\\" { s.append("_") }
            else if u.value < 0x20 || u.value == 0x7F { continue }
            else { s.unicodeScalars.append(u) }
        }
        while s.contains("__") { s = s.replacingOccurrences(of: "__", with: "_") }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "_. "))
        if s.count > 80 { s = String(s.prefix(80)).trimmingCharacters(in: CharacterSet(charactersIn: "_. ")) }
        return s.isEmpty ? "Untitled" : s
    }

    /// A folder name's title when its YAML file is missing: the ending off, underscores back to spaces.
    public static func title(fromFolder name: String, suffix: String) -> String {
        var s = name
        if !suffix.isEmpty, s.hasSuffix(suffix), s.count > suffix.count { s = String(s.dropLast(suffix.count)) }
        return s.replacingOccurrences(of: "_", with: " ")
    }

    /// A name for `title` that nothing in `folder` has yet: `Plan_note`, then `Plan_2_note`, `Plan_3_note`…
    /// Compared without regard to case, as the Mac's disks do. `taken` adds names to stay clear of.
    public static func unique(_ title: String, suffix: String, in folder: URL, taken: Set<String> = []) -> String {
        let b = base(title)
        let existing = Set(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).map { $0.lowercased() })
            .union(taken.map { $0.lowercased() })
        var name = b + suffix, n = 2
        while existing.contains(name.lowercased()) { name = "\(b)_\(n)\(suffix)"; n += 1 }
        return name
    }

    /// A file name for an attached file that nothing in `folder` has yet (spaces become underscores, the extension stays).
    public static func uniqueFile(_ original: String, in folder: URL) -> String {
        let ext = (original as NSString).pathExtension
        let stem = base((original as NSString).deletingPathExtension)
        let existing = Set(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).map { $0.lowercased() })
        func make(_ n: Int) -> String { (n == 1 ? stem : "\(stem)_\(n)") + (ext.isEmpty ? "" : "." + ext) }
        var n = 1
        while existing.contains(make(n).lowercased()) { n += 1 }
        return make(n)
    }
}
