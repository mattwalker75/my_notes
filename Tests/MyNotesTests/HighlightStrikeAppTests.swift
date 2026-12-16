// The highlighter and strikethrough (format 3), and what headings, highlight and strikethrough look like in the
// rest of the app: on paper, in a note's own window, and from the Format menu's keys.
import XCTest
import AppKit
import SwiftUI
@testable import MyNotes
@testable import MyNotesCore

/// A menu item's action that runs a closure.
private final class Runs: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func go(_ sender: Any?) { run() }
}

@MainActor
final class HighlightStrikeAppTests: XCTestCase {
    private var windows: [NSWindow] = []
    private var base: URL?

    override func tearDown() async throws {
        windows.forEach { $0.close() }; windows = []
        if let base { try? FileManager.default.removeItem(at: base) }
    }

    private func editor(_ controller: EditorController, editable: Bool = true) throws -> NoteTextView {
        let scroll = NoteEditorView.makeScrollView(controller: controller, editable: editable)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = scroll
        windows.append(w)
        return try XCTUnwrap(scroll.documentView as? NoteTextView)
    }

    private func makeModel() throws -> AppModel {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-highlight-\(UUID().uuidString)")
        self.base = base
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        let model = AppModel(home: home)
        let trash = base.appendingPathComponent("Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        model.store.trash = { url in try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)) }
        model.confirm = { _, _, _ in true }
        return model
    }

    private func at(_ words: String, _ tv: NoteTextView) -> Int { (tv.string as NSString).range(of: words).location }

    /// The attributes that say how words look, character by character, for comparing two texts drawn from a note.
    private func looks(_ text: NSAttributedString) -> [String] {
        (0..<text.length).map { i in
            let a = text.attributes(at: i, effectiveRange: nil)
            let f = a[.font] as? NSFont
            let bg = (a[.backgroundColor] as? NSColor).map { $0 === RichText.highlightColor ? "dynamic" : (RichText.hex($0) ?? "?") } ?? "-"
            return "\(f?.familyName ?? "") \(f?.pointSize ?? 0) b\(f.map(RichText.isBold) ?? false) i\(f.map(RichText.isItalic) ?? false) h\(a[.noteHighlight] != nil) \(bg) s\(a[.strikethroughStyle] as? Int ?? 0) u\(a[.underlineStyle] as? Int ?? 0) H\(a[.noteHeading] as? Int ?? 0) P\(RichText.heading(of: a[.paragraphStyle] as? NSParagraphStyle))"
        }
    }

    // MARK: - What is drawn reads back as the same note

    func testHighlightAndStrikeReadBackExactlyInParagraphsCellsAndColumnsAtEveryScale() {
        let marked = [Run("plain "), Run("lit", highlight: true), Run(" and "), Run("gone", strike: true), Run(" both", italic: true, underline: true, highlight: true, strike: true),
                      Run(" big", highlight: true, face: "Georgia", size: 20), Run(" link", strike: true, link: "https://example.com")]
        let doc = Doc(paras: [
            Para(runs: marked), Para(kind: .heading(1), runs: marked), Para(kind: .bullet, runs: marked), Para(kind: .check(false), runs: [Run("box", strike: true)]),
            Para(kind: .table(NoteTable(widths: [180, 180], heights: [], rows: [[TableCell(paras: [Para(runs: marked)]), TableCell(paras: [Para(kind: .heading(2), runs: marked)], background: "#FBD5E5")]]))),
            Para(kind: .columns(SideBySide(widths: [220, 220], columns: [[Para(runs: marked)], [Para(kind: .number, runs: marked)]]))),
            Para(runs: [Run("end", highlight: true)]),
        ])
        for scale in [0.5, 0.9, 1.0, 1.5, 2.0] {
            let st = TextStandard(face: "", size: 15, scale: scale)
            let a = RichText.attributed(doc, standard: st)
            let back = RichText.doc(from: a, standard: st)
            XCTAssertEqual(back, doc.tidied, "scale \(scale)")
            // and drawn again from what was read, every character looks exactly the same
            XCTAssertEqual(looks(RichText.attributed(back, standard: st)), looks(a), "scale \(scale)")
        }
        let a = RichText.attributed(doc, standard: TextStandard())
        XCTAssertEqual(RichText.doc(from: a, standard: TextStandard()).markup, doc.markup)
        XCTAssertTrue(doc.markup.contains("==lit=="))
        XCTAssertTrue(doc.markup.contains("~~gone"))
        // in a coloured table cell (whose words are dark in both looks) the highlight is the light yellow; elsewhere
        // the one that follows the look
        var place = 0, seen = (coloured: 0, other: 0)
        while case let r = (a.string as NSString).range(of: "lit", range: NSRange(location: place, length: a.length - place)), r.location != NSNotFound {
            let style = a.attribute(.paragraphStyle, at: r.location, effectiveRange: nil) as? NSParagraphStyle
            let ground = a.attribute(.backgroundColor, at: r.location, effectiveRange: nil) as? NSColor
            if RichText.block(of: style)?.backgroundColor != nil { XCTAssertEqual(ground, RichText.highlightOnCell); seen.coloured += 1 }
            else { XCTAssertTrue(ground === RichText.highlightColor); seen.other += 1 }
            place = NSMaxRange(r)
        }
        XCTAssertEqual(seen.coloured, 1); XCTAssertEqual(seen.other, 6)
    }

    func testTheHighlightIsEasyToReadInTheLightAndTheDarkLook() throws {
        func resolved(_ c: NSColor, _ name: NSAppearance.Name) throws -> NSColor {
            var out: NSColor?
            try XCTUnwrap(NSAppearance(named: name)).performAsCurrentDrawingAppearance { out = c.usingColorSpace(.sRGB) }
            return try XCTUnwrap(out)
        }
        func luminance(_ c: NSColor) -> Double {
            func part(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * part(c.redComponent) + 0.7152 * part(c.greenComponent) + 0.0722 * part(c.blueComponent)
        }
        func contrast(_ a: NSColor, _ b: NSColor) -> Double { let x = luminance(a), y = luminance(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let ground = try resolved(RichText.highlightColor, name), words = try resolved(.labelColor, name)
            XCTAssertGreaterThan(contrast(ground, words), 4.5, "\(name.rawValue): the words keep their own colour and stay readable")
        }
        XCTAssertGreaterThan(contrast(try resolved(RichText.highlightColor, .aqua), try resolved(RichText.highlightColor, .darkAqua)), 2, "a light yellow in the light look, a deep one in the dark look")
        XCTAssertGreaterThan(contrast(RichText.highlightOnPaper, NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)), 4.5, "on paper: dark words on the light yellow")
    }

    // MARK: - The two commands

    func testHighlightAndStrikethroughAreOneStepForUndoAndLeaveMarkersAlone() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        let image = NSImage(size: NSSize(width: 40, height: 20))
        c.showPictures = true; c.pictureProvider = { _ in image }
        let doc = Doc(paras: [
            Para(kind: .bullet, runs: [Run("one")]), Para(kind: .number, runs: [Run("two")]), Para(kind: .check(false), runs: [Run("three")]), Para(kind: .rule),
            Para(kind: .heading(2), runs: [Run("four")]), Para(runs: [Run("five "), Run("pic.png", link: Doc.attachmentLink("pic.png")), Run(" six")]),
        ])
        c.load(doc)
        undo.removeAllActions()
        guard let ts = tv.textStorage else { return XCTFail("no text") }
        func notWords() -> [Int] {
            (0..<ts.length).filter { ts.attribute(.noteMarker, at: $0, effectiveRange: nil) != nil || ts.attribute(.attachment, at: $0, effectiveRange: nil) != nil || (tv.string as NSString).character(at: $0) == 10 }
        }
        func marked(_ key: NSAttributedString.Key) -> (Int) -> Bool { { i in ts.attribute(key, at: i, effectiveRange: nil) != nil } }

        for (key, toggle, flag) in [(NSAttributedString.Key.noteHighlight, c.toggleHighlight, \Run.highlight), (.strikethroughStyle, c.toggleStrikethrough, \Run.strike)] {
            tv.setSelectedRange(NSRange(location: at("one", tv), length: at(" six", tv) + 4 - at("one", tv)))
            let before = tv.attributedString()
            toggle()
            XCTAssertEqual(notWords().filter(marked(key)), [], "\(key.rawValue): no marker, line, picture or line break is marked")
            for word in ["one", "two", "three", "four", "five", "six"] { XCTAssertTrue(marked(key)(at(word, tv)), word) }
            var expected = doc
            for p in expected.paras.indices { for r in expected.paras[p].runs.indices where expected.paras[p].runs[r].link == nil { expected.paras[p].runs[r][keyPath: flag] = true } }
            XCTAssertEqual(c.currentDoc(), expected.tidied)
            XCTAssertTrue(key == .noteHighlight ? c.state.highlight : c.state.strike, "the bar shows it on")
            let after = tv.attributedString()
            undo.undo()
            XCTAssertTrue(tv.attributedString().isEqual(to: before), "one Undo gives back exactly the text before")
            XCTAssertEqual(c.currentDoc(), doc.tidied)
            undo.redo()
            XCTAssertTrue(tv.attributedString().isEqual(to: after), "Redo: exactly the text after")
            // off again for the same selection
            toggle()
            XCTAssertEqual((0..<ts.length).filter(marked(key)), [])
            XCTAssertEqual(c.currentDoc(), doc.tidied)
            XCTAssertFalse(key == .noteHighlight ? c.state.highlight : c.state.strike)
            undo.removeAllActions()
        }

        // with nothing selected: what is typed next
        tv.setSelectedRange(NSRange(location: ts.length, length: 0))
        c.toggleHighlight(); c.toggleStrikethrough()
        XCTAssertTrue(c.state.highlight && c.state.strike)
        tv.insertText("!", replacementRange: tv.selectedRange())
        XCTAssertEqual(c.currentDoc().paras.last?.runs.last, Run("!", highlight: true, strike: true))
        // and Return in a list leaves the new item's marker unmarked (what is typed after a new marker starts
        // plain, as it does after bold words)
        c.load(Doc(paras: [Para(kind: .bullet, runs: [Run("a", highlight: true, strike: true)])]))
        tv.setSelectedRange(NSRange(location: ts.length, length: 0))
        tv.insertNewline(nil)
        tv.insertText("b", replacementRange: tv.selectedRange())
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .bullet, runs: [Run("a", highlight: true, strike: true)]), Para(kind: .bullet, runs: [Run("b")])])
        let second = tv.paragraph(at: at("b", tv)).location
        XCTAssertNil(ts.attribute(.noteHighlight, at: second, effectiveRange: nil), "the bullet is not highlighted")
        XCTAssertNil(ts.attribute(.strikethroughStyle, at: second, effectiveRange: nil), "nor struck through")
    }

    // MARK: - On paper

    /// On paper the note's name used to be 22 points whatever the text's size, which is smaller than a Heading
    /// in text of 15 points (22.5): the name must stay the largest thing on the sheet.
    func testOnPaperTheNotesNameIsLargerThanAHeading() throws {
        for size in [11.0, 12, 13, 15, 18, 24] {
            let doc = Doc(paras: [Para(kind: .heading(1), runs: [Run("Spring")]), Para(runs: [Run("words")])])
            let view = NotePrinter.page(title: "Garden", place: "Home", doc: doc, face: "", size: size, pictureWidth: 320, pictures: nil, on: NotePrinter.paper())
            let ts = try XCTUnwrap(view.textStorage)
            let name = try XCTUnwrap(ts.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
            let heading = try XCTUnwrap(ts.attribute(.font, at: (ts.string as NSString).range(of: "Spring").location, effectiveRange: nil) as? NSFont)
            XCTAssertGreaterThanOrEqual(name.pointSize, 22, "never smaller than it was (text of \(size) points)")
            XCTAssertGreaterThanOrEqual(name.pointSize, heading.pointSize * 1.15, "the name stands above a Heading (text of \(size) points)")
            XCTAssertEqual(name.pointSize, NotePrinter.nameSize(textSize: size))
        }
        XCTAssertEqual(NotePrinter.nameSize(textSize: 12), 22, "small text: the name as it always was")
        XCTAssertEqual(NotePrinter.nameSize(textSize: 15), 27)
    }

    func testThePrintedPageShowsHeadingsHighlightAndStrikethrough() throws {
        let doc = Doc(paras: [Para(kind: .heading(1), runs: [Run("Spring")]), Para(kind: .heading(2), runs: [Run("Jobs")]),
                              Para(runs: [Run("the "), Run("last frost", highlight: true), Run(" and "), Run("old hose", strike: true)])])
        let view = NotePrinter.page(title: "Garden", place: "Home", doc: doc, face: "", size: 15, pictureWidth: 320, pictures: nil, on: NotePrinter.paper())
        let ts = try XCTUnwrap(view.textStorage)
        func at(_ w: String) -> Int { (ts.string as NSString).range(of: w).location }
        let heading = try XCTUnwrap(ts.attribute(.font, at: at("Spring"), effectiveRange: nil) as? NSFont)
        XCTAssertEqual(heading.pointSize, 22.5); XCTAssertTrue(RichText.isBold(heading))
        XCTAssertEqual((ts.attribute(.font, at: at("Jobs"), effectiveRange: nil) as? NSFont)?.pointSize, 18.75)
        XCTAssertEqual(ts.attribute(.backgroundColor, at: at("last frost"), effectiveRange: nil) as? NSColor, RichText.highlightOnPaper, "the light yellow on paper")
        XCTAssertNil(ts.attribute(.backgroundColor, at: at(" and"), effectiveRange: nil))
        XCTAssertEqual(ts.attribute(.strikethroughStyle, at: at("old hose"), effectiveRange: nil) as? Int, NSUnderlineStyle.single.rawValue)
        // and the PDF is made
        let pdf = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-headings-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: pdf) }
        XCTAssertTrue(NotePrinter.savePDF(view, on: NotePrinter.paper(), to: pdf))
        XCTAssertGreaterThan((try? Data(contentsOf: pdf))?.count ?? 0, 1000)
    }

    // MARK: - The same note in two places

    func testAHeadingMadeInOneWindowShowsInTheOther() throws {
        let m = try makeModel()
        let mainView = try editor(m.editor)
        m.createNote("Plan", in: try XCTUnwrap(m.currentTab).id)
        let id = try XCTUnwrap(m.openNoteID)
        let start = Doc(paras: [Para(runs: [Run("Spring")]), Para(runs: [Run("seeds")])])
        try m.store.saveNote(try XCTUnwrap(m.library.node(id)).url, body: start.markup, showPictures: false, pictureWidth: NoteFile.defaultPictureWidth, keepVersions: 5)
        m.reload(); m.closeNote(); m.open(id)
        XCTAssertEqual(m.editor.currentDoc(), start)
        let s = try XCTUnwrap(m.session(for: id))
        let own = try editor(s.editor, editable: false)
        s.setEditing(true)

        // a heading made in the note's own window
        own.setSelectedRange(NSRange(location: 1, length: 0))
        s.editor.setHeading(1)
        XCTAssertTrue(s.saveNow())
        let made = Doc(paras: [Para(kind: .heading(1), runs: [Run("Spring")]), Para(runs: [Run("seeds")])])
        XCTAssertEqual(m.editor.currentDoc(), made, "shown at once in the main window")
        XCTAssertEqual((mainView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize, 22.5)
        XCTAssertEqual(try m.store.readNote(try XCTUnwrap(m.library.node(id)).url).doc, made)
        XCTAssertTrue(try String(contentsOf: try XCTUnwrap(m.library.node(id)).url.appendingPathComponent("note.yaml"), encoding: .utf8).contains("## Spring"))

        // highlight and a Subheading in the main window → shown in its own
        mainView.setSelectedRange(NSRange(location: at("seeds", mainView), length: 5))
        m.editor.toggleHighlight()
        m.editor.setHeading(2)
        XCTAssertTrue(m.saveNow())
        let both = Doc(paras: [Para(kind: .heading(1), runs: [Run("Spring")]), Para(kind: .heading(2), runs: [Run("seeds", highlight: true)])])
        XCTAssertEqual(s.editor.currentDoc(), both)
        XCTAssertEqual(try m.store.readNote(try XCTUnwrap(m.library.node(id)).url).doc, both)
        s.setEditing(false)
    }

    // MARK: - The Format menu's keys

    /// The five new keys, pressed as the keyboard sends them (CGEvent → NSEvent) to a main menu made from the same
    /// list the app's Format menu is made from (the tests do not start the App, so its SwiftUI menus are not there).
    func testTheFiveNewKeysReachTheirCommands() throws {
        let m = try makeModel()
        let tv = try editor(m.editor)
        m.createNote("Keys", in: try XCTUnwrap(m.currentTab).id)
        m.editor.load(Doc(paras: [Para(runs: [Run("words")])]))
        XCTAssertEqual((StyleKeys.marks + StyleKeys.styles).map(\.title), ["Strikethrough", "Highlight", "Heading", "Subheading", "Ordinary Text"])

        let kept = NSApp.mainMenu
        defer { NSApp.mainMenu = kept }
        let main = NSMenu(title: "Main"), format = NSMenu(title: "Format")
        let top = main.addItem(withTitle: "Format", action: nil, keyEquivalent: ""); main.setSubmenu(format, for: top)
        var targets: [Runs] = []
        for item in StyleKeys.marks + StyleKeys.styles {
            let target = Runs { m.format(item.run) }
            targets.append(target)
            let mi = format.addItem(withTitle: item.title, action: #selector(Runs.go(_:)), keyEquivalent: String(item.key.character))
            mi.keyEquivalentModifierMask = item.flags
            mi.target = target
        }
        NSApp.mainMenu = main

        func press(_ key: CGKeyCode, _ flags: CGEventFlags) throws {
            let cg = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true))
            cg.flags = flags
            XCTAssertTrue(NSApp.mainMenu?.performKeyEquivalent(with: try XCTUnwrap(NSEvent(cgEvent: cg))) ?? false, "key \(key)")
        }
        tv.setSelectedRange(NSRange(location: 0, length: 5))
        try press(7, [.maskCommand, .maskShift])       // ⇧⌘X
        XCTAssertEqual(m.editor.currentDoc().paras[0].runs, [Run("words", strike: true)])
        try press(4, [.maskCommand, .maskShift])       // ⇧⌘H
        XCTAssertEqual(m.editor.currentDoc().paras[0].runs, [Run("words", highlight: true, strike: true)])
        try press(18, [.maskCommand, .maskAlternate])  // ⌥⌘1
        XCTAssertEqual(m.editor.currentDoc().paras[0].kind, .heading(1))
        try press(19, [.maskCommand, .maskAlternate])  // ⌥⌘2
        XCTAssertEqual(m.editor.currentDoc().paras[0].kind, .heading(2))
        try press(29, [.maskCommand, .maskAlternate])  // ⌥⌘0
        XCTAssertEqual(m.editor.currentDoc().paras[0].kind, .plain)
        // the same keys without Shift or Option are not these items
        let cg = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 18, keyDown: true)); cg.flags = .maskCommand
        XCTAssertFalse(NSApp.mainMenu?.performKeyEquivalent(with: try XCTUnwrap(NSEvent(cgEvent: cg))) ?? true)
        _ = targets
    }
}
