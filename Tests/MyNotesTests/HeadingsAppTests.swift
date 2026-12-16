// Headings and Subheadings in the editor (format 3): what is drawn reads back as the same note, every command is
// one step for Undo, and after any change (typing, Return, joining two lines, paste, drop, Undo, Redo) every
// paragraph's words have the look of the paragraph they are in.
import XCTest
import AppKit
import SwiftUI
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class HeadingsAppTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws { windows.forEach { $0.close() }; windows = [] }

    /// The editor as the app makes it, in a window (never shown), so there is Undo.
    private func editor(_ controller: EditorController, width: CGFloat = 600) throws -> NoteTextView {
        let scroll = NoteEditorView.makeScrollView(controller: controller)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = scroll
        windows.append(w)
        return try XCTUnwrap(scroll.documentView as? NoteTextView)
    }

    private func show(_ doc: Doc, in c: EditorController, _ tv: NoteTextView) {
        c.load(doc)
        tv.undoManager?.removeAllActions()
    }

    private func type(_ words: String, in tv: NoteTextView) { tv.insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0)) }
    private func at(_ words: String, _ tv: NoteTextView) -> Int { (tv.string as NSString).range(of: words).location }

    /// Every character's look agrees with its paragraph: the size and boldness of a heading of that level, or of
    /// ordinary text, unless the run has a size or bold of its own (`chosen`). Also: what is drawn is what would
    /// be saved.
    private func assertConsistent(_ tv: NoteTextView, _ c: EditorController, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        guard let ts = tv.textStorage else { return XCTFail("no text", file: file, line: line) }
        let doc = c.currentDoc()
        XCTAssertEqual(c.render(doc).string, tv.string, "what is drawn is not what would be saved. \(message)", file: file, line: line)
        // drawn again from what would be saved, every character has the same font, heading mark and paragraph level
        let again = c.render(doc)
        for i in 0..<ts.length {
            let a = ts.attributes(at: i, effectiveRange: nil), b = again.attributes(at: i, effectiveRange: nil)
            guard a[.noteMarker] == nil else { continue }
            let fa = a[.font] as? NSFont, fb = b[.font] as? NSFont
            XCTAssertEqual(fa?.pointSize, fb?.pointSize, "size at \(i) (\((tv.string as NSString).substring(with: NSRange(location: i, length: 1))))  \(message)", file: file, line: line)
            XCTAssertEqual(fa.map(RichText.isBold), fb.map(RichText.isBold), "bold at \(i). \(message)", file: file, line: line)
            XCTAssertEqual(a[.noteHeading] as? Int, b[.noteHeading] as? Int, "heading mark at \(i). \(message)", file: file, line: line)
            XCTAssertEqual(RichText.heading(of: a[.paragraphStyle] as? NSParagraphStyle), RichText.heading(of: b[.paragraphStyle] as? NSParagraphStyle), "paragraph level at \(i). \(message)", file: file, line: line)
        }
    }

    private let standard = TextStandard(face: "", size: 15)

    // MARK: - What is drawn reads back as the same note

    func testEveryHeadingReadsBackExactlyInParagraphsCellsAndColumnsAtEveryScale() {
        let heading = Para(kind: .heading(1), runs: [Run("Steps")])
        let sub = Para(kind: .heading(2), indent: 1, align: .center, runs: [Run("Before "), Run("you", italic: true), Run(" start", underline: true, highlight: true, strike: true),
                                                                          Run(" now", face: "Georgia", size: 34), Run(" link", link: "https://example.com")])
        let doc = Doc(paras: [
            heading, sub, Para(runs: [Run("plain")]), Para(kind: .heading(2)),
            Para(kind: .table(NoteTable(widths: [150, 150], heights: [], rows: [[TableCell(paras: [heading, Para(runs: [Run("x")])]), TableCell(paras: [sub], background: "#FFF3B0")]]))),
            Para(kind: .columns(SideBySide(widths: [200, 200], columns: [[heading, Para(runs: [Run("y")])], [sub, Para(kind: .bullet, runs: [Run("z")])]]))),
            Para(kind: .heading(1), runs: [Run("Big", size: 40)]),
        ])
        for scale in [0.5, 0.9, 1.0, 1.3, 2.0, 3.0] {
            for size in [11.0, 13, 15, 18, 24] {
                let st = TextStandard(face: "", size: size, scale: scale)
                let a = RichText.attributed(doc, standard: st)
                let back = RichText.doc(from: a, standard: st)
                XCTAssertEqual(back.paras.count, doc.tidied.paras.count)
                for (i, (x, y)) in zip(back.paras, doc.tidied.paras).enumerated() { XCTAssertEqual(x, y, "paragraph \(i), scale \(scale), size \(size)") }
                XCTAssertEqual(RichText.doc(from: RichText.attributed(RichText.doc(from: a, standard: st), standard: st), standard: st), doc.tidied)
            }
        }
        // a heading's words come back with no size, no bold and no typeface of their own, and are written "## Steps"
        let a = RichText.attributed(Doc(paras: [heading]), standard: standard)
        let font = a.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        XCTAssertEqual(font?.pointSize, 22.5, "a Heading is 1.5 times the standard size")
        XCTAssertTrue(font.map(RichText.isBold) ?? false, "and bold")
        XCTAssertEqual(RichText.doc(from: a, standard: standard).markup, "## Steps")
        let s = RichText.attributed(Doc(paras: [Para(kind: .heading(2), runs: [Run("Details")])]), standard: standard)
        XCTAssertEqual((s.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize, 18.75, "a Subheading is 1.25 times")
        XCTAssertEqual(RichText.doc(from: s, standard: standard).markup, "### Details")
        // more room above a heading than above an ordinary paragraph
        let style = a.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertGreaterThan(style?.paragraphSpacingBefore ?? 0, 0)
        // bold of a heading's own is dropped: drawn bold anyway, never written ## **Steps**
        let bold = Doc(paras: [Para(kind: .heading(1), runs: [Run("Steps", bold: true)])])
        XCTAssertEqual(RichText.doc(from: RichText.attributed(bold, standard: standard), standard: standard).markup, "## Steps")
    }

    func testEveryHeadingSizeIsOnTheQuarterPointGridAtEveryStandardSize() {
        for size in RichText.sizes + [15.5, 13.25] {
            for level in 1...2 {
                let st = TextStandard(face: "", size: size)
                XCTAssertEqual(st.size(heading: level) * 4, (st.size(heading: level) * 4).rounded(), "size \(size), level \(level)")
                for scale in [0.5, 0.75, 1.1, 1.25, 1.5, 2.5, 3.0] {
                    let scaled = TextStandard(face: "", size: size, scale: scale)
                    XCTAssertEqual(scaled.real(scaled.draw(scaled.size(heading: level))), st.size(heading: level))
                }
            }
        }
    }

    // MARK: - The commands

    func testSetHeadingIsOneStepForUndoAndTheBarSaysWhatTheParagraphIs() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        let doc = Doc(paras: [Para(runs: [Run("Steps")]), Para(runs: [Run("one "), Run("two", italic: true)]), Para(kind: .rule), Para(runs: [Run("three", size: 20)])])
        show(doc, in: c, tv)
        let before = tv.attributedString()
        tv.setSelectedRange(NSRange(location: 2, length: 0))
        XCTAssertEqual(c.state.heading, 0)
        c.setHeading(1)
        XCTAssertEqual(c.currentDoc().paras[0], Para(kind: .heading(1), runs: [Run("Steps")]))
        XCTAssertEqual(c.state.heading, 1)
        XCTAssertEqual(c.state.kind, .heading(1))
        XCTAssertEqual(c.state.size, 22.5)
        assertConsistent(tv, c)
        let after = tv.attributedString()
        undo.undo()
        XCTAssertTrue(tv.attributedString().isEqual(to: before), "one Undo gives back exactly the text before")
        XCTAssertEqual(c.currentDoc(), doc)
        undo.redo()
        XCTAssertTrue(tv.attributedString().isEqual(to: after), "and Redo exactly the text after")
        undo.undo()

        // several paragraphs at once, a line across the page among them (skipped), a chosen size kept
        tv.setSelectedRange(NSRange(location: 0, length: tv.string.count))
        c.setHeading(2)
        var expected = doc
        expected.paras[0].kind = .heading(2); expected.paras[1].kind = .heading(2); expected.paras[3].kind = .heading(2)
        XCTAssertEqual(c.currentDoc(), expected)
        assertConsistent(tv, c)
        XCTAssertEqual(tv.selectedRange().length, tv.string.count, "still all selected")
        c.setHeading(0)
        XCTAssertEqual(c.currentDoc(), doc, "back to ordinary text: no bold, the ordinary size, the chosen size kept")
        assertConsistent(tv, c)
        undo.undo(); undo.undo()
        XCTAssertEqual(c.currentDoc(), doc, "two Undos, two steps")
    }

    func testAListItemMadeAHeadingLosesItsMarkerAndAHeadingMadeAnItemIsOrdinarySize() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        let doc = Doc(paras: [Para(kind: .bullet, runs: [Run("milk")]), Para(kind: .number, runs: [Run("eggs")]), Para(kind: .check(true), runs: [Run("bread")])])
        show(doc, in: c, tv)
        tv.setSelectedRange(NSRange(location: at("milk", tv), length: 0))
        c.setHeading(1)
        XCTAssertEqual(c.currentDoc().paras[0], Para(kind: .heading(1), runs: [Run("milk")]))
        XCTAssertTrue(tv.string.hasPrefix("milk"), "no bullet left")
        assertConsistent(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc(), doc)
        // "Ordinary Text" leaves a list item alone
        tv.setSelectedRange(NSRange(location: at("eggs", tv), length: 0))
        c.setHeading(0)
        XCTAssertEqual(c.currentDoc(), doc)
        // a heading made a list item: ordinary size, not bold
        show(Doc(paras: [Para(kind: .heading(1), runs: [Run("Steps")])]), in: c, tv)
        tv.setSelectedRange(NSRange(location: 1, length: 0))
        c.toggleNumbers()
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .number, runs: [Run("Steps")])])
        let font = tv.textStorage?.attribute(.font, at: at("Steps", tv), effectiveRange: nil) as? NSFont
        XCTAssertEqual(font?.pointSize, 15); XCTAssertFalse(font.map(RichText.isBold) ?? true)
        assertConsistent(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .heading(1), runs: [Run("Steps")])])
        assertConsistent(tv, c)
    }

    func testHeadingsInTableCellsAndColumns() throws {
        let c = EditorController()
        let tv = try editor(c, width: 800)
        let undo = try XCTUnwrap(tv.undoManager)
        let doc = Doc(paras: [
            Para(kind: .table(NoteTable(widths: [150, 150], heights: [], rows: [[TableCell(paras: [Para(runs: [Run("cell")])]), TableCell(paras: [Para(runs: [Run("other")])], background: "#D3F5DC")]]))),
            Para(kind: .columns(SideBySide(widths: [200, 200], columns: [[Para(runs: [Run("left")])], [Para(runs: [Run("right")])]]))),
            Para(),
        ])
        show(doc, in: c, tv)
        for word in ["cell", "other", "left", "right"] {
            tv.setSelectedRange(NSRange(location: at(word, tv) + 1, length: 0))
            c.setHeading(word == "other" || word == "right" ? 2 : 1)
            assertConsistent(tv, c, word)
            XCTAssertNotNil(tv.innermost(at: at(word, tv)), "\(word) is still in its cell or column")
        }
        var expected = doc
        guard case .table(var t) = expected.paras[0].kind, case .columns(var side) = expected.paras[1].kind else { return XCTFail() }
        t.rows[0][0].paras[0].kind = .heading(1); t.rows[0][1].paras[0].kind = .heading(2)
        side.columns[0][0].kind = .heading(1); side.columns[1][0].kind = .heading(2)
        expected.paras[0].kind = .table(t); expected.paras[1].kind = .columns(side)
        XCTAssertEqual(c.currentDoc(), expected.tidied)
        XCTAssertEqual(c.currentDoc().headings.map(\.text), ["cell", "other", "left", "right"])
        for _ in 0..<4 { undo.undo() }
        XCTAssertEqual(c.currentDoc(), doc.tidied)
    }

    // MARK: - Keys

    func testReturnAtTheEndOfAHeadingStartsOrdinaryText() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        for last in [true, false] {
            let doc = Doc(paras: [Para(kind: .heading(1), runs: [Run("Steps")])] + (last ? [] : [Para(runs: [Run("after")])]))
            show(doc, in: c, tv)
            tv.setSelectedRange(NSRange(location: 5, length: 0))
            tv.insertNewline(nil)
            XCTAssertEqual(c.state.heading, 0, "the new line is ordinary text")
            type("one", in: tv)
            XCTAssertEqual(c.currentDoc().paras[0], Para(kind: .heading(1), runs: [Run("Steps")]))
            XCTAssertEqual(c.currentDoc().paras[1], Para(runs: [Run("one")]), "typed as ordinary text (last: \(last))")
            let font = tv.textStorage?.attribute(.font, at: at("one", tv), effectiveRange: nil) as? NSFont
            XCTAssertEqual(font?.pointSize, 15); XCTAssertFalse(font.map(RichText.isBold) ?? true)
            assertConsistent(tv, c)
            undo.undo(); undo.undo()
            XCTAssertEqual(c.currentDoc(), doc)
        }
        // in the middle of a heading: two headings
        show(Doc(paras: [Para(kind: .heading(2), runs: [Run("StepsMore")])]), in: c, tv)
        tv.setSelectedRange(NSRange(location: 5, length: 0))
        tv.insertNewline(nil)
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .heading(2), runs: [Run("Steps")]), Para(kind: .heading(2), runs: [Run("More")])])
        assertConsistent(tv, c)
    }

    func testBackspaceJoiningAHeadingAndOrdinaryTextInBothOrders() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        // ordinary words joined onto the heading above: they become part of the heading
        let one = Doc(paras: [Para(kind: .heading(1), runs: [Run("Steps")]), Para(runs: [Run("and "), Run("more", italic: true), Run(" big", size: 30)])])
        show(one, in: c, tv)
        let before = tv.attributedString()
        tv.setSelectedRange(NSRange(location: at("and", tv), length: 0))
        tv.deleteBackward(nil)
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .heading(1), runs: [Run("Stepsand "), Run("more", italic: true), Run(" big", size: 30)])])
        assertConsistent(tv, c)
        let after = tv.attributedString()
        undo.undo()
        XCTAssertEqual(c.currentDoc(), one, "one Undo")
        XCTAssertTrue(tv.attributedString().isEqual(to: before), "exactly the text before")
        assertConsistent(tv, c)
        undo.redo()
        XCTAssertTrue(tv.attributedString().isEqual(to: after), "Redo: exactly the text after")
        undo.undo()

        // a heading joined onto the ordinary words above: it becomes ordinary words
        let two = Doc(paras: [Para(runs: [Run("Intro "), Run("bold", bold: true)]), Para(kind: .heading(2), runs: [Run("Details")])])
        show(two, in: c, tv)
        let before2 = tv.attributedString()
        tv.setSelectedRange(NSRange(location: at("Details", tv), length: 0))
        tv.deleteBackward(nil)
        XCTAssertEqual(c.currentDoc().paras, [Para(runs: [Run("Intro "), Run("bold", bold: true), Run("Details")])])
        assertConsistent(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc(), two)
        XCTAssertTrue(tv.attributedString().isEqual(to: before2))
        assertConsistent(tv, c)

        // Delete at the end of the line above does the same
        show(two, in: c, tv)
        tv.setSelectedRange(NSRange(location: at("Details", tv) - 1, length: 0))
        tv.deleteForward(nil)
        XCTAssertEqual(c.currentDoc().paras, [Para(runs: [Run("Intro "), Run("bold", bold: true), Run("Details")])])
        assertConsistent(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc(), two)
        assertConsistent(tv, c)
    }

    func testTypingInAndAfterAHeadingHasItsLook() throws {
        let c = EditorController()
        let tv = try editor(c)
        show(Doc(paras: [Para(runs: [Run("x")])]), in: c, tv)
        // an empty last line made a heading: what is typed there is heading-sized
        tv.setSelectedRange(NSRange(location: 1, length: 0))
        tv.insertNewline(nil)
        c.setHeading(1)
        XCTAssertEqual(c.state.heading, 1)
        type("Title", in: tv)
        XCTAssertEqual(c.currentDoc().paras, [Para(runs: [Run("x")]), Para(kind: .heading(1), runs: [Run("Title")])])
        XCTAssertEqual((tv.textStorage?.attribute(.font, at: at("Title", tv), effectiveRange: nil) as? NSFont)?.pointSize, 22.5)
        assertConsistent(tv, c)
        // Bold means nothing in a heading: pressing it there changes nothing
        tv.setSelectedRange(NSRange(location: at("Title", tv), length: 5))
        c.toggleBold()
        XCTAssertEqual(c.currentDoc().paras[1], Para(kind: .heading(1), runs: [Run("Title")]))
        XCTAssertTrue((tv.textStorage?.attribute(.font, at: at("Title", tv), effectiveRange: nil) as? NSFont).map(RichText.isBold) ?? false)

        // a note that starts with a heading: the bar says so at once, and what is typed at its start is heading-sized
        let starts = Doc(paras: [Para(kind: .heading(2), runs: [Run("Jobs")]), Para(runs: [Run("x")])])
        for scale in [1.0, 1.5] {
            c.setScale(scale)
            show(starts, in: c, tv)
            XCTAssertEqual(c.state.heading, 2); XCTAssertEqual(c.state.size, 18.75, "scale \(scale)")
            type("New ", in: tv)
            XCTAssertEqual(c.currentDoc().paras[0], Para(kind: .heading(2), runs: [Run("New Jobs")]))
            assertConsistent(tv, c)
            c.setStandard(TextStandard(face: "Georgia", size: 18, scale: scale))
            XCTAssertEqual(c.state.size, 22.5, "the bar after another standard size")
            c.setStandard(TextStandard(face: "", size: 15, scale: scale))
        }
    }

    // MARK: - Paste and drop

    func testPastingOrdinaryWordsIntoAHeadingAndAHeadingsWordsIntoOrdinaryText() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        let doc = Doc(paras: [Para(kind: .heading(1), runs: [Run("Steps")]), Para(runs: [Run("plain words")])])
        show(doc, in: c, tv)
        // copy "plain", paste into the heading
        tv.setSelectedRange(NSRange(location: at("plain", tv), length: 5))
        tv.copy(nil)
        tv.setSelectedRange(NSRange(location: 5, length: 0))
        tv.paste(nil)
        XCTAssertEqual(c.currentDoc().paras[0], Para(kind: .heading(1), runs: [Run("Stepsplain")]))
        assertConsistent(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc(), doc)
        // copy part of the heading, paste into the ordinary words
        tv.setSelectedRange(NSRange(location: 0, length: 4))
        tv.copy(nil)
        tv.setSelectedRange(NSRange(location: at("words", tv), length: 0))
        tv.paste(nil)
        XCTAssertEqual(c.currentDoc().paras[1], Para(runs: [Run("plain Stepwords")]), "ordinary words: not bold, ordinary size")
        assertConsistent(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc(), doc)
        // a whole heading line pasted on an empty line stays a heading
        show(Doc(paras: [Para(kind: .heading(1), runs: [Run("Steps")]), Para(runs: [Run("a")]), Para()]), in: c, tv)
        tv.setSelectedRange(NSRange(location: 0, length: 6))
        tv.copy(nil)
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.paste(nil)
        XCTAssertEqual(c.currentDoc().headings.map(\.text), ["Steps", "Steps"])
        assertConsistent(tv, c)
    }

    func testDraggingWordsBetweenAHeadingAndOrdinaryText() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        let doc = Doc(paras: [Para(kind: .heading(2), runs: [Run("Steps here")]), Para(runs: [Run("plain words")])])
        show(doc, in: c, tv)
        // "plain " dropped at the end of the heading
        tv.setSelectedRange(NSRange(location: at("plain", tv), length: 6))
        XCTAssertTrue(tv.moveSelection(to: at(" here", tv) + 5, copying: false))
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .heading(2), runs: [Run("Steps hereplain ")]), Para(runs: [Run("words")])])
        assertConsistent(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc(), doc)
        // "Steps" copied into the ordinary words
        tv.setSelectedRange(NSRange(location: 0, length: 5))
        XCTAssertTrue(tv.moveSelection(to: at("words", tv), copying: true))
        XCTAssertEqual(c.currentDoc().paras[1], Para(runs: [Run("plain Stepswords")]))
        assertConsistent(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc(), doc)
    }

    // MARK: - Another scale or standard

    func testAnotherScaleOrStandardWithHeadingsLeavesTheNoteAsItWas() throws {
        let c = EditorController()
        let tv = try editor(c)
        let doc = Doc(paras: [
            Para(kind: .heading(1), runs: [Run("Steps")]), Para(kind: .heading(2), runs: [Run("Details "), Run("now", highlight: true, size: 20)]),
            Para(runs: [Run("plain "), Run("struck", strike: true)]),
            Para(kind: .table(NoteTable(widths: [150], heights: [], rows: [[TableCell(paras: [Para(kind: .heading(2), runs: [Run("cell")])])]]))), Para(),
        ])
        show(doc, in: c, tv)
        let markup = c.currentDoc().markup
        for scale in [1.3, 0.75, 2.0, 1.0] {
            c.setScale(scale)
            XCTAssertEqual(c.currentDoc().markup, markup, "scale \(scale)")
            assertConsistent(tv, c, "scale \(scale)")
        }
        for st in [TextStandard(face: "Georgia", size: 18), TextStandard(face: "", size: 13, scale: 1.5), TextStandard(face: "Menlo", size: 11), TextStandard()] {
            c.setStandard(st)
            XCTAssertEqual(c.currentDoc().markup, markup, "\(st)")
            assertConsistent(tv, c, "\(st)")
        }
        XCTAssertFalse(c.dirty, "nothing to save")
    }

    // MARK: - The list of headings

    func testTheListOfHeadingsAndTheJump() throws {
        let c = EditorController()
        let tv = try editor(c)
        tv.enclosingScrollView?.frame = NSRect(x: 0, y: 0, width: 600, height: 300)
        var paras: [Para] = [Para(kind: .heading(1), runs: [Run("Top")])]
        for i in 0..<60 { paras.append(Para(runs: [Run("line \(i)")])) }
        paras.append(Para(kind: .heading(2), runs: [Run("Far down")]))
        paras.append(Para(runs: [Run("end")]))
        show(Doc(paras: paras), in: c, tv)
        let list = c.headings()
        XCTAssertEqual(list, [DocHeading(level: 1, text: "Top", paragraph: 0), DocHeading(level: 2, text: "Far down", paragraph: 61)])
        let rows = HeadingsList.rows(list)
        XCTAssertEqual(rows.map(\.text), ["Top", "Far down"])
        XCTAssertEqual(rows.map(\.indent), [0, 1], "a Subheading is set in under the Heading")
        XCTAssertEqual(HeadingsList.rows([DocHeading(level: 2, text: "", paragraph: 0)]).first?.text, "(no words yet)")
        c.jump(to: list[1])
        XCTAssertEqual(tv.selectedRange(), NSRange(location: at("Far down", tv), length: 0), "the insertion point is at the start of the heading")
        XCTAssertTrue(tv.visibleRect.intersects(tv.layoutManager!.boundingRect(forGlyphRange: NSRange(location: at("Far down", tv), length: 3), in: tv.textContainer!).offsetBy(dx: 0, dy: tv.textContainerOrigin.y)), "and it is in view")
        c.jump(to: list[0])
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 0, length: 0))
        XCTAssertEqual(tv.visibleRect.minY, 0, accuracy: 1)
        // no headings: the list says so
        show(Doc(paras: [Para(runs: [Run("x")])]), in: c, tv)
        XCTAssertEqual(c.headings(), [])
        XCTAssertFalse(HeadingsList.emptyWords.isEmpty)
    }
}
