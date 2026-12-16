// Checks of headings, the highlighter and strikethrough made after they were built (Dec 15 2026): the cases the
// first tests did not reach.
import XCTest
import AppKit
import SwiftUI
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class HeadingsCheckAppTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws { windows.forEach { $0.close() }; windows = [] }

    private func editor(_ controller: EditorController, width: CGFloat = 700) throws -> NoteTextView {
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
    /// Ends the step Undo is gathering, as the end of a key press or a click does.
    private func step() { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }

    func testJumpingToHeadingsAfterTablesColumnsAndALineAcrossThePage() throws {
        let c = EditorController()
        let tv = try editor(c)
        let doc = Doc(paras: [
            Para(runs: [Run("intro")]), Para(kind: .rule),
            Para(kind: .table(NoteTable(widths: [150, 150], heights: [], rows: [[TableCell(paras: [Para(runs: [Run("a")]), Para(kind: .heading(1), runs: [Run("InCell")])]), TableCell(paras: [Para(runs: [Run("b")])])]]))),
            Para(kind: .columns(SideBySide(widths: [200, 200], columns: [[Para(runs: [Run("l")]), Para(kind: .table(NoteTable(widths: [100], heights: [], rows: [[TableCell(paras: [Para(kind: .heading(2), runs: [Run("Nested")])])]])))], [Para(kind: .heading(2), runs: [Run("RightCol")])]]))),
            Para(kind: .bullet, runs: [Run("item")]),
            Para(kind: .heading(1), runs: [Run("After")]), Para(runs: [Run("end")]),
        ])
        show(doc, in: c, tv)
        let list = c.headings()
        XCTAssertEqual(list.map(\.text), ["InCell", "Nested", "RightCol", "After"])
        for h in list {
            c.jump(to: h)
            XCTAssertEqual(tv.selectedRange().location, at(h.text, tv), "jump to \(h.text)")
        }
    }

    func testHighlightAndStrikeBesideCheckboxesAndNumbersAndASelectionFromAHeadingIntoAList() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        let doc = Doc(paras: [Para(kind: .number, runs: [Run("one")]), Para(kind: .number, runs: [Run("two")]), Para(kind: .check(false), runs: [Run("box")]), Para(kind: .heading(1), runs: [Run("Head")]), Para(kind: .number, runs: [Run("three")])])
        show(doc, in: c, tv)
        tv.setSelectedRange(NSRange(location: 0, length: (tv.string as NSString).length))
        c.toggleHighlight(); step()
        c.toggleStrikethrough(); step()
        let ts = try XCTUnwrap(tv.textStorage)
        ts.enumerateAttribute(.noteMarker, in: NSRange(location: 0, length: ts.length)) { m, r, _ in
            guard m != nil else { return }
            XCTAssertNil(ts.attribute(.backgroundColor, at: r.location, effectiveRange: nil), "a marker is never highlighted")
            XCTAssertNil(ts.attribute(.strikethroughStyle, at: r.location, effectiveRange: nil), "a marker is never struck through")
        }
        let got = c.currentDoc()
        XCTAssertEqual(got.paras.map(\.kind), doc.paras.map(\.kind))
        XCTAssertEqual(got.paras.map { $0.runs.allSatisfy { $0.highlight && $0.strike } }, [true, true, true, true, true])
        var labels: [String] = []
        ts.enumerateAttribute(.attachment, in: NSRange(location: 0, length: ts.length)) { value, _, _ in
            if let cell = (value as? NSTextAttachment)?.attachmentCell as? NumberCell { labels.append(cell.label) }
        }
        XCTAssertEqual(labels, ["1.", "2.", "1."], "the numbers are still right")
        // a selection from a heading into a list made Subheadings, then back: one Undo each
        tv.setSelectedRange(NSRange(location: at("Head", tv) + 1, length: at("three", tv) - at("Head", tv)))
        c.setHeading(2); step()
        XCTAssertEqual(c.currentDoc().paras[3].kind, .heading(2)); XCTAssertEqual(c.currentDoc().paras[4].kind, .heading(2))
        undo.undo()
        XCTAssertEqual(c.currentDoc(), got)
        undo.undo(); undo.undo()
        XCTAssertEqual(c.currentDoc(), doc)
        undo.redo(); undo.redo()
        XCTAssertEqual(c.currentDoc(), got)
    }

    func testReturnAndBackspaceAtAHeadingInATableCellAndAColumn() throws {
        let c = EditorController()
        let tv = try editor(c, width: 800)
        let undo = try XCTUnwrap(tv.undoManager)
        let doc = Doc(paras: [
            Para(kind: .table(NoteTable(widths: [200, 200], heights: [], rows: [[TableCell(paras: [Para(kind: .heading(1), runs: [Run("Cell")]), Para(runs: [Run("under")])], background: "#FFF3B0"), TableCell(paras: [Para(runs: [Run("b")])])]]))),
            Para(kind: .columns(SideBySide(widths: [200, 200], columns: [[Para(kind: .heading(2), runs: [Run("Col")])], [Para(runs: [Run("r")])]]))),
            Para(),
        ])
        show(doc, in: c, tv)
        let before = tv.attributedString()
        for word in ["Cell", "Col"] {
            tv.setSelectedRange(NSRange(location: at(word, tv) + (word as NSString).length, length: 0))
            tv.insertNewline(nil); step()
            XCTAssertEqual(c.state.heading, 0, "after Return at the end of \(word)")
            let new = word == "Cell" ? "alpha" : "beta"
            type(new, in: tv); step()
            let block = tv.innermost(at: at(new, tv))
            XCTAssertNotNil(block, "still in its cell or column")
            XCTAssertTrue(block === tv.innermost(at: at(word, tv)), "the same cell or column")
            tv.setSelectedRange(NSRange(location: at(new, tv), length: 0))
            tv.deleteBackward(nil); step()   // joined back onto the heading
            XCTAssertTrue(tv.innermost(at: at(word, tv)) === block)
        }
        let got = c.currentDoc()
        guard case .table(let t) = got.paras[0].kind, case .columns(let side) = got.paras[1].kind else { return XCTFail() }
        XCTAssertEqual(t.rows[0][0].paras[0], Para(kind: .heading(1), runs: [Run("Cellalpha")]))
        XCTAssertEqual(side.columns[0][0], Para(kind: .heading(2), runs: [Run("Colbeta")]))
        // highlight in the coloured cell, then all undone
        tv.setSelectedRange(NSRange(location: at("under", tv), length: 5))
        c.toggleHighlight(); step()
        XCTAssertEqual(tv.textStorage?.attribute(.backgroundColor, at: at("under", tv), effectiveRange: nil) as? NSColor, RichText.highlightOnCell)
        while undo.canUndo { undo.undo() }
        XCTAssertEqual(c.currentDoc(), doc.tidied)
        XCTAssertTrue(tv.attributedString().isEqual(to: before), "Undo gives back exactly the text before")
        while undo.canRedo { undo.redo() }
        guard case .table(let t2) = c.currentDoc().paras[0].kind else { return XCTFail() }
        XCTAssertEqual(t2.rows[0][0].paras[1], Para(runs: [Run("under", highlight: true)]))
    }

    func testOtherAppsGetTheLookAndAChosenSizeInAHeadingIsKept() throws {
        let c = EditorController()
        let tv = try editor(c)
        show(Doc(paras: [Para(kind: .heading(1), runs: [Run("Big "), Run("lit", highlight: true), Run(" gone", strike: true)]), Para(runs: [Run("x")])]), in: c, tv)
        tv.setSelectedRange(NSRange(location: 0, length: 12))
        tv.copy(nil)
        let rtf = try XCTUnwrap(NSPasteboard.general.data(forType: .rtf), "RTF for other apps")
        let other = try XCTUnwrap(NSAttributedString(rtf: rtf, documentAttributes: nil))
        XCTAssertEqual(other.string, "Big lit gone")
        XCTAssertNotNil(other.attribute(.backgroundColor, at: 5, effectiveRange: nil), "other apps get the highlight")
        XCTAssertNotNil(other.attribute(.strikethroughStyle, at: 9, effectiveRange: nil))
        XCTAssertEqual((other.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize, 22.5)
        // a size chosen in a heading is kept, and kept when it becomes ordinary text
        tv.setSelectedRange(NSRange(location: 0, length: 3))
        c.setSize(30); step()
        XCTAssertEqual(c.currentDoc().paras[0].runs.first, Run("Big", size: 30))
        c.setHeading(0); step()
        XCTAssertEqual(c.currentDoc().paras[0].runs.first, Run("Big", size: 30))
        XCTAssertEqual(c.currentDoc().paras[0].runs[1], Run(" "))
    }

    func testUndoAndRedoAreExactAfterJoinsPastesAndCuts() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        let doc = Doc(paras: [
            Para(kind: .heading(1), runs: [Run("Title "), Run("lit", highlight: true)]), Para(runs: [Run("body "), Run("bold", bold: true), Run(" end")]),
            Para(kind: .heading(2), runs: [Run("Sub")]), Para(kind: .bullet, runs: [Run("item "), Run("gone", strike: true)]), Para(runs: [Run("last")]),
        ])
        typealias Action = (NoteTextView) -> Void
        let actions: [(String, Action)] = [
            ("typing over a selection from a heading into the next line", { tv in tv.setSelectedRange(NSRange(location: 3, length: 10)); tv.insertText("Z", replacementRange: tv.selectedRange()) }),
            ("typing over a selection from a list item into a Subheading", { tv in let ns = tv.string as NSString; let a = ns.range(of: "end").location; tv.setSelectedRange(NSRange(location: a, length: ns.range(of: "item").location + 2 - a)); tv.insertText("Q", replacementRange: tv.selectedRange()) }),
            ("cutting a whole heading line", { tv in tv.setSelectedRange(NSRange(location: 0, length: 10)); tv.cut(nil) }),
            ("pasting a heading line and more into the middle of ordinary words", { tv in
                let ns = tv.string as NSString
                tv.setSelectedRange(NSRange(location: 0, length: ns.range(of: "body").location + 4)); tv.copy(nil)
                tv.setSelectedRange(NSRange(location: ns.range(of: "last").location + 2, length: 0)); tv.paste(nil) }),
            ("pasting ordinary lines into the middle of a heading", { tv in
                let ns = tv.string as NSString
                tv.setSelectedRange(NSRange(location: ns.range(of: "body").location, length: ns.range(of: "Sub").location + 1 - ns.range(of: "body").location)); tv.copy(nil)
                tv.setSelectedRange(NSRange(location: 2, length: 0)); tv.paste(nil) }),
            ("Delete at the end of a Subheading joining a list item", { tv in tv.setSelectedRange(NSRange(location: (tv.string as NSString).range(of: "Sub").location + 3, length: 0)); tv.deleteForward(nil) }),
        ]
        for (name, act) in actions {
            show(doc, in: c, tv)
            let before = tv.attributedString()
            act(tv); step()
            let after = tv.attributedString(), afterDoc = c.currentDoc()
            XCTAssertEqual(c.render(afterDoc).string, tv.string, name)
            while undo.canUndo { undo.undo() }
            XCTAssertEqual(c.currentDoc(), doc, "Undo: \(name)")
            XCTAssertTrue(tv.attributedString().isEqual(to: before), "Undo exact: \(name)")
            while undo.canRedo { undo.redo() }
            XCTAssertEqual(c.currentDoc(), afterDoc, "Redo: \(name)")
            XCTAssertTrue(tv.attributedString().isEqual(to: after), "Redo exact: \(name)")
            // every character has the look its paragraph gives it
            let again = c.render(afterDoc)
            for i in 0..<tv.textStorage!.length {
                let a = tv.textStorage!.attributes(at: i, effectiveRange: nil), b = again.attributes(at: i, effectiveRange: nil)
                if a[.noteMarker] != nil { continue }
                XCTAssertEqual((a[.font] as? NSFont)?.pointSize, (b[.font] as? NSFont)?.pointSize, "size at \(i): \(name)")
                XCTAssertEqual(a[.noteHeading] as? Int, b[.noteHeading] as? Int, "heading mark at \(i): \(name)")
            }
        }
    }

    func testWordsPastedOrDroppedIntoAColouredCellTakeItsColours() throws {
        let c = EditorController()
        let tv = try editor(c, width: 800)
        tv.appearance = NSAppearance(named: .darkAqua)
        let doc = Doc(paras: [
            Para(runs: [Run("plain "), Run("lit", highlight: true), Run(" words")]),
            Para(kind: .table(NoteTable(widths: [200, 200], heights: [], rows: [[TableCell(paras: [Para(runs: [Run("cellword")])], background: "#FFF3B0"), TableCell(paras: [Para(runs: [Run("b")])])]]))),
            Para(),
        ])
        for how in ["paste", "drop"] {
            show(doc, in: c, tv)
            tv.setSelectedRange(NSRange(location: at("lit", tv), length: 3))
            if how == "paste" {
                tv.copy(nil)
                tv.setSelectedRange(NSRange(location: at("cellword", tv) + 4, length: 0))
                tv.paste(nil)
            } else {
                XCTAssertTrue(tv.moveSelection(to: at("cellword", tv) + 4, copying: true))
            }
            step()
            let i = at("celllitword", tv) + 4
            XCTAssertGreaterThan(i, 4)
            XCTAssertEqual(tv.textStorage?.attribute(.backgroundColor, at: i, effectiveRange: nil) as? NSColor, RichText.highlightOnCell, "\(how): the cell's highlighter colour, as when the note is opened")
            let fresh = c.render(c.currentDoc())
            let j = (fresh.string as NSString).range(of: "celllitword").location + 4
            XCTAssertEqual(fresh.attribute(.backgroundColor, at: j, effectiveRange: nil) as? NSColor, RichText.highlightOnCell)
            XCTAssertEqual(RichText.hex(tv.textStorage?.attribute(.foregroundColor, at: i, effectiveRange: nil) as? NSColor ?? .clear), RichText.hex(fresh.attribute(.foregroundColor, at: j, effectiveRange: nil) as? NSColor ?? .clear), "\(how): word colour")
        }
    }

    /// The Format menu's new items do nothing while the Help window is in front, and act on the note once it is not.
    func testTheNewFormatItemsDoNothingWithTheHelpWindowInFront() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-check8-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        var settings = AppSettings(); settings.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: base.appendingPathComponent("Home")).save(settings)
        let m = AppModel(home: base.appendingPathComponent("Home"))
        let tv = try editor(m.editor)
        m.createNote("Keys", in: try XCTUnwrap(m.currentTab).id)
        let doc = Doc(paras: [Para(runs: [Run("words")])])
        m.editor.load(doc)
        tv.setSelectedRange(NSRange(location: 0, length: 5))
        m.showHelp()
        let help = try XCTUnwrap(Windows.window(key: Windows.helpKey))
        let kept = Windows.front
        defer { Windows.front = kept; help.close() }
        Windows.front = { help }
        for item in StyleKeys.marks + StyleKeys.styles { m.format(item.run) }
        XCTAssertEqual(m.editor.currentDoc(), doc, "nothing changed behind the Help window")
        Windows.front = { nil }
        for item in StyleKeys.marks + StyleKeys.styles where item.title != "Ordinary Text" { m.format(item.run); step() }
        XCTAssertEqual(m.editor.currentDoc().paras, [Para(kind: .heading(2), runs: [Run("words", highlight: true, strike: true)])])
    }

    func testTheBarFollowsTheInsertionPoint() throws {
        let c = EditorController()
        let tv = try editor(c)
        show(Doc(paras: [Para(kind: .heading(1), runs: [Run("Head")]), Para(kind: .heading(2), runs: [Run("Sub "), Run("lit", highlight: true)]),
                         Para(runs: [Run("plain "), Run("gone", strike: true)]), Para(kind: .bullet, runs: [Run("item")])]), in: c, tv)
        func check(_ word: String, _ offset: Int, heading: Int, highlight: Bool, strike: Bool, size: Double) {
            tv.setSelectedRange(NSRange(location: at(word, tv) + offset, length: 0)); step()
            XCTAssertEqual(c.state.heading, heading, word); XCTAssertEqual(c.state.highlight, highlight, word)
            XCTAssertEqual(c.state.strike, strike, word); XCTAssertEqual(c.state.size, size, word)
        }
        check("Head", 2, heading: 1, highlight: false, strike: false, size: 22.5)
        check("lit", 2, heading: 2, highlight: true, strike: false, size: 18.75)
        check("plain", 2, heading: 0, highlight: false, strike: false, size: 15)
        check("gone", 2, heading: 0, highlight: false, strike: true, size: 15)
        check("item", 2, heading: 0, highlight: false, strike: false, size: 15)
        check("Head", 0, heading: 1, highlight: false, strike: false, size: 22.5)
        XCTAssertEqual(FormatBar.styleName(c.state.heading), "Heading")
    }

    /// Highlighted words in a coloured table cell are seen as highlighted on every colour a cell can have, on screen
    /// and on paper: the yellow behind them is not the cell's own yellow, and the cell's words stay readable on it.
    /// (Found Dec 15 2026: on the Yellow cell the light yellow could hardly be told from the cell.)
    func testAHighlightShowsOnEveryCellColourOnScreenAndOnPaper() throws {
        func srgb(_ c: NSColor) -> NSColor { c.usingColorSpace(.sRGB)! }
        func luminance(_ c: NSColor) -> Double {
            func part(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * part(c.redComponent) + 0.7152 * part(c.greenComponent) + 0.0722 * part(c.blueComponent)
        }
        func contrast(_ a: NSColor, _ b: NSColor) -> Double { let x = luminance(a), y = luminance(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
        func distance(_ a: NSColor, _ b: NSColor) -> Double {
            let x = srgb(a), y = srgb(b)
            return sqrt(pow(Double(x.redComponent - y.redComponent), 2) + pow(Double(x.greenComponent - y.greenComponent), 2) + pow(Double(x.blueComponent - y.blueComponent), 2))
        }
        for hex in RichText.cellColors.map(\.hex) + ["#333333"] {
            let cell = try XCTUnwrap(RichText.color(hex: hex))
            let doc = Doc(paras: [Para(kind: .table(NoteTable(widths: [200], heights: [], rows: [[TableCell(paras: [Para(runs: [Run("some "), Run("lit", highlight: true)])], background: hex)]]))), Para()])
            let screen = RichText.attributed(doc, standard: TextStandard())
            let paper = try XCTUnwrap(NotePrinter.page(title: "T", place: "P", doc: doc, face: "", size: 15, pictureWidth: 320, pictures: nil, on: NotePrinter.paper()).textStorage)
            for (name, text) in [("screen", screen as NSAttributedString), ("paper", paper)] {
                let i = (text.string as NSString).range(of: "lit").location
                let ground = try XCTUnwrap(text.attribute(.backgroundColor, at: i, effectiveRange: nil) as? NSColor, "\(hex) \(name)")
                let words = try XCTUnwrap(text.attribute(.foregroundColor, at: i, effectiveRange: nil) as? NSColor)
                XCTAssertGreaterThan(distance(ground, cell), 0.3, "\(hex) \(name): the highlight can be told from the cell")
                XCTAssertGreaterThan(contrast(srgb(ground), srgb(words)), 4.5, "\(hex) \(name): the words are readable on it")
            }
        }
    }

    func testTheSmallestAndLargestScaleSaveTheSameText() throws {
        let c = EditorController()
        let tv = try editor(c)
        let doc = Doc(paras: [
            Para(kind: .heading(1), runs: [Run("Steps "), Run("now", italic: true, highlight: true)]), Para(kind: .heading(2), runs: [Run("Sub", strike: true)]),
            Para(runs: [Run("plain "), Run("lit", highlight: true), Run(" big", size: 22.5)]), Para(kind: .heading(2)), Para(runs: [Run("end")]),
        ])
        show(doc, in: c, tv)
        let markup = c.currentDoc().markup
        XCTAssertEqual(markup, doc.markup)
        for scale in [0.5, 3.0, 1.0] {
            c.setScale(scale)
            XCTAssertEqual(c.currentDoc().markup, markup, "scale \(scale)")
            tv.setSelectedRange(NSRange(location: at("Steps", tv) + 2, length: 0))
            type("x", in: tv)
            tv.deleteBackward(nil)
            XCTAssertEqual(c.currentDoc().markup, markup, "typed and deleted at scale \(scale)")
        }
        for st in [TextStandard(face: "Georgia", size: 13, scale: 0.5), TextStandard(face: "", size: 24, scale: 3.0), TextStandard()] {
            c.setStandard(st)
            XCTAssertEqual(c.currentDoc().markup, markup, "\(st)")
        }
    }

    func testTypingRightAfterAHighlightOrAStrikeContinuesIt() throws {
        let c = EditorController()
        let tv = try editor(c)
        show(Doc(paras: [Para(runs: [Run("a "), Run("lit", highlight: true), Run(" b "), Run("gone", strike: true)])]), in: c, tv)
        tv.setSelectedRange(NSRange(location: at("lit", tv) + 3, length: 0))
        XCTAssertTrue(c.state.highlight)
        type("X", in: tv)
        tv.setSelectedRange(NSRange(location: at("gone", tv) + 4, length: 0))
        XCTAssertTrue(c.state.strike)
        type("Y", in: tv)
        XCTAssertEqual(c.currentDoc().paras[0].runs, [Run("a "), Run("litX", highlight: true), Run(" b "), Run("goneY", strike: true)])
        // turned off for what is typed next
        c.toggleStrikethrough()
        XCTAssertFalse(c.state.strike)
        type("Z", in: tv)
        XCTAssertEqual(c.currentDoc().paras[0].runs.last, Run("Z"))
    }

    func testWordsFromAnotherAppAreDrawnAsTheyWillBeSaved() throws {
        let c = EditorController()
        let tv = try editor(c)
        show(Doc(paras: [Para(runs: [Run("start ")])]), in: c, tv)
        let pasted = NSAttributedString(string: "yellow words", attributes: [.backgroundColor: NSColor.yellow, .font: NSFont.systemFont(ofSize: 15), .strikethroughStyle: 1])
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([pasted])
        tv.setSelectedRange(NSRange(location: 6, length: 0))
        tv.paste(nil)
        let doc = c.currentDoc()
        // what is drawn is what is saved
        let drawn = try XCTUnwrap(tv.textStorage)
        let again = c.render(doc)
        XCTAssertEqual(drawn.string, again.string)
        let i = at("yellow", tv)
        XCTAssertEqual(drawn.attribute(.backgroundColor, at: i, effectiveRange: nil) != nil, again.attribute(.backgroundColor, at: i, effectiveRange: nil) != nil, "background drawn vs saved: \(doc.paras[0].runs)")
        XCTAssertEqual(drawn.attribute(.strikethroughStyle, at: i, effectiveRange: nil) as? Int, again.attribute(.strikethroughStyle, at: i, effectiveRange: nil) as? Int)
    }

    func testHighlightOverALinkAndAnAttachedFile() throws {
        let c = EditorController()
        let tv = try editor(c)
        let doc = Doc(paras: [Para(runs: [Run("see "), Run("site", highlight: true, link: "https://example.com"), Run(" and "), Run("pic.png", highlight: true, link: "attachments/pic.png"), Run(" end", highlight: true)])])
        show(doc, in: c, tv)
        XCTAssertEqual(c.currentDoc(), doc.tidied)
        tv.setSelectedRange(NSRange(location: 0, length: (tv.string as NSString).length))
        c.toggleHighlight()   // on for all (some were off)
        XCTAssertTrue(c.currentDoc().paras[0].runs.allSatisfy(\.highlight), "\(c.currentDoc().paras[0].runs)")
        c.toggleHighlight()
        XCTAssertTrue(c.currentDoc().paras[0].runs.allSatisfy { !$0.highlight })
    }
}
