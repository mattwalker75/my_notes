// What the Dec 13 2026 review found in the way the editor puts a note's whole text in again (pictures switched on or
// off, the note drawn larger or smaller, another standard typeface) and in Find inside a note. One test per finding.
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class ReviewDec13EditorAppTests: XCTestCase {
    private var base: URL!
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { $0.close() }; windows = []
        if let base { try? FileManager.default.removeItem(at: base) }
    }

    /// The editor as the app makes it (its scroll view included), in a window, so there is Undo and a find bar.
    private func editor(_ controller: EditorController, height: CGFloat = 300) throws -> (NoteTextView, NSScrollView, NSWindow) {
        let scroll = NoteEditorView.makeScrollView(controller: controller)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: height), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = scroll
        scroll.frame = NSRect(x: 0, y: 0, width: 600, height: height)
        scroll.layoutSubtreeIfNeeded()
        windows.append(w)
        return (try XCTUnwrap(scroll.documentView as? NoteTextView), scroll, w)
    }

    private func picture(height: CGFloat = 80) -> NSImage {
        let image = NSImage(size: NSSize(width: 320, height: height))
        image.lockFocus(); NSColor.systemTeal.setFill(); NSRect(x: 0, y: 0, width: 320, height: height).fill(); image.unlockFocus()
        return image
    }

    /// An editor whose attached file "photo.png" is a picture, showing pictures or their links.
    private func pictureEditor(showing: Bool) throws -> (EditorController, NoteTextView) {
        let c = EditorController()
        let image = picture()
        c.pictureProvider = { $0 == "photo.png" ? image : nil }
        c.showPictures = showing
        let (tv, _, _) = try editor(c)
        return (c, tv)
    }

    private let photo = Para(runs: [Run("photo.png", link: Doc.attachmentLink("photo.png"))])
    private func words(_ lines: String...) -> [Para] { lines.map { Para(runs: [Run($0)]) } }

    private func type(_ text: String, at place: Int, in tv: NoteTextView) {
        tv.setSelectedRange(NSRange(location: place, length: 0))
        tv.insertText(text, replacementRange: tv.selectedRange())
    }

    // MARK: - Undo after pictures were switched on or off

    /// Found: a shown picture is one character and the same picture as a link is its whole name, so switching
    /// pictures moves every character after a picture — but the steps Undo had kept still named the old places.
    /// The next Undo took away other characters (".pn" out of the picture's name) and left what was typed.
    func testUndoAfterPicturesAreSwitchedDoesNotChangeOtherWords() throws {
        // pictures shown, something typed, pictures become links
        var (c, tv) = try pictureEditor(showing: true)
        c.load(Doc(paras: [photo] + words("abc")))
        XCTAssertEqual(tv.string, "\u{FFFC}\nabc")
        type("XYZ", at: 5, in: tv)
        c.showPictures = false
        c.redraw()
        XCTAssertEqual(tv.string, "photo.png\nabcXYZ")
        tv.undoManager?.undo()
        XCTAssertEqual(tv.string, "photo.png\nabcXYZ", "Undo no longer knows where the typed words are, so it does nothing")
        XCTAssertEqual(c.currentDoc(), Doc(paras: [photo] + words("abcXYZ")))
        XCTAssertTrue(c.dirty, "what was typed is still to be saved")

        // the other way: links, something typed, links become pictures (the text gets shorter)
        (c, tv) = try pictureEditor(showing: false)
        c.load(Doc(paras: [photo] + words("abc")))
        type("XYZ", at: 13, in: tv)
        c.showPictures = true
        c.redraw()
        XCTAssertEqual(tv.string, "\u{FFFC}\nabcXYZ")
        XCTAssertFalse(tv.undoManager?.canUndo ?? false, "nothing to undo: the step would reach past the end of the text")
        XCTAssertEqual(c.currentDoc(), Doc(paras: [photo] + words("abcXYZ")))
    }

    /// Drawing the same characters again (another colour, another size for the pictures) keeps Undo.
    func testUndoIsKeptWhenTheTextIsDrawnAgainWithTheSameCharacters() throws {
        let (c, tv) = try pictureEditor(showing: true)
        c.load(Doc(paras: [photo] + words("abc")))
        type("XYZ", at: 5, in: tv)
        c.pictureWidth = 200
        c.redraw()
        XCTAssertEqual(tv.string, "\u{FFFC}\nabcXYZ")
        XCTAssertTrue(tv.undoManager?.canUndo ?? false)
        tv.undoManager?.undo()
        XCTAssertEqual(tv.string, "\u{FFFC}\nabc", "the typed words are taken away again")
        XCTAssertEqual(c.currentDoc(), Doc(paras: [photo] + words("abc")))
    }

    // MARK: - Undo after the note was drawn larger or smaller

    /// Found: drawing the note at another size kept the steps Undo had, and those steps hold the letters as they
    /// were drawn before. Undoing Bold (or a delete) after ⌘+ put words back at the old drawn size, which read
    /// back as a size nobody chose — and that size was then written into the note's file.
    func testUndoAfterTheNoteIsDrawnLargerDoesNotGiveWordsASizeNobodyChose() throws {
        // Bold, then larger, then Undo
        var c = EditorController()
        var (tv, _, _) = try editor(c)
        c.load(Doc(paras: words("alpha beta")))
        tv.setSelectedRange(NSRange(location: 6, length: 4))
        c.toggleBold()
        XCTAssertEqual(c.currentDoc(), Doc(paras: [Para(runs: [Run("alpha "), Run("beta", bold: true)])]))
        c.setScale(1.5)
        tv.undoManager?.undo()
        var doc = c.currentDoc()
        XCTAssertEqual(doc.paras.flatMap(\.runs).compactMap(\.size), [], "no word has a size of its own")
        XCTAssertEqual(doc, Doc(paras: [Para(runs: [Run("alpha "), Run("beta", bold: true)])]), "there is nothing to undo back to")
        XCTAssertFalse(doc.markup.contains("size"), doc.markup)
        XCTAssertTrue(c.dirty, "the bold word is still to be saved")

        // a word deleted, then smaller, then Undo
        c = EditorController()
        (tv, _, _) = try editor(c)
        c.load(Doc(paras: words("alpha beta")))
        tv.setSelectedRange(NSRange(location: 5, length: 5))
        tv.insertText("", replacementRange: tv.selectedRange())
        XCTAssertEqual(tv.string, "alpha")
        c.setScale(0.8)
        tv.undoManager?.undo()
        doc = c.currentDoc()
        XCTAssertEqual(doc.paras.flatMap(\.runs).compactMap(\.size), [], "no word has a size of its own")
        XCTAssertEqual(doc, Doc(paras: words("alpha")))
    }

    // MARK: - The place in the note when it is drawn larger or smaller

    /// A long note with headings, lists and lines that wrap.
    private func longNote() -> Doc {
        Doc(paras: (1...200).map { n in
            if n % 20 == 0 { return Para(runs: [Run("Part \(n / 20)", bold: true, size: 22)]) }
            if n % 7 == 0 { return Para(kind: .bullet, runs: [Run("Point \(n) in a list")]) }
            return Para(runs: [Run("Line \(n) of a long note, with words enough to run on to a second line when they are drawn large.")])
        })
    }

    /// The line the pane's top edge is in: the character it starts with.
    private func lineAtTop(of tv: NoteTextView, in scroll: NSScrollView) throws -> Int {
        let lm = try XCTUnwrap(tv.layoutManager), tc = try XCTUnwrap(tv.textContainer)
        let glyph = lm.glyphIndex(for: NSPoint(x: tc.lineFragmentPadding, y: scroll.contentView.bounds.minY - tv.textContainerOrigin.y), in: tc)
        var line = NSRange()
        _ = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
        return lm.characterIndexForGlyph(at: line.location)
    }

    /// Top and bottom, in the pane's own measure, of the line that character is in.
    private func line(with character: Int, in tv: NoteTextView) throws -> (top: CGFloat, bottom: CGFloat) {
        let lm = try XCTUnwrap(tv.layoutManager)
        let rect = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: character), effectiveRange: nil)
        return (tv.textContainerOrigin.y + rect.minY, tv.textContainerOrigin.y + rect.maxY)
    }

    /// Found: making the note larger or smaller (⌘+ / ⌘−) scrolled to the insertion point — the top of the note for
    /// one that was opened and only read — instead of keeping the part being read, and dropped a selection.
    func testTheLineAtTheTopOfThePaneStaysThereWhenTheNoteIsDrawnLargerOrSmaller() throws {
        let c = EditorController()
        let (tv, scroll, _) = try editor(c)
        c.load(longNote())
        tv.layoutManager?.ensureLayout(for: try XCTUnwrap(tv.textContainer))
        tv.sizeToFit()
        let pane = scroll.contentView
        XCTAssertGreaterThan(tv.frame.height, pane.bounds.height * 8, "the note is much longer than the pane")
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 0, length: 0), "a note just opened has its insertion point at its start")

        // reading in the middle of the note, a little way into a line
        tv.scroll(NSPoint(x: 0, y: (tv.frame.height * 0.55).rounded() + 3))
        let reading = try lineAtTop(of: tv, in: scroll)
        XCTAssertGreaterThan(reading, tv.string.utf16.count / 3)
        for scale in [1.5, 2.0, 1.1, 0.5, 0.8, 1.0] {
            c.setScale(scale)
            let (top, bottom) = try line(with: reading, in: tv)
            // (the pane stops on whole points, so "at the top edge" is to within a point or two)
            XCTAssertLessThanOrEqual(top, pane.bounds.minY + 2, "at \(scale): the line being read starts at the pane's top edge or just above it")
            XCTAssertGreaterThan(bottom, pane.bounds.minY - 2, "at \(scale): and it has not gone off the top")
            XCTAssertEqual(tv.frame.height, try XCTUnwrap(tv.layoutManager).usedRect(for: try XCTUnwrap(tv.textContainer)).height + 2 * tv.textContainerInset.height, accuracy: 2, "at \(scale): the view has the new text's height")
        }
        XCTAssertEqual(c.currentDoc(), longNote(), "only what is drawn changed")
        XCTAssertFalse(c.dirty)

        // a selection out of sight stays as it is and the pane does not go to it
        tv.setSelectedRange(NSRange(location: 40, length: 12))
        c.setScale(1.3)
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 40, length: 12), "what was selected is still selected")
        let (top, bottom) = try line(with: reading, in: tv)
        XCTAssertLessThanOrEqual(top, pane.bounds.minY + 2)
        XCTAssertGreaterThan(bottom, pane.bounds.minY - 2)

        // at the very top of the note, the top stays
        tv.scroll(.zero)
        c.setScale(1.8)
        XCTAssertEqual(pane.bounds.minY, 0, accuracy: 0.5)
        // and at its end, the pane never shows past the end
        tv.scroll(NSPoint(x: 0, y: tv.frame.height - pane.bounds.height))
        c.setScale(0.6)
        XCTAssertLessThanOrEqual(pane.bounds.maxY, tv.frame.height + 0.5)
    }

    // MARK: - The insertion point when pictures are switched on or off

    /// Found: after pictures were switched the insertion point went back to the same character NUMBER, but a
    /// picture is one character and its link is its whole name: with a picture above it, the insertion point
    /// landed inside the attached file's name (typing went into the name), or at the end of the note.
    func testTheInsertionPointStaysAtTheSameWordsWhenPicturesAreSwitched() throws {
        let (c, tv) = try pictureEditor(showing: true)
        let doc = Doc(paras: [photo] + words("abcdef"))
        c.load(doc)
        XCTAssertEqual(tv.string, "\u{FFFC}\nabcdef")
        tv.setSelectedRange(NSRange(location: 5, length: 0))   // between c and d
        c.showPictures = false
        c.redraw()
        XCTAssertEqual(tv.string, "photo.png\nabcdef")
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 13, length: 0), "still between c and d")
        tv.insertText("X", replacementRange: tv.selectedRange())
        XCTAssertEqual(tv.string, "photo.png\nabcXdef", "typing goes where the insertion point was, not into the file's name")
        // and back to pictures
        c.showPictures = true
        c.redraw()
        XCTAssertEqual(tv.string, "\u{FFFC}\nabcXdef")
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 6, length: 0), "just after the X")
        XCTAssertEqual(c.currentDoc(), Doc(paras: [photo] + words("abcXdef")))
    }

    func testASelectionIsCarriedAcrossWhenPicturesAreSwitched() throws {
        // two pictures (one of them called something else than its file), words between and after them
        let (c, tv) = try pictureEditor(showing: false)
        let named = Run("my holiday", link: Doc.attachmentLink("photo.png"))
        let doc = Doc(paras: [Para(runs: [Run("see "), named, Run(" and")])] + [photo] + words("the end"))
        c.load(doc)
        XCTAssertEqual(tv.string, "see my holiday and\nphoto.png\nthe end")
        func range(of words: String) -> NSRange { (tv.string as NSString).range(of: words) }

        // "and" up to "the": the second picture is inside what is selected, the first before it
        tv.setSelectedRange(NSUnionRange(range(of: "and"), range(of: "the")))
        c.showPictures = true
        c.redraw()
        XCTAssertEqual(tv.string, "see \u{FFFC} and\n\u{FFFC}\nthe end")
        XCTAssertEqual(tv.selectedRange(), NSUnionRange(range(of: "and"), range(of: "the")), "the same words are selected, the picture between them too")
        c.showPictures = false
        c.redraw()
        XCTAssertEqual(tv.string, "see my holiday and\nphoto.png\nthe end")
        XCTAssertEqual(tv.selectedRange(), NSUnionRange(range(of: "and"), range(of: "the")))

        // before the first picture nothing moves
        tv.setSelectedRange(NSRange(location: 2, length: 0))
        c.showPictures = true
        c.redraw()
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 2, length: 0))
        // an insertion point at the very end stays at the very end
        tv.setSelectedRange(NSRange(location: tv.string.utf16.count, length: 0))
        c.showPictures = false
        c.redraw()
        XCTAssertEqual(tv.selectedRange(), NSRange(location: tv.string.utf16.count, length: 0))

        // inside a file's name, which becomes one picture: the insertion point is just after the picture
        tv.setSelectedRange(NSRange(location: range(of: "holiday").location, length: 0))
        c.showPictures = true
        c.redraw()
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 5, length: 0))
        // a picture selected by itself is its whole name selected
        tv.setSelectedRange(NSRange(location: 4, length: 1))
        c.showPictures = false
        c.redraw()
        XCTAssertEqual(tv.selectedRange(), range(of: "my holiday"))
        XCTAssertEqual(c.currentDoc(), doc, "only what is drawn changed")
        XCTAssertFalse(c.dirty)
    }

    // MARK: - Find Next while the keys are in the find bar

    /// The box of the find bar the words to look for are typed in.
    private func findField(in scroll: NSScrollView) -> NSTextField? {
        func first(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable, !field.isHiddenOrHasHiddenAncestor { return field }
            for v in view.subviews { if let found = first(v) { return found } }
            return nil
        }
        return scroll.findBarView.flatMap(first)
    }

    /// Found: every Find command first gave the keys to the note. With the keys in the find bar's own box, Find
    /// Next (⌘G) so moved them into the note with the found word selected — and whoever went on typing, to change
    /// the word looked for, typed over that word in the note.
    func testFindNextLeavesTheKeysInTheFindBar() throws {
        // "Use Selection for Find" writes the words to look for where every app reads them: put back afterwards
        let shared = NSPasteboard(name: .find), sharedBefore = shared.string(forType: .string)
        defer { shared.clearContents(); if let sharedBefore { shared.setString(sharedBefore, forType: .string) } }
        let c = EditorController()
        let (tv, scroll, w) = try editor(c)
        let doc = Doc(paras: words("tea and more tea", "then tea again"))
        c.load(doc)
        FindInNote.run(.showFindInterface, in: tv)
        XCTAssertTrue(scroll.isFindBarVisible)
        let field = try XCTUnwrap(findField(in: scroll), "the find bar has a box to type in")
        XCTAssertTrue(w.makeFirstResponder(field))
        /// True while the keys are in the find bar's box (a box being typed in hands them to the window's own editor).
        func keysInFindBar() -> Bool { field.currentEditor() != nil && w.firstResponder === field.currentEditor() }
        XCTAssertTrue(keysInFindBar())
        XCTAssertFalse(w.firstResponder === tv)

        for action in [NSTextFinder.Action.nextMatch, .previousMatch, .setSearchString] {
            let note = try XCTUnwrap(FindInNote.textView(in: w))
            XCTAssertTrue(note === tv, "the note the find bar belongs to")
            FindInNote.run(action, in: note)
            XCTAssertFalse(w.firstResponder === tv, "\(action.rawValue): the keys were not taken into the note")
            XCTAssertTrue(keysInFindBar(), "\(action.rawValue): the keys are still in the find bar")
        }
        XCTAssertEqual(c.currentDoc(), doc)

        // and the commands still do their work from there: the next "tea" is found in the note
        tv.setSelectedRange(NSRange(location: 0, length: 3))
        FindInNote.run(.setSearchString, in: tv)
        FindInNote.run(.nextMatch, in: tv)
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 13, length: 3), "the second tea")
        FindInNote.run(.nextMatch, in: tv)
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 22, length: 3), "the third")
        XCTAssertTrue(keysInFindBar())
        XCTAssertEqual(c.currentDoc(), doc)

        // from anywhere else in the window the keys do go to the note, as before
        XCTAssertTrue(w.makeFirstResponder(nil))
        FindInNote.run(.nextMatch, in: tv)
        XCTAssertTrue(w.firstResponder === tv)
        // and opening the find bar from the note still works with the keys in the bar already
        XCTAssertTrue(w.makeFirstResponder(field))
        FindInNote.run(.showFindInterface, in: tv)
        XCTAssertTrue(scroll.isFindBarVisible)
        FindInNote.run(.hideFindInterface, in: tv)
        XCTAssertFalse(scroll.isFindBarVisible)
    }

    // MARK: - Another standard typeface or size while something is not saved yet

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-review13-editor-\(UUID().uuidString)")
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

    private func onDisk(_ m: AppModel, _ id: String) throws -> Doc { try m.store.readNote(try XCTUnwrap(m.library.node(id)).url).doc }

    /// Found: a change of the standard typeface or size saves the note and then shows its text again — and
    /// showing it again said "nothing left to save", whether or not that save had worked. After a save that
    /// failed, what was typed was on screen but was never written, and was lost on leaving the note.
    func testAnotherStandardSizeAfterASaveThatFailedStillLeavesTheTextToBeSaved() throws {
        let m = try makeModel()
        let (tv, _, _) = try editor(m.editor)
        m.createNote("Plan", in: try XCTUnwrap(m.currentTab).id)
        let id = try XCTUnwrap(m.openNoteID), url = try XCTUnwrap(m.openNoteNode).url
        let empty = try onDisk(m, id)
        type("typed and not saved", at: 0, in: tv)
        XCTAssertTrue(m.editor.dirty)

        // the note's folder can't be written: the save made by the change of size fails
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
        m.settings.standardSize = 18
        XCTAssertNotNil(m.problem, "the person is told the save did not work"); m.problem = nil
        XCTAssertEqual(m.editor.standard.size, 18)
        XCTAssertEqual(tv.string, "typed and not saved")
        XCTAssertEqual((tv.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize, 18, "the text is shown at the new size")
        XCTAssertTrue(m.editor.dirty, "the text is still to be saved")
        XCTAssertEqual(try onDisk(m, id), empty, "nothing was written")

        // once the folder can be written again, the next save writes it
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        XCTAssertTrue(m.saveNow())
        XCTAssertEqual(try onDisk(m, id), Doc(paras: words("typed and not saved")))
        XCTAssertFalse(m.editor.dirty)
        XCTAssertFalse(try String(contentsOf: url.appendingPathComponent("note.yaml"), encoding: .utf8).contains("size"), "no size of its own was written for any word")
    }

    /// The same in a note's own window.
    func testAnotherStandardSizeAfterASaveThatFailedInANotesOwnWindow() throws {
        let m = try makeModel()
        m.createNote("Plan", in: try XCTUnwrap(m.currentTab).id)
        let id = try XCTUnwrap(m.openNoteID), url = try XCTUnwrap(m.openNoteNode).url
        m.createNote("Somewhere else", in: try XCTUnwrap(m.currentTab).id)   // the main window shows another note
        let s = try XCTUnwrap(m.session(for: id))
        let (tv, _, _) = try editor(s.editor)
        XCTAssertTrue(s.setEditing(true))
        type("typed in its own window", at: 0, in: tv)
        XCTAssertTrue(s.editor.dirty)

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
        m.settings.standardSize = 18
        XCTAssertNotNil(s.problem, "the person is told the save did not work"); s.problem = nil
        XCTAssertEqual(s.editor.standard.size, 18)
        XCTAssertTrue(s.editor.dirty, "the text is still to be saved")

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        XCTAssertTrue(s.saveNow())
        XCTAssertEqual(try onDisk(m, id), Doc(paras: words("typed in its own window")))
    }

    /// Showing the text by another standard changes only what is drawn: the text, what is selected and the place
    /// in the note stay; Undo does not (its steps hold the letters as the old standard drew them).
    func testAnotherStandardKeepsTheTextTheSelectionAndThePlace() throws {
        let c = EditorController()
        let (tv, scroll, _) = try editor(c)
        c.load(longNote())
        tv.layoutManager?.ensureLayout(for: try XCTUnwrap(tv.textContainer))
        tv.sizeToFit()
        let pane = scroll.contentView
        type("new words ", at: 0, in: tv)
        let typed = c.currentDoc()
        tv.setSelectedRange(NSRange(location: 40, length: 12))
        tv.scroll(NSPoint(x: 0, y: (tv.frame.height * 0.4).rounded() + 5))
        let reading = try lineAtTop(of: tv, in: scroll)

        for standard in [TextStandard(face: "Georgia", size: 19), TextStandard(face: "", size: 12), TextStandard(face: "Helvetica", size: 15, scale: 1.4)] {
            c.setStandard(standard)
            XCTAssertEqual(c.standard, standard)
            XCTAssertEqual(c.currentDoc(), typed, "\(standard.face) \(standard.size): the text is the same")
            XCTAssertTrue(c.dirty, "what was typed is still to be saved")
            XCTAssertEqual(tv.selectedRange(), NSRange(location: 40, length: 12))
            let (top, bottom) = try line(with: reading, in: tv)
            XCTAssertLessThanOrEqual(top, pane.bounds.minY + 2, "\(standard.face) \(standard.size): the line being read is still at the top of the pane")
            XCTAssertGreaterThan(bottom, pane.bounds.minY - 2)
            XCTAssertEqual((tv.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize ?? 0, standard.shown, accuracy: 0.01)
            XCTAssertFalse(tv.undoManager?.canUndo ?? false)
        }
        // the heading's own size (22) is a real size and was never touched
        XCTAssertEqual(c.currentDoc().paras[19].runs.first?.size, 22)
        // the same standard again does nothing at all: Undo is kept
        type("x", at: 0, in: tv)
        c.setStandard(c.standard)
        XCTAssertTrue(tv.undoManager?.canUndo ?? false)
    }
}
