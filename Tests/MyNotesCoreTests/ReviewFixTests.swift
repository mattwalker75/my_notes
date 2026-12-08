// One test per finding of the Dec 7 2026 review (core side).
import XCTest
@testable import MyNotesCore

final class ReviewFixTests: XCTestCase {
    /// 1 — a note file that is not UTF-8 is read as well as it can be and never written over by loading.
    func testANoteFileInAnotherEncodingIsNotReplacedByAnEmptyNote() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "T")
        let note = try s.store.createNote(title: "Kept", in: tab)
        let file = note.appendingPathComponent(Naming.noteFile)
        let text = "id: \"ABC-1\"\ntitle: \"Kept\"\ntags: []\nbody: |2-\n  He said \u{201C}hello\u{201D} \u{2014} caf\u{E9}\n  second line\n"
        for encoding in [String.Encoding.windowsCP1252, .utf16] {
            let bytes = try XCTUnwrap(text.data(using: encoding))
            XCTAssertNil(String(data: bytes, encoding: .utf8), "not UTF-8")
            try bytes.write(to: file)
            for _ in 0..<2 {
                let n = try XCTUnwrap(s.store.load().all.first { $0.kind == .note })
                XCTAssertEqual(n.id, "ABC-1"); XCTAssertEqual(n.title, "Kept")
                XCTAssertTrue(n.text.contains("second line")); XCTAssertTrue(n.text.contains("caf\u{E9}"), n.text)
            }
            XCTAssertEqual(try Data(contentsOf: file), bytes, "loading changed nothing")
            XCTAssertEqual(s.store.removeUnusedAttachments(of: note), [])
        }
        // bytes that are no text at all, and no id to be found: still not written over, and the id stays the same
        let junk = Data([0xFF, 0xFE, 0x00, 0xD8, 0x81, 0x8D, 0x90, 0x00, 0xC3, 0x28])
        try junk.write(to: file)
        let a = s.store.load().all.first { $0.kind == .note }, b = s.store.load().all.first { $0.kind == .note }
        XCTAssertNotNil(a); XCTAssertEqual(a?.id, b?.id); XCTAssertEqual(a?.title, "Kept")
        XCTAssertEqual(try Data(contentsOf: file), junk)
        // writing in it from the app keeps the file as it was found, byte for byte, as a version
        try s.store.saveNote(note, body: "typed in the app", showPictures: false, pictureWidth: 320, keepVersions: 5)
        let kept = try FileManager.default.contentsOfDirectory(atPath: note.appendingPathComponent(Naming.versions).path).filter { $0.hasSuffix("_as-found.yaml") }
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(try Data(contentsOf: note.appendingPathComponent(Naming.versions).appendingPathComponent(kept[0])), junk)
        XCTAssertEqual(try s.store.readNote(note).body, "typed in the app")
        XCTAssertNotNil(String(data: try Data(contentsOf: file), encoding: .utf8))
        // a damaged directory file loses only the title: nothing is written over it either
        let dir = try s.store.createDirectory(title: "Exact: Title", in: tab)
        try junk.write(to: dir.appendingPathComponent(Naming.directoryFile))
        XCTAssertEqual(s.store.load().tabs[0].children.last?.title, "Exact Title")
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(Naming.directoryFile)), junk)
    }

    /// 2 — paragraphs that start with an accent, a joiner or a variation selector neither end the note nor lose their markup.
    func testLinesStartingWithInvisibleOrCombiningCharactersSurvive() throws {
        let marks = ["\u{200D}", "\u{FE0F}", "\u{0301}", "\u{200C}", "\u{1F3FD}"]
        for m in marks {
            var y = YamlDoc(); y["body"] = .block("first\n\(m)second starts oddly\nthird\n    \(m)indented"); y["after"] = .string("still here")
            let back = YamlDoc.parse(y.text)
            XCTAssertEqual(back.string("body"), "first\n\(m)second starts oddly\nthird\n    \(m)indented", "mark U+\(String(m.unicodeScalars.first!.value, radix: 16))")
            XCTAssertEqual(back.string("after"), "still here")

            let doc = Doc(paras: [
                Para(runs: [Run("\(m)plain")]),
                Para(kind: .bullet, runs: [Run("\(m)bullet")]),
                Para(kind: .check(true), indent: 2, runs: [Run("\(m)done")]),
                Para(indent: 1, runs: [Run("\(m)in "), Run("\(m)bold\(m)", bold: true), Run("*\(m) [\(m) <\(m) \\\(m)")]),
                Para(align: .center, runs: [Run("\(m)x", link: "https://example.com/\(m)")]),
            ])
            XCTAssertEqual(Doc.parse(doc.markup), doc.tidied, doc.markup)
            let note = NoteFile(title: "t", body: doc.markup)
            XCTAssertEqual(NoteFile(yaml: YamlDoc.parse(note.yaml.text), fallbackTitle: "").doc, doc.tidied)
        }
    }

    /// 14 — text that only looks like an alignment mark, in any capitals, stays text.
    func testLooksLikeAnAlignmentMarkInAnyCase() {
        for text in ["{Center} not a mark", "{RIGHT} nor this", "{center}", "{Right}"] {
            let d = Doc(paras: [Para(runs: [Run(text)])])
            XCTAssertEqual(Doc.parse(d.markup), d, d.markup)
        }
        XCTAssertEqual(Doc.parse("{CENTER} shouted").paras[0].align, .center, "a mark typed by hand in capitals still works")
    }

    /// 8 — addresses as people type them.
    func testAddressesTypedWithoutTheirBeginning() {
        let cases: [(String, String?)] = [
            ("example.com", "https://example.com"), ("www.example.com/a?b=1#c", "https://www.example.com/a?b=1#c"),
            ("localhost:3030", "http://localhost:3030"), ("localhost", "http://localhost"), ("mac-mini:3030/page", "http://mac-mini:3030/page"),
            ("192.168.1.20", "http://192.168.1.20"), ("192.168.1.20:8210/x", "http://192.168.1.20:8210/x"), ("example.com:8443", "http://example.com:8443"),
            ("https://example.com", "https://example.com"), ("http://localhost:80", "http://localhost:80"), ("HTTPS://Example.com/A", "HTTPS://Example.com/A"),
            ("mailto:me@example.com", "mailto:me@example.com"), ("  example.com  ", "https://example.com"), ("mac-mini.tail1234.ts.net", "https://mac-mini.tail1234.ts.net"),
            ("", nil), ("two words", nil), ("word:word", nil), ("https://", nil), ("mailto:", nil), ("a:b:c", nil),
        ]
        for (typed, want) in cases { XCTAssertEqual(Links.normalize(typed), want, typed) }
    }

    /// 11 — a tab whose folder name starts with a hyphen backs up.
    func testATabWhoseNameStartsWithAHyphenBacksUp() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "-rf notes")
        XCTAssertEqual(tab.lastPathComponent, "-rf_notes_tab")
        let dir = try s.store.createDirectory(title: "-x", in: tab)
        try s.store.createNote(title: "-n", in: dir)
        for item in [tab, dir] {
            let zip = s.base.appendingPathComponent(UUID().uuidString + ".zip")
            try Backup.make(of: item, root: s.root, to: zip)
            XCTAssertEqual(try Backup.info(zip).notes, 1)
            let fresh = s.base.appendingPathComponent(UUID().uuidString)
            XCTAssertEqual(try Backup.restore(zip, into: fresh, mode: .whereItWas).notesRestored, 1)
            XCTAssertEqual(NotesStore(root: fresh).load().all.map(\.title), ["-rf notes", "-x", "-n"])
        }
    }

    /// 7 — what a folder is before it is used for notes; and a store told not to write leaves a foreign folder alone.
    func testAFolderOfOtherThingsIsRecognisedAndNotWrittenInto() throws {
        let s = try Scratch()
        XCTAssertEqual(NotesStore.kind(of: s.root), .missingOrEmpty)
        XCTAssertEqual(NotesStore.kind(of: s.base.appendingPathComponent("not there")), .missingOrEmpty)
        try s.store.createTab(title: "T")
        XCTAssertEqual(NotesStore.kind(of: s.root), .notes)
        try FileManager.default.removeItem(at: s.root.appendingPathComponent(Naming.rootFile))
        XCTAssertEqual(NotesStore.kind(of: s.root), .notes, "a tab folder with its settings file is enough")

        let other = s.base.appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at: other.appendingPathComponent("Taxes/2026"), withIntermediateDirectories: true)
        try "x".write(to: other.appendingPathComponent("letter.txt"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: other.appendingPathComponent(".hidden"), withIntermediateDirectories: true)
        XCTAssertEqual(NotesStore.kind(of: other), .somethingElse)
        let looking = NotesStore(root: other); looking.writesIDs = false
        XCTAssertEqual(looking.load().all.map(\.title), ["Taxes", "2026"])
        XCTAssertEqual(looking.load().all.map(\.id), looking.load().all.map(\.id), "ids stay the same though nothing is written")
        let files = FileManager.default.enumerator(at: other, includingPropertiesForKeys: nil)!.compactMap { ($0 as? URL)?.lastPathComponent }.sorted()
        XCTAssertEqual(files, [".hidden", "2026", "Taxes", "letter.txt"], "nothing was added")
    }

    /// 9 — folders inside one another, however the Mac spells the path.
    func testInsideOrNot() throws {
        let s = try Scratch()
        XCTAssertTrue(Paths.isInside(s.root.appendingPathComponent("Backups"), s.root))
        XCTAssertTrue(Paths.isInside(s.root, s.root))
        XCTAssertFalse(Paths.isInside(s.base.appendingPathComponent("Backups"), s.root))
        XCTAssertFalse(Paths.isInside(s.base.appendingPathComponent("Notes 2"), s.root), "a name that only starts the same is not inside")
        XCTAssertTrue(Paths.isInside(URL(fileURLWithPath: "/tmp/a/b/../c"), URL(fileURLWithPath: "/private/tmp/a")))
    }

    /// 5 — files the clipboard still points to are kept when unused ones are removed.
    func testUnusedFilesCanBeKeptByName() throws {
        let s = try Scratch()
        let note = try s.store.createNote(title: "n", in: try s.store.createTab(title: "T"))
        for name in ["a.png", "b.png", "c.png"] { _ = try s.store.attach(Data([1]), named: name, to: note) }
        try s.store.saveNote(note, body: "[a](attachments/a.png)", showPictures: false, pictureWidth: 320, keepVersions: 0)
        XCTAssertEqual(s.store.removeUnusedAttachments(of: note, keeping: ["B.PNG"]), ["c.png"])
        XCTAssertEqual(s.store.attachments(of: note), ["a.png", "b.png"])
    }

    /// 15 — a tab can be put after the last one.
    func testATabCanGoToTheEnd() throws {
        let s = try Scratch()
        let a = try s.store.createTab(title: "A"); try s.store.createTab(title: "B"); try s.store.createTab(title: "C")
        try s.store.moveTab(a, before: nil)
        XCTAssertEqual(s.store.load().tabs.map(\.title), ["B", "C", "A"])
    }
}
