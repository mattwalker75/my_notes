// A quick note: a thought typed in a small window from any app, saved as an ordinary note in one place chosen once
// (Settings › General). Nothing new on disk: it is a note like any other, made through the store, whose words are
// plain paragraphs. This file works out its name and words, and the tab it goes in.
import Foundation

public enum QuickNote {
    /// The tab quick notes go in unless another is chosen; made the first time it is needed.
    public static let tabTitle = "Quick Notes"
    /// A first line up to this many characters is the note's name; a longer one is cut here and ends in "…".
    public static let titleLimit = 60

    /// The note's name and words from what was typed (nil = nothing typed but spaces and empty lines). Empty
    /// lines before the first words don't count. A first line of `titleLimit` characters or fewer is the name and
    /// the lines after it are the words; a longer one gives its first `titleLimit` characters and "…" as the name,
    /// and then all of the text is the words, so nothing typed is lost.
    public static func split(_ text: String) -> (title: String, words: String)? {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }
        while let f = lines.first, blank(f) { lines.removeFirst() }
        while let l = lines.last, blank(l) { lines.removeLast() }
        guard let first = lines.first else { return nil }
        let line = first.trimmingCharacters(in: .whitespaces)
        if line.count <= titleLimit {
            var rest = Array(lines.dropFirst())
            while let f = rest.first, blank(f) { rest.removeFirst() }
            return (line, rest.joined(separator: "\n"))
        }
        let cut = String(line.prefix(titleLimit)).trimmingCharacters(in: .whitespaces) + "…"
        return (cut, lines.joined(separator: "\n"))
    }

    /// The words as a note's text: one plain paragraph per line, exactly as typed (a line such as "- milk" stays
    /// those words; it does not become a list).
    public static func doc(_ words: String) -> Doc {
        guard !words.isEmpty else { return Doc() }
        return Doc(paras: words.components(separatedBy: "\n").map { Para(runs: $0.isEmpty ? [] : [Run($0)]) })
    }

    /// `title`, or "title 2", "title 3"… when a note in that place already has it (capitals ignored, as for every name).
    public static func freeTitle(_ title: String, among taken: [String]) -> String {
        let keys = Set(taken.map(NotesStore.nameKey))
        var name = title, n = 2
        while keys.contains(NotesStore.nameKey(name)) { name = "\(title) \(n)"; n += 1 }
        return name
    }

    /// The tab quick notes go in: the chosen one (by its id) while it is there, else the tab named Quick Notes
    /// (nil when there is none yet: it is made when the first quick note is saved).
    public static func tab(chosen: String?, in library: Library) -> Node? {
        if let chosen, let t = library.tabs.first(where: { $0.id == chosen }) { return t }
        let key = NotesStore.nameKey(tabTitle)
        return library.tabs.first { NotesStore.nameKey($0.title) == key }
    }

    /// What the window says the note goes in: the tab's name, from what is already known (never the disk).
    public static func placeName(chosen: String?, in library: Library) -> String {
        tab(chosen: chosen, in: library)?.title ?? tabTitle
    }
}

extension NotesStore {
    /// Saves a quick note: in its tab (made when missing), under a name no other note there has, with the words
    /// written as any note's text is. Returns the note's folder, or nil when nothing was typed (nothing is made).
    /// The notes folder must be there: a quick note never makes it again behind the person's back.
    @discardableResult
    public func addQuickNote(_ text: String, toTab chosen: String?, showPictures: Bool) throws -> URL? {
        guard let (title, words) = QuickNote.split(text) else { return nil }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw StoreError.failed("Your notes folder is not where it was (\(root.path)), so the note was not saved. Open My Notes to look for it.")
        }
        var library = load()
        if QuickNote.tab(chosen: chosen, in: library) == nil {
            try createTab(title: QuickNote.tabTitle)
            library = load()
        }
        guard let tab = QuickNote.tab(chosen: chosen, in: library) else { throw StoreError.failed("The tab “\(QuickNote.tabTitle)” could not be made.") }
        let name = QuickNote.freeTitle(title, among: tab.children.filter { $0.kind == .note }.map(\.title))
        return try createNote(title: name, in: tab.url, body: QuickNote.doc(words).markup, showPictures: showPictures)
    }
}
