// One test per finding of the Dec 13 2026 review that is about the note's text as the editor shows it
// (what is shown must read back as the same text, and what is typed must look like the text around it).
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class ReviewDec13RichTextAppTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws { windows.forEach { $0.close() }; windows = [] }

    /// A text view with its controller, 500 points wide, not in a window.
    private func makeTextView(_ controller: EditorController) -> NoteTextView {
        let storage = NSTextStorage(), layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 500, height: CGFloat.greatestFiniteMagnitude))
        layout.addTextContainer(container)
        let tv = NoteTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 400), textContainer: container)
        tv.controller = controller; tv.delegate = controller; tv.isRichText = true; tv.allowsUndo = true
        controller.adopt(tv)
        return tv
    }

    private func roundTrip(_ doc: Doc, _ standard: TextStandard) -> Doc {
        RichText.doc(from: RichText.attributed(doc, standard: standard), standard: standard)
    }

    private func hasFace(_ face: String) -> Bool {
        NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: face]), size: 15)?.familyName == face
    }

    // MARK: - Italic in a typeface that has no italic letters

    /// Found: bold and italic were read back from the font alone. Marker Felt (one of the typefaces offered) has no
    /// italic letters, so italic words in it came back as not italic, and the next save dropped their *…* from the
    /// note file for good.
    func testItalicIsKeptInATypefaceThatHasNoItalicLetters() throws {
        try XCTSkipUnless(hasFace("Marker Felt"), "this Mac has no Marker Felt")
        XCTAssertFalse(RichText.isItalic(RichText.font(face: "Marker Felt", size: 15, bold: false, italic: true)), "Marker Felt really has no italic letters")

        // words in Marker Felt, and Marker Felt as the standard typeface
        let chosen = Doc(paras: [Para(runs: [Run("plain "), Run("important", italic: true, face: "Marker Felt"), Run(" both", bold: true, italic: true, face: "Marker Felt")])])
        XCTAssertEqual(roundTrip(chosen, TextStandard()), chosen)
        let words = Doc(paras: [Para(runs: [Run("an "), Run("important", italic: true), Run(" word")])])
        XCTAssertEqual(roundTrip(words, TextStandard(face: "Marker Felt", size: 15)), words)

        // in the editor: italic words given Marker Felt stay italic, and show it again in a typeface that can
        let c = EditorController(); let tv = makeTextView(c)
        c.load(words)
        func important() -> NSRange { (tv.string as NSString).range(of: "important") }
        func run() -> Run? { c.currentDoc().paras.first?.runs.first { $0.text == "important" } }
        func font() -> NSFont? { tv.textStorage?.attribute(.font, at: important().location, effectiveRange: nil) as? NSFont }
        tv.setSelectedRange(important())
        c.setFace("Marker Felt")
        XCTAssertEqual(run(), Run("important", italic: true, face: "Marker Felt"))
        XCTAssertTrue(c.state.italic, "the bar says what the words are, also when the typeface can't show it")
        c.setSize(18)
        XCTAssertEqual(run(), Run("important", italic: true, face: "Marker Felt", size: 18))
        c.toggleBold()
        XCTAssertEqual(run(), Run("important", bold: true, italic: true, face: "Marker Felt", size: 18))
        c.toggleBold()
        c.setFace("Georgia")
        XCTAssertEqual(run(), Run("important", italic: true, face: "Georgia", size: 18))
        XCTAssertEqual(font().map(RichText.isItalic), true, "in a typeface that has italic letters they are drawn again")

        // and italic can be taken off again while the words are in Marker Felt
        c.setFace("Marker Felt")
        c.toggleItalic()
        XCTAssertEqual(run(), Run("important", face: "Marker Felt", size: 18))
        XCTAssertFalse(c.state.italic)
        c.setFace("Georgia")
        XCTAssertEqual(font().map(RichText.isItalic), false)

        // what is typed after pressing Italic in Marker Felt is italic too
        c.load(Doc(paras: [Para(runs: [Run("felt", face: "Marker Felt")])]))
        tv.setSelectedRange(NSRange(location: 4, length: 0))
        c.toggleItalic()
        tv.insertText(" slanted", replacementRange: tv.selectedRange())
        XCTAssertEqual(c.currentDoc().paras.first?.runs, [Run("felt", face: "Marker Felt"), Run(" slanted", italic: true, face: "Marker Felt")])

        // text that carries nothing but its font (as everything did before) still reads as its font says
        let bare = NSAttributedString(string: "x", attributes: [.font: RichText.font(face: "", size: 15, bold: true, italic: true)])
        XCTAssertEqual(RichText.doc(from: bare, standard: TextStandard()).paras.first?.runs, [Run("x", bold: true, italic: true)])
    }

    // MARK: - Typing in a coloured table cell

    /// Found: the words of a coloured cell were made dark only when the table was drawn. Whatever was typed there
    /// afterwards took the look's ordinary text colour — white in the dark look, on a pale yellow cell — and a
    /// bullet made there took the ordinary grey.
    func testWordsTypedInAColouredTableCellAreDarkLikeItsOtherWords() {
        let c = EditorController(); let tv = makeTextView(c)
        c.load(Doc(paras: [
            Para(kind: .table(NoteTable(widths: [120, 120], rows: [[
                TableCell(paras: [Para(runs: [Run("yellow")])], background: "#FFF3B0"), TableCell(paras: [Para(runs: [Run("plain")])])]]))),
            Para(runs: [Run("after")]),
        ]).tidied)
        func at(_ word: String) -> Int { (tv.string as NSString).range(of: word).location }
        func color(_ index: Int) -> NSColor? { tv.textStorage?.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor }
        func type(_ words: String, after word: String) -> Int {
            let end = at(word) + (word as NSString).length
            tv.setSelectedRange(NSRange(location: end, length: 0))
            tv.insertText(words, replacementRange: tv.selectedRange())
            return end
        }
        XCTAssertEqual(color(at("yellow")), .black, "the words the cell came with are dark")
        XCTAssertEqual(color(type("x", after: "yellow")), .black, "and so is what is typed there")
        XCTAssertEqual(color(type("x", after: "plain")), .labelColor, "a cell with no colour has the look's own text colour")
        XCTAssertEqual(color(type("x", after: "after")), .labelColor, "and so has the text under the table")

        // a bullet (or a number, which is drawn in the colour of its place) made in the coloured cell is dark too
        tv.setSelectedRange(NSRange(location: at("yellowx"), length: 0))
        c.toggleBullets()
        let bullet = tv.paragraph(at: at("yellowx")).location
        XCTAssertNotNil(tv.textStorage?.attribute(.noteMarker, at: bullet, effectiveRange: nil))
        XCTAssertEqual(color(bullet), .black)
        c.toggleNumbers()
        XCTAssertEqual(color(tv.paragraph(at: at("yellowx")).location), .black)
        // and outside the cell the marker keeps its own grey
        tv.setSelectedRange(NSRange(location: at("afterx"), length: 0))
        c.toggleBullets()
        XCTAssertEqual(color(tv.paragraph(at: at("afterx")).location), .secondaryLabelColor)
        XCTAssertEqual(RichText.wordColor(on: RichText.color(hex: "#202020")), .white, "on a dark colour from a note file the words are light")
    }

    // MARK: - Pictures and the size of the note

    /// Found: with "Size of the note" at 200% the text doubled but a picture narrower than the note's picture
    /// width stayed as it was (and at 50% a picture could shrink by less than half): "never larger than the
    /// picture itself" went by the picture's real width, not by its width as the note is drawn.
    func testAPictureOfAnyWidthIsDrawnLargerAndSmallerWithTheNote() {
        let link = Run("a.png", link: Doc.attachmentLink("a.png"))
        let alone = Doc(paras: [Para(runs: [link])])
        let inATable = Doc(paras: [Para(kind: .table(NoteTable(widths: [500], rows: [[TableCell(paras: [Para(runs: [link])])]]))), Para()])
        let inAColumn = Doc(paras: [Para(kind: .columns(SideBySide(widths: [300, 300], columns: [[Para(runs: [link])], [Para()]]))), Para()])
        func size(_ picture: NSSize, scale: Double, in doc: Doc = alone) -> NSSize? {
            let shown = RichText.attributed(doc, standard: TextStandard(scale: scale), pictureWidth: 400, pictures: { _ in NSImage(size: picture) })
            var found: NSSize?
            shown.enumerateAttribute(.attachment, in: NSRange(location: 0, length: shown.length)) { value, _, _ in
                if let a = value as? NSTextAttachment, a.image != nil { found = a.bounds.size }
            }
            return found
        }
        let small = NSSize(width: 150, height: 100), middle = NSSize(width: 300, height: 100), large = NSSize(width: 1200, height: 600)
        XCTAssertEqual(size(small, scale: 1), NSSize(width: 150, height: 100), "at actual size: as wide as the picture is")
        XCTAssertEqual(size(small, scale: 2), NSSize(width: 300, height: 200), "twice the size with the note")
        XCTAssertEqual(size(small, scale: 0.5), NSSize(width: 75, height: 50))
        XCTAssertEqual(size(middle, scale: 0.5), NSSize(width: 150, height: 50), "half, not two thirds")
        XCTAssertEqual(size(small, scale: 3), NSSize(width: 450, height: 300))
        // a picture wider than the note's picture width is held to that width, drawn at the note's size
        XCTAssertEqual(size(large, scale: 1), NSSize(width: 400, height: 200))
        XCTAssertEqual(size(large, scale: 2), NSSize(width: 800, height: 400))
        XCTAssertEqual(size(large, scale: 0.5), NSSize(width: 200, height: 100))
        // the same in a table cell and in one of several things side by side
        XCTAssertEqual(size(small, scale: 2, in: inATable), NSSize(width: 300, height: 200))
        XCTAssertEqual(size(small, scale: 2, in: inAColumn), NSSize(width: 300, height: 200))
    }

    // MARK: - Long numbers in a numbered list

    /// Where the words of each paragraph start, across the page (the first character after its marker).
    private func wordStarts(_ doc: Doc, _ standard: TextStandard) -> [CGFloat] {
        let c = EditorController(); c.standard = standard
        let tv = makeTextView(c)
        c.load(doc)
        guard let lm = tv.layoutManager, let ts = tv.textStorage, let container = tv.textContainer else { return [] }
        lm.ensureLayout(for: container)
        let ns = ts.string as NSString
        var out: [CGFloat] = [], loc = 0
        while loc < ns.length {
            let p = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            var marker = NSRange(location: p.location, length: 0)
            if ts.attribute(.noteMarker, at: p.location, longestEffectiveRange: &marker, in: p) == nil { marker.length = 0 }
            let glyph = lm.glyphIndexForCharacter(at: NSMaxRange(marker))
            out.append(lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX + lm.location(forGlyphAt: glyph).x)
            loc = NSMaxRange(p)
        }
        return out
    }

    /// Found: a number wider than its room ("100.", or "10." and "iii." in a wide typeface such as Menlo) made its
    /// cell reach past the item's tab stop, so the tab went on to the next stop and that item's words started a
    /// whole step to the right of the others.
    func testTheWordsOfEveryItemInANumberedListStartAtTheSamePlace() {
        func same(_ starts: [CGFloat], _ what: String, line: UInt = #line) {
            guard let first = starts.first else { return XCTFail("nothing was laid out", line: line) }
            for (i, x) in starts.enumerated() where abs(x - first) > 0.01 {
                return XCTFail("\(what): item \(i + 1) starts at \(x), the first at \(first)", line: line)
            }
        }
        func list(_ count: Int, indent: Int = 0) -> Doc { Doc(paras: (1...count).map { Para(kind: .number, indent: indent, runs: [Run("item \($0)")]) }) }
        same(wordStarts(list(100), TextStandard()), "a hundred items")
        same(wordStarts(list(1000), TextStandard()), "a thousand items")
        same(wordStarts(list(12), TextStandard(face: "Menlo", size: 15)), "twelve items in Menlo")
        same(wordStarts(list(8, indent: 2), TextStandard(face: "Menlo", size: 15)), "i. to viii. in Menlo")
        same(wordStarts(list(100), TextStandard(face: "Georgia", size: 18, scale: 1.5)), "a hundred larger items, drawn at 150%")
        // and where they start is where a numbered item's words always start: its indent and the number's room on
        let starts = wordStarts(list(100, indent: 1), TextStandard())
        same(starts, "a hundred items one step in")
        let padding: CGFloat = 5   // (what a text container keeps free at its edge)
        XCTAssertEqual(starts.first ?? 0, padding + RichText.indentStep + RichText.numberWidth, accuracy: 0.01)
        // the number's cell is as wide as its room whatever it shows, so the tab after it never passes its stop
        let cell = NumberCell(label: "1.", font: RichText.font(face: "Menlo", size: 15, bold: false, italic: false), room: 22)
        cell.label = "mmmcmxcix."
        XCTAssertEqual(cell.cellSize().width, 22)
    }

    /// For every number in a text view: how far right of the start of its line the number's ink begins (below
    /// zero = drawn past where the line starts). Each number is drawn on its own into a picture wider than the view.
    private func numbersFromTheLineStart(_ view: NSTextView) -> [CGFloat] {
        guard let lm = view.layoutManager, let ts = view.textStorage, let container = view.textContainer else { return [] }
        lm.ensureLayout(for: container)
        var out: [CGFloat] = []
        ts.enumerateAttribute(.attachment, in: NSRange(location: 0, length: ts.length)) { value, range, _ in
            guard let cell = (value as? NSTextAttachment)?.attachmentCell as? NumberCell else { return }
            let glyph = lm.glyphIndexForCharacter(at: range.location)
            let line = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let origin = view.textContainerOrigin, size = lm.attachmentSize(forGlyphAt: glyph), at = lm.location(forGlyphAt: glyph)
            let frame = NSRect(x: line.minX + at.x + origin.x, y: line.minY + at.y + origin.y - size.height, width: size.width, height: size.height)
            let wide = Int(view.bounds.width) + 200, high = 200, shift: CGFloat = 100
            guard let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let cg = NSGraphicsContext(bitmapImageRep: picture)?.cgContext else { return }
            cg.translateBy(x: 0, y: CGFloat(high)); cg.scaleBy(x: 1, y: -1)
            cg.translateBy(x: shift, y: 60 - (line.minY + origin.y))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
            cell.draw(withFrame: frame, in: view, characterIndex: range.location, layoutManager: lm)
            NSGraphicsContext.restoreGraphicsState()
            var first: Int?
            columns: for x in 0..<wide { for y in 0..<high where (picture.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 { first = x; break columns } }
            out.append(first.map { CGFloat($0) - shift - (line.minX + origin.x) } ?? .nan)
        }
        return out
    }

    /// Found when checking the fix above: a number too long for its room was drawn out to the left of its line —
    /// on paper (Export as PDF, Print) cut off at the edge ("10." in Menlo 18 came out as half a "1" and "0."),
    /// and in a table cell across the cell's edge. Now it never starts before its line does: one too long for
    /// that is drawn a little smaller. The words of every item still start at the same place.
    func testALongNumberIsNeverCutOffAtTheStartOfItsLine() {
        func list(_ count: Int) -> Doc { Doc(paras: (1...count).map { Para(kind: .number, runs: [Run("item \($0)")]) }) }
        func check(_ found: [CGFloat], _ count: Int, _ what: String, line: UInt = #line) {
            XCTAssertEqual(found.count, count, "\(what): every number was drawn", line: line)
            XCTAssertFalse(found.contains { $0.isNaN }, "\(what): every number shows", line: line)
            if let worst = found.min() { XCTAssertGreaterThanOrEqual(worst, -0.5, "\(what): a number starts \(-worst) points before its line", line: line) }
        }
        // on paper, where nothing is drawn beyond the edge of the text
        for (face, size, count) in [("Menlo", 18.0, 12), ("", 20.0, 100), ("", 15.0, 100)] {
            let page = NotePrinter.page(title: "List", place: "", doc: list(count), face: face, size: size, pictureWidth: 400, pictures: nil, on: NotePrinter.paper())
            if let ts = page.textStorage { RichText.renumber(ts, scale: 1) }
            check(numbersFromTheLineStart(page), count, "printed, \(face.isEmpty ? "the Mac's own" : face) \(Int(size)), \(count) items")
        }
        // in a table cell in the note
        let c = EditorController(); c.standard = TextStandard(face: "Menlo", size: 18)
        let tv = makeTextView(c)
        c.load(Doc(paras: [Para(kind: .table(NoteTable(widths: [160, 160], rows: [[TableCell(paras: [Para(runs: [Run("left")])]), TableCell(paras: list(12).paras)]]))), Para()]).tidied)
        tv.renumber()
        check(numbersFromTheLineStart(tv), 12, "in a table cell")
        // a short number is as it always was: against the right-hand edge of its room, at its full size
        let short = numbersFromTheLineStart(NotePrinter.page(title: "List", place: "", doc: list(3), face: "", size: 15, pictureWidth: 400, pictures: nil, on: NotePrinter.paper()))
        XCTAssertEqual(short.count, 3)
        XCTAssertGreaterThan(short.min() ?? 0, 10)
    }

    // MARK: - Tabs in ordinary text and the size of the note

    /// Found: an ordinary paragraph kept the Mac's own twelve tab stops (every 28 points) at every size of the
    /// note, while the letters around a tab were drawn larger or smaller. So what a tab had lined up at 100% was
    /// somewhere else at 200%, and two lines lined up with each other could come apart: the size of the note
    /// changed how it is laid out, not only how large it is.
    func testTextLinedUpWithATabStaysLinedUpAtEverySizeOfTheNote() {
        let doc = Doc(paras: [Para(runs: [Run("Anna\t12")]), Para(runs: [Run("Bernadette\t7")]), Para(indent: 1, runs: [Run("in\tone step")])])
        let padding: CGFloat = 5   // (what a text container keeps free at its edge, at every size)
        /// Where the words after each line's tab start, measured from the left-hand edge of the text.
        func afterTheTab(_ standard: TextStandard) -> [CGFloat] {
            let c = EditorController(); c.standard = standard
            let tv = makeTextView(c)
            c.load(doc)
            guard let lm = tv.layoutManager, let container = tv.textContainer else { return [] }
            lm.ensureLayout(for: container)
            let ns = tv.string as NSString
            var out: [CGFloat] = [], from = 0
            while true {
                let tab = ns.range(of: "\t", options: [], range: NSRange(location: from, length: ns.length - from))
                guard tab.location != NSNotFound else { break }
                let glyph = lm.glyphIndexForCharacter(at: tab.location + 1)
                out.append(lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX + lm.location(forGlyphAt: glyph).x - padding)
                from = tab.location + 1
            }
            return out
        }
        let actual = afterTheTab(TextStandard())
        XCTAssertEqual(actual, [56, 84, 56], "at actual size a tab goes to the next stop, and there is one every 28 points")
        for scale in [0.5, 1.5, 2.0, 3.0] {
            let drawn = afterTheTab(TextStandard(scale: scale))
            XCTAssertEqual(drawn.count, 3)
            for (a, d) in zip(actual, drawn) { XCTAssertEqual(d, a * CGFloat(scale), accuracy: 0.01, "at \(Int(scale * 100))% everything is where it was, times the size") }
        }
        // and a paragraph still reads back the same: nothing about it is read from its tab stops
        for standard in [TextStandard(), TextStandard(face: "Georgia", size: 13, scale: 2)] { XCTAssertEqual(roundTrip(doc, standard), doc) }
    }

    // MARK: - Typing inside a link's words

    /// Found: what is typed is never part of a link — right at a link's end, but the same was done with the
    /// insertion point in the middle of a link's words. A letter typed there was ordinary text between two halves,
    /// and the note file got two links with a letter between them.
    func testALetterTypedInsideALinksWordsBelongsToTheLink() {
        let c = EditorController(); let tv = makeTextView(c)
        let address = "https://example.com/r"
        func load(_ runs: [Run]) { c.load(Doc(paras: [Para(runs: runs)])) }
        func type(_ words: String, at index: Int, selecting length: Int = 0) {
            tv.setSelectedRange(NSRange(location: index, length: length))
            tv.insertText(words, replacementRange: tv.selectedRange())
        }
        func runs() -> [Run] { c.currentDoc().paras.first?.runs ?? [] }

        load([Run("See "), Run("Rolback steps", link: address), Run(" today")])
        type("l", at: 7)
        XCTAssertEqual(runs(), [Run("See "), Run("Rollback steps", link: address), Run(" today")], "one link, with the letter in it")
        XCTAssertEqual(tv.linkInfo(at: 5)?.name, "Rollback steps")
        // several letters one after another, and words typed over part of the link's words
        type("the ", at: 4 + 9)
        XCTAssertEqual(runs()[1], Run("Rollback the steps", link: address))
        type("my", at: 4 + 9, selecting: 3)
        XCTAssertEqual(runs(), [Run("See "), Run("Rollback my steps", link: address), Run(" today")])

        // at a link's two ends what is typed stays outside it, as before
        type("!", at: 4 + 17)
        type("-", at: 4)
        XCTAssertEqual(runs(), [Run("See -"), Run("Rollback my steps", link: address), Run("! today")])

        // a link that is partly bold is still one link to type in; the letter looks like the one before it
        load([Run("My ", link: address), Run("site", bold: true, link: address)])
        type("x", at: 3)
        XCTAssertEqual(runs(), [Run("My x", link: address), Run("site", bold: true, link: address)])
        // between two different links nothing is taken into either
        load([Run("one", link: "https://example.com/1"), Run("two", link: "https://example.com/2")])
        type("x", at: 3)
        XCTAssertEqual(runs(), [Run("one", link: "https://example.com/1"), Run("x"), Run("two", link: "https://example.com/2")])
        // nor between two pictures of the same file: what is typed there is words, not another link to the file
        let image = NSImage(size: NSSize(width: 40, height: 20))
        c.showPictures = true; c.pictureProvider = { _ in image }
        load([Run("pic.png", link: Doc.attachmentLink("pic.png")), Run("pic.png", link: Doc.attachmentLink("pic.png"))])
        type("x", at: 1)
        XCTAssertEqual(runs(), [Run("pic.png", link: Doc.attachmentLink("pic.png")), Run("x"), Run("pic.png", link: Doc.attachmentLink("pic.png"))])
        c.showPictures = false

        // in a coloured table cell the letter is the link's colour, so the link is still one piece
        c.load(Doc(paras: [Para(kind: .table(NoteTable(widths: [200], rows: [[TableCell(paras: [Para(runs: [Run("Rolback", link: address)])], background: "#FFF3B0")]]))), Para()]).tidied)
        type("l", at: 3)
        guard case .table(let table)? = c.currentDoc().paras.first?.kind else { return XCTFail("the table is gone") }
        XCTAssertEqual(table.rows[0][0].paras.first?.runs, [Run("Rollback", link: address)])
    }

    // MARK: - A web address with a space or an accented letter

    /// Found: the editor holds a link as an address the Mac can open, and read the link's address back from
    /// that. So an address written with a space or a letter such as ü came back spelled another way (%20,
    /// %C3%BC), and the first save after opening the note rewrote it in the note file.
    func testAWebAddressComesBackFromTheEditorExactlyAsItWasWritten() throws {
        let written = ["https://de.wikipedia.org/wiki/Zürich", "https://example.com/my page", "https://example.com/find?q=crème brûlée&x=1",
                       "mailto:anna müller@example.com", "not an address at all", "https://example.com/a?x=1"]
        let note = Doc.noteLink("0A1B2C3D-0000-4000-8000-00000000ABCD")
        for standard in [TextStandard(), TextStandard(face: "Georgia", size: 13, scale: 1.5)] {
            for address in written {
                let doc = Doc(paras: [Para(runs: [Run("see "), Run("this ", link: address), Run("page", bold: true, link: address), Run(" today")])])
                XCTAssertEqual(roundTrip(doc, standard), doc, address)
            }
            // a link to another note and a link to an attached file are as they were
            let others = Doc(paras: [Para(runs: [Run("the other note", link: note), Run(" and "), Run("my plan", link: Doc.attachmentLink("my plän (1).docx"))])])
            XCTAssertEqual(roundTrip(others, standard), others)
        }

        let c = EditorController(); let tv = makeTextView(c)
        let zurich = "https://de.wikipedia.org/wiki/Zürich"
        let start = Doc(paras: [Para(runs: [Run("see "), Run("Zurich", link: zurich), Run(" and "), Run("the other note", link: note), Run(" and "), Run("my plan", link: Doc.attachmentLink("plan.docx"))])])
        c.load(start)
        func at(_ word: String) -> Int { (tv.string as NSString).range(of: word).location }
        func link(_ word: String) -> Any? { tv.textStorage?.attribute(.link, at: at(word), effectiveRange: nil) }
        // Edit Link shows the address as written, and giving the link another name keeps it
        XCTAssertEqual(tv.linkInfo(at: at("Zurich"))?.target, zurich)
        XCTAssertFalse(c.changeLink(at: at("Zurich"), name: "Zurich", target: zurich), "nothing changed")
        XCTAssertTrue(c.changeLink(at: at("Zurich"), name: "Zürich, the city", target: nil))
        XCTAssertEqual(c.currentDoc().paras[0].runs[1], Run("Zürich, the city", link: zurich))
        // a letter typed inside the link's words leaves it one link to the same address
        tv.setSelectedRange(NSRange(location: at("the city"), length: 0))
        tv.insertText("in ", replacementRange: tv.selectedRange())
        XCTAssertEqual(c.currentDoc().paras[0].runs[1], Run("Zürich, in the city", link: zurich))
        // what a click hands to the Mac is still an address it can open
        var opened: [URL] = []
        c.onOpenLink = { opened.append($0) }
        XCTAssertTrue(c.textView(tv, clickedOnLink: try XCTUnwrap(link("Zürich")), at: at("Zürich")))
        XCTAssertEqual(opened.map(\.absoluteString), ["https://de.wikipedia.org/wiki/Z%C3%BCrich"])
        // the other two kinds of link: to a note, to an attached file
        XCTAssertEqual(tv.linkInfo(at: at("the other note"))?.target, note)
        XCTAssertEqual(Doc.noteID((link("the other note") as? URL)?.absoluteString), Doc.noteID(note))
        XCTAssertEqual(tv.linkInfo(at: at("my plan")), NoteTextView.LinkInfo(range: NSRange(location: at("my plan"), length: 7), name: "my plan", target: Doc.attachmentLink("plan.docx"), fileName: "plan.docx"))
        // another address given in Edit Link is kept as typed there
        XCTAssertTrue(c.changeLink(at: at("Zürich"), name: "Menu", target: "https://example.com/our menü.pdf"))
        XCTAssertEqual(c.currentDoc().paras[0].runs[1], Run("Menu", link: "https://example.com/our menü.pdf"))
        // words whose link was taken off and that are then given another one go to the new address, not the old
        tv.removeLink(at: at("Menu"))
        XCTAssertEqual(c.currentDoc().paras[0].runs[0], Run("see Menu and "))
        tv.textStorage?.addAttribute(.link, value: try XCTUnwrap(URL(string: "https://example.org/new")), range: NSRange(location: at("Menu"), length: 4))
        XCTAssertEqual(c.currentDoc().paras[0].runs[1], Run("Menu", link: "https://example.org/new"))
    }

    // MARK: - The text size of a link to a picture

    /// Found: a link to an attached picture that had been given a text size lost the size as soon as the note
    /// showed pictures: read back from a picture, the link's size was thrown away (its bold, italic, underline and
    /// typeface were not), so the next save dropped it from the note file. Shown as a picture or as a link, a
    /// note must read back as the same text.
    func testALinkToAPictureKeepsItsTextSizeWhilePicturesAreShown() {
        let image = NSImage(size: NSSize(width: 80, height: 40))
        let doc = Doc(paras: [
            Para(runs: [Run("see "), Run("diagram.png", size: 18, link: Doc.attachmentLink("diagram.png")), Run(" and "),
                        Run("the photo", bold: true, italic: true, underline: true, face: "Menlo", size: 24, link: Doc.attachmentLink("photo.jpg")), Run(" and "),
                        Run("plain.png", link: Doc.attachmentLink("plain.png"))]),
            Para(kind: .table(NoteTable(widths: [200], rows: [[TableCell(paras: [Para(runs: [Run("in a cell", size: 11, link: Doc.attachmentLink("cell.png"))])])]]))),
            Para(),
        ]).tidied
        for standard in [TextStandard(), TextStandard(face: "Georgia", size: 13, scale: 1.5), TextStandard(size: 16, scale: 0.5)] {
            let asLinks = RichText.attributed(doc, standard: standard)
            let asPictures = RichText.attributed(doc, standard: standard, pictures: { _ in image })
            XCTAssertFalse(asLinks.string.contains("\u{FFFC}")); XCTAssertTrue(asPictures.string.contains("\u{FFFC}"))
            XCTAssertEqual(RichText.doc(from: asLinks, standard: standard), doc)
            XCTAssertEqual(RichText.doc(from: asPictures, standard: standard), doc, "shown as pictures the note reads back the same")
        }

        // in the editor: pictures switched on, something typed, the size of the note changed, pictures switched off
        let c = EditorController(); let tv = makeTextView(c)
        c.pictureProvider = { _ in image }
        c.load(doc)
        c.showPictures = true; c.redraw()
        XCTAssertTrue(tv.string.contains("\u{FFFC}"))
        XCTAssertEqual(c.currentDoc(), doc)
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.insertText("x", replacementRange: tv.selectedRange())
        c.setScale(2)
        var typed = doc; typed.paras[0].runs[0].text = "xsee "
        XCTAssertEqual(c.currentDoc(), typed)
        c.showPictures = false; c.redraw()
        XCTAssertFalse(tv.string.contains("\u{FFFC}"))
        XCTAssertEqual(c.currentDoc(), typed)
        let link = (tv.string as NSString).range(of: "diagram.png").location
        XCTAssertEqual((tv.textStorage?.attribute(.font, at: link, effectiveRange: nil) as? NSFont)?.pointSize, 36, "the link is at its own size again (18, drawn at 200%)")
    }

    // MARK: - Underline over several list items

    /// Found: Underline was put on everything selected — bold, italic, typeface and size all leave list markers
    /// and pictures alone. So with several list items selected the bullets, numbers and boxes of all but the
    /// first, and the gap after them, were drawn underlined too (nothing wrong was saved: markers are not words).
    func testUnderlineOverSeveralListItemsLeavesTheirMarkersAlone() {
        let c = EditorController(); let tv = makeTextView(c)
        let image = NSImage(size: NSSize(width: 40, height: 20))
        c.showPictures = true; c.pictureProvider = { _ in image }
        let doc = Doc(paras: [
            Para(kind: .bullet, runs: [Run("one")]), Para(kind: .bullet, runs: [Run("two")]), Para(kind: .number, runs: [Run("three")]),
            Para(kind: .check(false), runs: [Run("four")]), Para(kind: .rule), Para(runs: [Run("five "), Run("pic.png", link: Doc.attachmentLink("pic.png")), Run(" six")]),
        ])
        c.load(doc)
        guard let ts = tv.textStorage else { return XCTFail("no text") }
        func at(_ word: String) -> Int { (tv.string as NSString).range(of: word).location }
        func underlined(_ index: Int) -> Bool { ((ts.attribute(.underlineStyle, at: index, effectiveRange: nil) as? Int) ?? 0) != 0 }
        /// The places of everything that is not a word: marker characters and pictures.
        func notWords() -> [Int] {
            (0..<ts.length).filter { ts.attribute(.noteMarker, at: $0, effectiveRange: nil) != nil || ts.attribute(.attachment, at: $0, effectiveRange: nil) != nil }
        }
        XCTAssertEqual(notWords().count, 2 + 2 + 2 + 2 + 1 + 1, "two bullets, a number and a box with the gap after each, a line, a picture")

        tv.setSelectedRange(NSRange(location: at("one"), length: at(" six") + 4 - at("one")))
        c.toggleUnderline()
        XCTAssertEqual(notWords().filter(underlined), [], "no marker and no picture is underlined")
        for word in ["one", "two", "three", "four", "five", "six"] { XCTAssertTrue(underlined(at(word)), word) }
        var expected = doc
        for p in expected.paras.indices { for r in expected.paras[p].runs.indices where expected.paras[p].runs[r].link == nil { expected.paras[p].runs[r].underline = true } }
        XCTAssertEqual(c.currentDoc(), expected, "every word is underlined; the picture is as it was, as with Bold")
        XCTAssertTrue(c.state.underline)

        // and off again, for the same selection
        c.toggleUnderline()
        XCTAssertEqual((0..<ts.length).filter(underlined), [])
        XCTAssertEqual(c.currentDoc(), doc)

        // an underline that is on a marker or a picture all the same (text from before) comes off with the rest
        tv.setSelectedRange(NSRange(location: 0, length: ts.length))
        c.toggleUnderline()
        ts.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: ts.length))
        c.toggleUnderline()
        XCTAssertEqual((0..<ts.length).filter(underlined), [])
    }
}
