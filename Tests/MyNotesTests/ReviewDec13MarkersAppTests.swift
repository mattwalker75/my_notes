// One group of tests per finding of the Dec 13 2026 review that is about the marks at the start of a list item
// (the bullet, the box, the number) and the line across the page: what is drawn must be what is saved.
import XCTest
import AppKit
import SwiftUI
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class ReviewDec13MarkersAppTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws { windows.forEach { $0.close() }; windows = [] }

    /// The editor as the app makes it, in a window (never shown), so there is Undo.
    private func editor(_ controller: EditorController) throws -> NoteTextView {
        let scroll = NoteEditorView.makeScrollView(controller: controller)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = scroll
        windows.append(w)
        return try XCTUnwrap(scroll.documentView as? NoteTextView)
    }

    /// Shows a note and forgets what could be undone (in a test everything counts as one event, so as one step).
    private func show(_ doc: Doc, in c: EditorController, _ tv: NoteTextView) {
        c.load(doc)
        tv.undoManager?.removeAllActions()
    }

    /// What is on screen is what would be saved: the note read back and drawn again gives the very same characters.
    private func assertShownIsSaved(_ tv: NoteTextView, _ c: EditorController, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(c.render(c.currentDoc()).string, tv.string, "what is drawn is not what would be saved. \(message)", file: file, line: line)
    }

    /// As a key typed by hand arrives.
    private func type(_ words: String, in tv: NoteTextView) { tv.insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0)) }

    // MARK: - A line joined onto the list item below it

    /// Found: deleting the line break in front of a list item (forward Delete at the end of the line above, or
    /// typing over a selection that ends with the line break) left the item's bullet, box or number in the middle
    /// of the joined line. It was drawn there, but it was not saved: the note file had neither the mark nor the item.
    func testJoiningALineOntoTheItemBelowTakesThatItemsMarkAway() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)

        // forward Delete at the end of the line above a ticked box
        let shopping = Doc(paras: [Para(runs: [Run("Shopping")]), Para(kind: .check(true), runs: [Run("Milk")])])
        show(shopping, in: c, tv)
        let before = tv.string
        tv.setSelectedRange(NSRange(location: 8, length: 0))
        tv.deleteForward(nil)
        XCTAssertEqual(tv.string, "ShoppingMilk", "no box is left in the middle of the line")
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 8, length: 0), "the insertion point is where the two lines met")
        XCTAssertEqual(c.currentDoc().markup, "ShoppingMilk")
        assertShownIsSaved(tv, c)
        undo.undo()
        XCTAssertEqual(tv.string, before, "one Undo gives back exactly the earlier text")
        XCTAssertEqual(c.currentDoc(), shopping, "the box and its tick with it")
        undo.redo()
        XCTAssertEqual(tv.string, "ShoppingMilk")
        XCTAssertEqual(c.currentDoc().markup, "ShoppingMilk")
        undo.undo()
        XCTAssertEqual(c.currentDoc(), shopping)

        // a whole line chosen with its line break, and typed over
        let bullets = Doc(paras: [Para(kind: .bullet, runs: [Run("one")]), Para(kind: .bullet, runs: [Run("two")])])
        show(bullets, in: c, tv)
        tv.setSelectedRange(NSRange(location: 0, length: NSMaxRange(tv.paragraph(at: 0))))
        type("x", in: tv)
        XCTAssertEqual(tv.string, "xtwo", "no bullet is left after the x")
        XCTAssertEqual(c.currentDoc().markup, "xtwo")
        assertShownIsSaved(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc(), bullets, "one Undo gives back both items")

        // the same with a letter that takes two keys (an accent: the first key is shown while the second is waited
        // for, and nothing else in the text may change meanwhile)
        show(bullets, in: c, tv)
        tv.setSelectedRange(NSRange(location: 0, length: NSMaxRange(tv.paragraph(at: 0))))
        tv.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(tv.string, "´•\ttwo", "while the accent waits for its letter the text is left alone")
        type("é", in: tv)
        XCTAssertEqual(tv.string, "étwo")
        XCTAssertEqual(c.currentDoc().markup, "étwo")
        assertShownIsSaved(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc(), bullets)

        // a numbered item joined onto the words above it: no number stays behind
        let numbered = Doc(paras: [Para(kind: .number, runs: [Run("one")]), Para(runs: [Run("words")]), Para(kind: .number, runs: [Run("two")])])
        show(numbered, in: c, tv)
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).range(of: "words").location + 5, length: 0))
        tv.deleteForward(nil)
        XCTAssertEqual(c.currentDoc().markup, "1. one\nwordstwo")
        assertShownIsSaved(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc(), numbered)

        // the line above a line across the page: the line goes, as it does with Backspace on the line itself
        let ruled = Doc(paras: [Para(runs: [Run("Shopping")]), Para(kind: .rule), Para(runs: [Run("after")])])
        show(ruled, in: c, tv)
        tv.setSelectedRange(NSRange(location: 8, length: 0))
        tv.deleteForward(nil)
        XCTAssertEqual(c.currentDoc().markup, "Shopping\nafter")
        assertShownIsSaved(tv, c)
        undo.undo()
        XCTAssertEqual(c.currentDoc(), ruled, "one Undo gives the line across the page back")

        // an empty line above an item: deleting it leaves the item an item
        let gap = Doc(paras: [Para(), Para(kind: .check(true), runs: [Run("Milk")])])
        show(gap, in: c, tv)
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.deleteForward(nil)
        XCTAssertEqual(c.currentDoc(), Doc(paras: [Para(kind: .check(true), runs: [Run("Milk")])]))
        assertShownIsSaved(tv, c)
    }

    // MARK: - Typing with the insertion point in front of an item's mark

    /// Words on a pasteboard of their own, as another app would put them there (the Mac's clipboard is left alone).
    private func pasteboard(_ words: String) -> NSPasteboard {
        let pb = NSPasteboard(name: NSPasteboard.Name("mynotes-test-\(UUID().uuidString)"))
        pb.clearContents(); pb.setString(words, forType: .string)
        return pb
    }

    /// Puts words on the clipboard as another app would, and puts back everything that was there afterwards.
    private func withClipboard(_ words: String, _ body: () throws -> Void) rethrows {
        let pb = NSPasteboard.general
        let before: [[(NSPasteboard.PasteboardType, Data)]] = (pb.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        pb.clearContents(); pb.setString(words, forType: .string)
        defer {
            pb.clearContents()
            pb.writeObjects(before.map { kinds in
                let item = NSPasteboardItem()
                for (type, data) in kinds { item.setData(data, forType: type) }
                return item
            })
        }
        try body()
    }

    /// Found: the insertion point can stand in front of a bullet, box or number (⌘←, an arrow key, a click on the
    /// mark) or between the mark and the gap after it. What was typed there went in front of the mark: the line
    /// still showed its mark, in the middle, but was saved as plain words run together.
    func testWhatIsTypedInFrontOfAnItemsMarkGoesToTheStartOfItsWords() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        for kind in [ParaKind.bullet, .number, .check(true)] {
            let item = Doc(paras: [Para(runs: [Run("above")]), Para(kind: kind, runs: [Run("Milk")])])
            // in front of the mark (where ⌘← puts the insertion point), and between the mark and its gap
            for offset in [0, 1] {
                show(item, in: c, tv)
                let start = tv.paragraph(at: (tv.string as NSString).length).location
                tv.setSelectedRange(NSRange(location: start + offset, length: 0))
                type("A", in: tv)
                XCTAssertEqual(c.currentDoc().paras.last, Para(kind: kind, runs: [Run("AMilk")]), "\(kind), typed \(offset) in: the item is still an item, the letter starts its words")
                XCTAssertEqual(tv.selectedRange(), NSRange(location: start + 3, length: 0), "the insertion point is after the letter")
                assertShownIsSaved(tv, c, "\(kind), typed \(offset) in")
                undo.undo()
                XCTAssertEqual(c.currentDoc(), item, "Undo takes the letter away again")
            }
            // an accent typed with two keys (the first is shown while the second is waited for)
            show(item, in: c, tv)
            let start = tv.paragraph(at: (tv.string as NSString).length).location
            tv.setSelectedRange(NSRange(location: start, length: 0))
            tv.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            type("é", in: tv)
            XCTAssertEqual(c.currentDoc().paras.last, Para(kind: kind, runs: [Run("éMilk")]), "\(kind): a letter with an accent")
            assertShownIsSaved(tv, c, "\(kind), a letter with an accent")

            // words pasted from another app, and words dropped from another app
            show(item, in: c, tv)
            tv.setSelectedRange(NSRange(location: start, length: 0))
            withClipboard("Oat ") { tv.paste(nil) }
            XCTAssertEqual(c.currentDoc().paras.last, Para(kind: kind, runs: [Run("Oat Milk")]), "\(kind): pasted words")
            assertShownIsSaved(tv, c, "\(kind), pasted words")
            XCTAssertEqual(tv.textStorage?.attribute(.foregroundColor, at: start + 2, effectiveRange: nil) as? NSColor, NSColor.labelColor, "\(kind): pasted words are not grey like the mark")
            undo.undo()
            XCTAssertEqual(c.currentDoc(), item, "\(kind): one Undo takes the pasted words away and leaves the item")
            // (right after the mark, where a click at the start of the words puts the insertion point: the pasted
            // words came in as more of the mark, and were not saved)
            show(item, in: c, tv)
            tv.setSelectedRange(NSRange(location: start + 2, length: 0))
            withClipboard("Oat ") { tv.paste(nil) }
            XCTAssertEqual(c.currentDoc().paras.last, Para(kind: kind, runs: [Run("Oat Milk")]), "\(kind): words pasted at the start of the item's words")
            assertShownIsSaved(tv, c, "\(kind), words pasted at the start of the item's words")
            show(item, in: c, tv)
            tv.setSelectedRange(NSRange(location: start + 1, length: 0))
            withClipboard("see https://example.com ") { tv.paste(nil) }
            XCTAssertEqual(c.currentDoc().paras.last, Para(kind: kind, runs: [Run("see "), Run("https://example.com", link: "https://example.com"), Run(" Milk")]), "\(kind): pasted words with an address")
            assertShownIsSaved(tv, c, "\(kind), pasted words with an address")
            show(item, in: c, tv)
            tv.setSelectedRange(NSRange(location: start, length: 0))
            XCTAssertTrue(tv.readSelection(from: pasteboard("Soya "), type: .string))
            XCTAssertEqual(c.currentDoc().paras.last, Para(kind: kind, runs: [Run("Soya Milk")]), "\(kind): dropped words")
            assertShownIsSaved(tv, c, "\(kind), dropped words")
        }

        // after the mark nothing has changed: the letter goes where the insertion point is
        show(Doc(paras: [Para(kind: .bullet, runs: [Run("Milk")])]), in: c, tv)
        tv.setSelectedRange(NSRange(location: 4, length: 0))
        type("A", in: tv)
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .bullet, runs: [Run("MiAlk")])])

        // on a line across the page, pasted and dropped words go into a new paragraph after the line, as typed ones do
        let ruled = Doc(paras: [Para(runs: [Run("above")]), Para(kind: .rule), Para(runs: [Run("below")])])
        for offset in [0, 1] {
            show(ruled, in: c, tv)
            tv.setSelectedRange(NSRange(location: 6 + offset, length: 0))
            withClipboard("pasted") { tv.paste(nil) }
            XCTAssertEqual(c.currentDoc().markup, "above\n---\npasted\nbelow", "pasted \(offset) in")
            assertShownIsSaved(tv, c, "a line across the page, pasted \(offset) in")
            undo.undo()
            XCTAssertEqual(c.currentDoc(), ruled, "one Undo takes the paste back and leaves the line")
            show(ruled, in: c, tv)
            tv.setSelectedRange(NSRange(location: 6 + offset, length: 0))
            XCTAssertTrue(tv.readSelection(from: pasteboard("dropped"), type: .string))
            XCTAssertEqual(c.currentDoc().markup, "above\n---\ndropped\nbelow", "dropped \(offset) in")
            assertShownIsSaved(tv, c, "a line across the page, dropped \(offset) in")
        }
    }

    // MARK: - A link, a file or copied text put in with the insertion point in front of an item's mark

    /// Found: a note dragged from the folder tree, or a file, dropped on the left half of a bullet, box or number
    /// (or text copied in the app pasted after ⌘←) went in front of the mark, and the mark was then taken away as
    /// if it had strayed: the item stopped being an item, a ticked box lost its tick, a line across the page was
    /// gone altogether.
    func testALinkPutInFrontOfAnItemsMarkGoesToTheStartOfItsWordsAndTheMarkStays() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        let link = Run("Rollback plan", link: Doc.noteLink("abc123"))
        for kind in [ParaKind.check(true), .bullet, .number] {
            let item = Doc(paras: [Para(runs: [Run("above")]), Para(kind: kind, runs: [Run("Pay rent")])])
            for offset in [0, 1] {
                // a note dropped there (this is what the drop calls, with the insertion point where the drop was)
                show(item, in: c, tv)
                tv.setSelectedRange(NSRange(location: 6 + offset, length: 0))
                c.insertNoteLink("abc123", name: "Rollback plan")
                XCTAssertEqual(c.currentDoc().paras.last, Para(kind: kind, runs: [link, Run("Pay rent")]), "\(kind), a note dropped \(offset) in: the item keeps its mark")
                assertShownIsSaved(tv, c, "\(kind), a note dropped \(offset) in")
                undo.undo()
                XCTAssertEqual(c.currentDoc(), item, "one Undo takes the link away again")
                // a file dropped there
                show(item, in: c, tv)
                tv.setSelectedRange(NSRange(location: 6 + offset, length: 0))
                c.insertFiles(["a.pdf"])
                XCTAssertEqual(c.currentDoc().paras.last, Para(kind: kind, runs: [Run("a.pdf", link: Doc.attachmentLink("a.pdf")), Run(" Pay rent")]), "\(kind), a file dropped \(offset) in")
                assertShownIsSaved(tv, c, "\(kind), a file dropped \(offset) in")
                // words copied in the app and pasted there
                show(item, in: c, tv)
                tv.setSelectedRange(NSRange(location: 6 + offset, length: 0))
                tv.pasteDoc(Doc(paras: [Para(runs: [Run("First ", bold: true)])]))
                XCTAssertEqual(c.currentDoc().paras.last, Para(kind: kind, runs: [Run("First ", bold: true), Run("Pay rent")]), "\(kind), copied words pasted \(offset) in")
                assertShownIsSaved(tv, c, "\(kind), copied words pasted \(offset) in")
            }
        }

        // on a line across the page: the line stays, and what is put in goes into a new paragraph after it
        let ruled = Doc(paras: [Para(runs: [Run("above")]), Para(kind: .rule), Para(runs: [Run("below")])])
        for offset in [0, 1] {
            show(ruled, in: c, tv)
            tv.setSelectedRange(NSRange(location: 6 + offset, length: 0))
            c.insertNoteLink("abc123", name: "Rollback plan")
            XCTAssertEqual(c.currentDoc().paras, [Para(runs: [Run("above")]), Para(kind: .rule), Para(runs: [link]), Para(runs: [Run("below")])], "a note dropped \(offset) in")
            assertShownIsSaved(tv, c, "a line across the page, a note dropped \(offset) in")
            undo.undo()
            XCTAssertEqual(c.currentDoc(), ruled, "one Undo takes the link away and leaves the line")
            show(ruled, in: c, tv)
            tv.setSelectedRange(NSRange(location: 6 + offset, length: 0))
            tv.pasteDoc(Doc(paras: [Para(kind: .bullet, runs: [Run("one")]), Para(kind: .bullet, runs: [Run("two")])]))
            XCTAssertEqual(c.currentDoc().markup, "above\n---\n- one\n- two\nbelow", "copied items pasted \(offset) in")
            assertShownIsSaved(tv, c, "a line across the page, copied items pasted \(offset) in")
        }
    }

    /// Found when the fixes above were checked: whole lines (copied with their line break) pasted, dropped or moved
    /// with the insertion point in front of an item's mark went in after the mark. The first of them took the item's
    /// mark, and the item's own words were left a plain line: copying a list item and pasting it at the start of the
    /// next one (⌘←, ⌘V) turned that next item into plain text. Whole lines go in above the item, as they did before.
    func testWholeLinesPutInFrontOfAnItemsMarkGoInAboveTheItem() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        let ns = { tv.string as NSString }
        for kind in [ParaKind.bullet, .check(true), .number] {
            let list = Doc(paras: [Para(runs: [Run("above")]), Para(kind: kind, runs: [Run("one")]), Para(kind: kind, runs: [Run("two")]), Para(kind: kind, runs: [Run("three")])])
            for offset in [0, 1] {
                // the "one" line copied with its line break, pasted in front of the "two" line's mark
                show(list, in: c, tv)
                let one = tv.paragraph(at: 6)
                let copied = RichText.doc(from: try XCTUnwrap(tv.textStorage).attributedSubstring(from: one), standard: tv.standard)
                tv.setSelectedRange(NSRange(location: NSMaxRange(one) + offset, length: 0))
                tv.pasteDoc(copied)
                XCTAssertEqual(c.currentDoc(), Doc(paras: [list.paras[0], list.paras[1], list.paras[1], list.paras[2], list.paras[3]]), "\(kind), a copied line pasted \(offset) in: the item it went in front of is still an item")
                assertShownIsSaved(tv, c, "\(kind), a copied line pasted \(offset) in")
                undo.undo()
                XCTAssertEqual(c.currentDoc(), list, "\(kind): one Undo takes the pasted line back")

                // lines of words from another app, pasted and dropped there
                show(list, in: c, tv)
                tv.setSelectedRange(NSRange(location: NSMaxRange(tv.paragraph(at: 6)) + offset, length: 0))
                withClipboard("x\ny\n") { tv.paste(nil) }
                XCTAssertEqual(c.currentDoc(), Doc(paras: [list.paras[0], list.paras[1], Para(runs: [Run("x")]), Para(runs: [Run("y")]), list.paras[2], list.paras[3]]), "\(kind), lines of words pasted \(offset) in")
                assertShownIsSaved(tv, c, "\(kind), lines of words pasted \(offset) in")
                show(list, in: c, tv)
                tv.setSelectedRange(NSRange(location: NSMaxRange(tv.paragraph(at: 6)) + offset, length: 0))
                XCTAssertTrue(tv.readSelection(from: pasteboard("x\ny\n"), type: .string))
                XCTAssertEqual(c.currentDoc(), Doc(paras: [list.paras[0], list.paras[1], Para(runs: [Run("x")]), Para(runs: [Run("y")]), list.paras[2], list.paras[3]]), "\(kind), lines of words dropped \(offset) in")
                assertShownIsSaved(tv, c, "\(kind), lines of words dropped \(offset) in")
            }
            // the "one" line dragged to the start of the "three" line
            show(list, in: c, tv)
            tv.setSelectedRange(tv.paragraph(at: 6))
            XCTAssertTrue(try drop(in: tv, at: tv.paragraph(at: ns().range(of: "three").location).location))
            XCTAssertEqual(c.currentDoc(), Doc(paras: [list.paras[0], list.paras[2], list.paras[1], list.paras[3]]), "\(kind): a line moved in front of another item")
            assertShownIsSaved(tv, c, "\(kind), a line moved")
            undo.undo()
            XCTAssertEqual(c.currentDoc(), list)
        }
        // the same in front of a line across the page: the lines go in above it, and the line stays
        let ruled = Doc(paras: [Para(runs: [Run("above")]), Para(kind: .rule), Para(runs: [Run("below")])])
        show(ruled, in: c, tv)
        tv.setSelectedRange(NSRange(location: 6, length: 0))
        withClipboard("x\n") { tv.paste(nil) }
        XCTAssertEqual(c.currentDoc().markup, "above\nx\n---\nbelow")
        assertShownIsSaved(tv, c, "a line of words in front of a line across the page")
    }

    /// Found when the fixes above were checked: words of several lines dropped from another app right behind an
    /// item's mark come in with the mark's look. The first line was made ordinary words again, but every further
    /// line was still taken for a mark: it was shown, grey, and left out when the note was saved.
    func testEveryLineOfWordsDroppedRightBehindAMarkIsSaved() throws {
        let c = EditorController()
        let tv = try editor(c)
        for kind in [ParaKind.bullet, .check(false), .number] {
            let list = Doc(paras: [Para(kind: kind, runs: [Run("Milk")]), Para(kind: kind, runs: [Run("Bread")])])
            show(list, in: c, tv)
            tv.setSelectedRange(NSRange(location: 2, length: 0))
            XCTAssertTrue(tv.readSelection(from: pasteboard("Oat\nor soya "), type: .string))
            XCTAssertEqual(c.currentDoc(), Doc(paras: [Para(kind: kind, runs: [Run("Oat")]), Para(runs: [Run("or soya Milk")]), list.paras[1]]), "\(kind): both lines are kept")
            assertShownIsSaved(tv, c, "\(kind), two lines dropped behind the mark")
            XCTAssertEqual(tv.textStorage?.attribute(.foregroundColor, at: (tv.string as NSString).range(of: "or soya").location, effectiveRange: nil) as? NSColor, NSColor.labelColor, "\(kind): the second line is not grey like a mark")

            show(list, in: c, tv)
            tv.setSelectedRange(NSRange(location: 2, length: 0))
            XCTAssertTrue(tv.readSelection(from: pasteboard("one\n• two\nthree\n"), type: .string))
            XCTAssertEqual(c.currentDoc().paras.prefix(4), [Para(kind: kind, runs: [Run("one")]), Para(runs: [Run("• two")]), Para(runs: [Run("three")]), Para(runs: [Run("Milk")])], "\(kind): a line that starts with a bullet sign is kept as words")
            assertShownIsSaved(tv, c, "\(kind), three lines dropped behind the mark")
        }
    }

    // MARK: - A second mark right behind an item's own

    /// How many characters the mark at the start of the paragraph at `location` takes (a bullet, box or number and
    /// the gap after it are two).
    private func markLength(_ tv: NoteTextView, at location: Int) -> Int { tv.marker(in: tv.paragraph(at: location))?.length ?? 0 }

    /// Found: a whole item copied with its mark and pasted into a new, empty item of the same kind left two marks
    /// at the start of the line — two bullets, two boxes, or two numbers of which the second never changed. A mark
    /// of another kind was taken out as it should be; one of the same kind ran together with the item's own and
    /// was missed.
    func testAMarkPastedRightBehindAnItemsOwnMarkOfTheSameKindIsTakenOut() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        for kind in [ParaKind.number, .bullet, .check(false)] {
            let list = Doc(paras: [Para(kind: kind, runs: [Run("Milk")]), Para(kind: kind, runs: [Run("Bread")])])
            show(list, in: c, tv)
            // what Copy takes for the whole "Bread" line, its mark included
            let bread = tv.paragraph(at: (tv.string as NSString).length)
            let copied = RichText.doc(from: try XCTUnwrap(tv.textStorage).attributedSubstring(from: bread), standard: tv.standard)
            XCTAssertEqual(copied, Doc(paras: [Para(kind: kind, runs: [Run("Bread")])]))
            // Return at the end makes a new, empty item; the copied line is pasted into it
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            tv.insertNewline(nil)
            let withEmpty = c.currentDoc()
            undo.removeAllActions()
            tv.pasteDoc(copied)
            let third = tv.paragraph(at: (tv.string as NSString).length)
            XCTAssertEqual(markLength(tv, at: third.location), 2, "\(kind): the new item has one mark, not two")
            XCTAssertEqual((tv.string as NSString).substring(with: third), (tv.string as NSString).substring(with: tv.paragraph(at: bread.location)).replacingOccurrences(of: "\n", with: ""),
                           "\(kind): the pasted line reads like the line it was copied from")
            XCTAssertEqual(c.currentDoc(), Doc(paras: list.paras + [Para(kind: kind, runs: [Run("Bread")])]))
            assertShownIsSaved(tv, c, "\(kind)")
            undo.undo()
            XCTAssertEqual(c.currentDoc(), withEmpty, "\(kind): one Undo takes the paste back")
            assertShownIsSaved(tv, c, "\(kind), after Undo")

            // an empty item joined onto the item below it (forward Delete at its end): one mark, not two
            let gap = Doc(paras: [Para(kind: kind), Para(kind: kind, runs: [Run("Milk")])])
            show(gap, in: c, tv)
            tv.setSelectedRange(NSRange(location: 2, length: 0))
            tv.deleteForward(nil)
            XCTAssertEqual(markLength(tv, at: 0), 2, "\(kind): the joined item has one mark, not two")
            XCTAssertEqual(c.currentDoc(), Doc(paras: [Para(kind: kind, runs: [Run("Milk")])]))
            assertShownIsSaved(tv, c, "\(kind), an empty item joined onto the next")
            undo.undo()
            XCTAssertEqual(c.currentDoc(), gap)

            // words from another app pasted right behind the mark are words, whatever is in them: nothing of them
            // is taken for a second mark and thrown away
            show(list, in: c, tv)
            tv.setSelectedRange(NSRange(location: 2, length: 0))
            withClipboard("• Oat\tor soya ") { tv.paste(nil) }
            XCTAssertEqual(c.currentDoc().paras.first, Para(kind: kind, runs: [Run("• Oat\tor soya Milk")]), "\(kind): every pasted character is kept")
            XCTAssertEqual(markLength(tv, at: 0), 2)
            assertShownIsSaved(tv, c, "\(kind), words pasted right behind the mark")
        }
    }

    // MARK: - Switching a list off when a line across the page is among the chosen lines

    /// Found: with a line across the page among the chosen lines, the Bullets, Numbers and Checklist buttons could
    /// not turn a list back into plain text. The line is never a list item, so the button took the lines for "not
    /// all items yet" and made every item what it already was: nothing happened, however often it was pressed.
    func testAListWithALineAcrossThePageInItCanBeSwitchedOff() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        func all() { tv.setSelectedRange(NSRange(location: 0, length: (tv.string as NSString).length)) }
        let plain = Doc(paras: [Para(runs: [Run("one")]), Para(kind: .rule), Para(runs: [Run("two")])])
        for (kind, press) in [(ParaKind.bullet, c.toggleBullets), (.number, c.toggleNumbers), (.check(false), c.toggleChecklist)] {
            let list = Doc(paras: [Para(kind: kind, runs: [Run("one")]), Para(kind: .rule), Para(kind: kind, runs: [Run("two")])])
            show(list, in: c, tv)
            all(); press()
            XCTAssertEqual(c.currentDoc(), plain, "\(kind): both items are plain text again, the line is left alone")
            assertShownIsSaved(tv, c, "\(kind), switched off")
            undo.undo()
            XCTAssertEqual(c.currentDoc(), list, "\(kind): one Undo brings the list back")
            // and on again: pressed with plain lines and a line across the page chosen, it makes the list
            show(plain, in: c, tv)
            all(); press()
            XCTAssertEqual(c.currentDoc(), list, "\(kind): switched on")
        }
        // ticked boxes count as a checklist too, and a list of another kind is changed, not switched off
        show(Doc(paras: [Para(kind: .check(true), runs: [Run("one")]), Para(kind: .rule), Para(kind: .check(false), runs: [Run("two")])]), in: c, tv)
        all(); c.toggleChecklist()
        XCTAssertEqual(c.currentDoc(), plain)
        show(Doc(paras: [Para(kind: .bullet, runs: [Run("one")]), Para(kind: .rule), Para(kind: .bullet, runs: [Run("two")])]), in: c, tv)
        all(); c.toggleNumbers()
        XCTAssertEqual(c.currentDoc(), Doc(paras: [Para(kind: .number, runs: [Run("one")]), Para(kind: .rule), Para(kind: .number, runs: [Run("two")])]))
        // a line across the page alone is never made anything else
        let line = Doc(paras: [Para(runs: [Run("one")]), Para(kind: .rule), Para(runs: [Run("two")])])
        show(line, in: c, tv)
        tv.setSelectedRange(NSRange(location: 4, length: 0)); c.toggleBullets()
        XCTAssertEqual(c.currentDoc(), line)
    }

    // MARK: - A link or a file put in at the start of a table cell or a column

    /// Found: a link or an attached file put in at the very start of a table cell came in with the look of an
    /// ordinary paragraph, and the first character of a paragraph decides the look of all of it: the cell fell out
    /// of its table, and the table was torn in two. The same took a column's paragraph out of the things side by
    /// side, and a centred line was no longer centred.
    func testALinkOrFilePutInAtTheStartOfATableCellStaysInTheCell() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        let link = Run("site", link: "https://example.com")
        let files = [Run("a.pdf", link: Doc.attachmentLink("a.pdf")), Run(" ")]

        // an empty table: every cell is one empty line, the first one at 0, the first of the second row at 2
        let table = Doc(paras: [Para(kind: .table(NoteTable(rows: 2, columns: 2))), Para()])
        func withCell(_ row: Int, _ column: Int, _ runs: [Run]) -> Doc {
            var t = NoteTable(rows: 2, columns: 2)
            t.rows[row][column] = TableCell(paras: [Para(runs: runs)])
            return Doc(paras: [Para(kind: .table(t)), Para()])
        }
        show(table, in: c, tv)
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        c.insertLink(name: "site", target: "https://example.com")
        XCTAssertEqual(c.currentDoc(), withCell(0, 0, [link]), "the link is in the first cell, and the table is whole")
        assertShownIsSaved(tv, c, "a link in the first cell")
        undo.undo()
        XCTAssertEqual(c.currentDoc(), table, "one Undo takes the link back")

        show(table, in: c, tv)
        tv.setSelectedRange(NSRange(location: 2, length: 0))
        c.insertFiles(["a.pdf"])
        XCTAssertEqual(c.currentDoc(), withCell(1, 0, files), "the file is in the second row's first cell, and the table is not torn in two")
        assertShownIsSaved(tv, c, "a file in a cell in the middle")

        // a column of things side by side, at the start of its words
        let side = Doc(paras: [Para(kind: .columns(SideBySide(widths: [150, 150], columns: [[Para(runs: [Run("left")])], [Para(runs: [Run("right")])]]))), Para()])
        show(side, in: c, tv)
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        c.insertLink(name: "site", target: "https://example.com")
        XCTAssertEqual(c.currentDoc(), Doc(paras: [Para(kind: .columns(SideBySide(widths: [150, 150], columns: [[Para(runs: [link, Run("left")])], [Para(runs: [Run("right")])]]))), Para()]),
                       "the link is in the first column, and the columns stay side by side")
        assertShownIsSaved(tv, c, "a link in a column")

        // a centred line stays centred
        let centred = Doc(paras: [Para(align: .center, runs: [Run("words")])])
        show(centred, in: c, tv)
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        c.insertLink(name: "site", target: "https://example.com")
        XCTAssertEqual(c.currentDoc(), Doc(paras: [Para(align: .center, runs: [link, Run("words")])]))

        // a list item pasted (without its line break) at the start of a plain line still makes the line an item
        show(Doc(paras: [Para(runs: [Run("above")]), Para()]), in: c, tv)
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.pasteDoc(Doc(paras: [Para(kind: .bullet, indent: 1, runs: [Run("Bread")])]))
        XCTAssertEqual(c.currentDoc(), Doc(paras: [Para(runs: [Run("above")]), Para(kind: .bullet, indent: 1, runs: [Run("Bread")])]))
        assertShownIsSaved(tv, c, "a list item pasted into a plain line")
    }

    // MARK: - Text dragged from the note onto the same note

    /// Found: words dragged to another place in the same note went through what is written for other apps, where a
    /// list item's number and box are spelled out as characters, and a word at the start of an item took the
    /// item's number with it. A word moved from "2. Bread" arrived as "2.", a gap and "Bread" typed into the text, a
    /// number that never changed again; whole checkbox lines arrived as typed boxes that could not be ticked.
    func testTextDraggedWithinTheNoteMovesAsWhatItIs() throws {
        let c = EditorController()
        let tv = try editor(c)
        let undo = try XCTUnwrap(tv.undoManager)
        let ns = { tv.string as NSString }

        // a word at the start of a numbered item, dropped at the end of the last item
        let list = Doc(paras: [Para(kind: .number, runs: [Run("Milk")]), Para(kind: .number, runs: [Run("Bread")]), Para(kind: .number, runs: [Run("Eggs")])])
        show(list, in: c, tv)
        tv.setSelectedRange(ns().range(of: "Bread"))
        let moved = Doc(paras: [Para(kind: .number, runs: [Run("Milk")]), Para(kind: .number), Para(kind: .number, runs: [Run("EggsBread")])])
        XCTAssertTrue(try drop(in: tv, at: ns().length))
        XCTAssertEqual(c.currentDoc(), moved, "the word moved, without the number; the item it left is an empty item")
        XCTAssertEqual(ns().substring(with: tv.selectedRange()), "Bread", "what was moved is chosen, where it landed")
        assertShownIsSaved(tv, c, "a word moved to another item")
        undo.undo()
        XCTAssertEqual(c.currentDoc(), list, "one Undo puts it back")
        assertShownIsSaved(tv, c, "after Undo")
        undo.redo()
        XCTAssertEqual(c.currentDoc(), moved)

        // with Option held it is copied, and the item it came from keeps it
        show(list, in: c, tv)
        tv.setSelectedRange(ns().range(of: "Bread"))
        XCTAssertTrue(try drop(in: tv, at: ns().length, copying: true))
        XCTAssertEqual(c.currentDoc(), Doc(paras: [list.paras[0], list.paras[1], Para(kind: .number, runs: [Run("EggsBread")])]))

        // dropped on itself: nothing changes
        show(list, in: c, tv)
        tv.setSelectedRange(ns().range(of: "Bread"))
        XCTAssertFalse(try drop(in: tv, at: ns().range(of: "Bread").location + 2))
        XCTAssertEqual(c.currentDoc(), list)

        // whole checkbox lines, dropped at the start of a line further down: still boxes, ticked as they were
        let boxes = Doc(paras: [Para(kind: .check(true), runs: [Run("Paid")]), Para(kind: .check(false), runs: [Run("Not yet")]), Para(runs: [Run("middle")]), Para(runs: [Run("end")])])
        show(boxes, in: c, tv)
        tv.setSelectedRange(NSRange(location: 0, length: ns().range(of: "middle").location))
        XCTAssertTrue(try drop(in: tv, at: ns().range(of: "end").location))
        XCTAssertEqual(c.currentDoc(), Doc(paras: [boxes.paras[2], boxes.paras[0], boxes.paras[1], boxes.paras[3]]), "the two boxes moved as boxes")
        assertShownIsSaved(tv, c, "checkbox lines moved")
        undo.undo()
        XCTAssertEqual(c.currentDoc(), boxes)

        // other apps still get the numbers spelled out
        show(list, in: c, tv)
        tv.setSelectedRange(ns().range(of: "Bread"))
        let pb = NSPasteboard(name: NSPasteboard.Name("MyNotesTests-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        pb.clearContents()
        XCTAssertTrue(tv.writeSelection(to: pb, types: [.string]))
        XCTAssertEqual(pb.string(forType: .string), "2.\tBread")
    }

    /// Found when the fix above was checked: as the source of a drag the text view offers Copy and "Generic", not
    /// Move (asked, it answers Copy and Generic both inside the app and outside it; Option held leaves Copy alone).
    /// The drop took "no Move offered" for Option held, so a word dragged with no key held was copied, and the
    /// words stayed where they were as well.
    func testTextDraggedWithNoKeyHeldMoves() throws {
        let c = EditorController()
        let tv = try editor(c)
        let ns = { tv.string as NSString }
        let list = Doc(paras: [Para(kind: .number, runs: [Run("Milk")]), Para(kind: .number, runs: [Run("Bread")]), Para(kind: .number, runs: [Run("Eggs")])])
        show(list, in: c, tv)
        tv.setSelectedRange(ns().range(of: "Bread"))
        XCTAssertTrue(try drop(in: tv, at: ns().length, mask: [.copy, .generic]))
        XCTAssertEqual(c.currentDoc(), Doc(paras: [list.paras[0], Para(kind: .number), Para(kind: .number, runs: [Run("EggsBread")])]), "with no key held the word is moved")
        // Option held: only Copy is offered, and the word is copied
        show(list, in: c, tv)
        tv.setSelectedRange(ns().range(of: "Bread"))
        XCTAssertTrue(try drop(in: tv, at: ns().length, mask: [.copy]))
        XCTAssertEqual(c.currentDoc(), Doc(paras: [list.paras[0], list.paras[1], Para(kind: .number, runs: [Run("EggsBread")])]), "with Option held the word is copied")
    }

    /// Drops the chosen text of `tv` on the place `index`, as a drag of it inside the same note would (the drag
    /// carries what the text view writes for a drag).
    private func drop(in tv: NoteTextView, at index: Int, copying: Bool = false, mask: NSDragOperation? = nil) throws -> Bool {
        let lm = try XCTUnwrap(tv.layoutManager), container = try XCTUnwrap(tv.textContainer)
        lm.ensureLayout(for: container)
        let ns = tv.string as NSString
        // the left edge of the character at `index`, or the right edge of the one before it at a line's end
        let atEnd = index >= ns.length || ns.character(at: index) == 10
        let glyph = lm.glyphIndexForCharacter(at: atEnd ? index - 1 : index)
        let rect = lm.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        let origin = tv.textContainerOrigin
        let point = NSPoint(x: (atEnd ? rect.maxX - 0.5 : rect.minX + 0.5) + origin.x, y: rect.midY + origin.y)
        XCTAssertEqual(tv.characterIndexForInsertion(at: point), index, "the drop lands where the test means it to")
        let pb = NSPasteboard(name: NSPasteboard.Name("MyNotesTests-drag-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        pb.clearContents()
        _ = tv.writeSelection(to: pb, types: tv.writablePasteboardTypes)
        let info = FakeDrop(source: tv, pasteboard: pb, location: tv.convert(point, to: nil), window: tv.window, mask: mask ?? (copying ? [.copy] : [.copy, .move, .generic]))
        _ = tv.draggingEntered(info)
        _ = tv.draggingUpdated(info)
        return tv.performDragOperation(info)
    }

    // MARK: - A note or a file dropped on a table cell

    /// Found: a note row or a file dropped on a table cell went where AppKit's own reading of the point says, and in
    /// much of a cell that reading is another cell or outside the table (a table on its own or in a column of
    /// things side by side alike). Clicks there were already put right; drops were not. Every place down every cell
    /// that AppKit reads wrongly is dropped on: what is dropped must go into the cell under the pointer.
    func testANoteDroppedOnATableCellLandsInThatCell() throws {
        var wrong = 0, dropped = 0, missed: [String] = []
        for width in [1100.0, 640.0] { for column in [0, 1, 2, -1] {
            let c = EditorController()
            c.itemKind = { $0 == "note-1" ? .note : nil }
            c.noteTitle = { _ in "Other" }
            var fileAt = -1
            let host = NSHostingView(rootView: NoteEditorView(controller: c).frame(width: width, height: 600))
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.contentView = host
            windows.append(w)
            host.layoutSubtreeIfNeeded()
            let tv = try XCTUnwrap(c.textView), layout = try XCTUnwrap(tv.layoutManager), container = try XCTUnwrap(tv.textContainer)
            // (a dropped file is attached by the app first; here only where it would go is noted)
            c.onAttachFiles = { _ in fileAt = tv.selectedRange().location }
            if column >= 0 {
                c.load(Doc(paras: [Para(runs: [Run("top")]), Para(kind: .columns(SideBySide(columns: 3))), Para(runs: [Run("bottom")])]))
                var loc = 4
                while loc < tv.string.utf16.count, tv.layoutInfo(at: loc)?.column != column { loc += 1 }
                tv.setSelectedRange(NSRange(location: loc, length: 0))
            } else {
                c.load(Doc(paras: [Para(runs: [Run("top")]), Para(), Para(runs: [Run("bottom")])]))
                tv.setSelectedRange(NSRange(location: 4, length: 0))
            }
            c.insertTable(rows: 3, columns: 3)
            tv.insertText("first line", replacementRange: NSRange(location: NSNotFound, length: 0)); tv.insertNewline(nil)
            tv.insertText("second", replacementRange: NSRange(location: NSNotFound, length: 0))
            let doc = c.currentDoc()
            layout.ensureLayout(for: container); host.layoutSubtreeIfNeeded()
            let ns = tv.string as NSString
            // every cell: where it is in the text and on the page
            var cells: [(range: NSRange, rect: NSRect)] = []
            var at = 0
            while at < ns.length {
                let p = ns.paragraphRange(for: NSRange(location: at, length: 0))
                defer { at = NSMaxRange(p) }
                guard let cell = tv.block(at: at), at == 0 || tv.block(at: at - 1) !== cell else { continue }
                var end = at
                while end < ns.length, tv.block(at: end) === cell { end = NSMaxRange(ns.paragraphRange(for: NSRange(location: end, length: 0))) }
                cells.append((NSRange(location: at, length: end - at), layout.boundsRect(for: cell, glyphRange: layout.glyphRange(forCharacterRange: NSRange(location: at, length: end - at), actualCharacterRange: nil))))
            }
            XCTAssertEqual(cells.count, 9)
            for cell in cells {
                for x in [cell.rect.minX + 8, cell.rect.midX] {
                    var y = cell.rect.minY + 1.5
                    while y < cell.rect.maxY - 1 {
                        defer { y += 2 }
                        let point = NSPoint(x: x + tv.textContainerOrigin.x, y: y + tv.textContainerOrigin.y)
                        let natural = tv.characterIndexForInsertion(at: point)
                        guard natural < cell.range.location || natural >= NSMaxRange(cell.range) else { continue }
                        // AppKit reads this point as a place outside the cell: drop a note row here
                        wrong += 1
                        let place = "width \(Int(width)), table \(column < 0 ? "on its own" : "in column \(column)"), \(Int(y - cell.rect.minY)) points down the cell \(cell.range)"
                        // a file from the Finder
                        let files = NSPasteboard(name: NSPasteboard.Name("MyNotesTests-file-\(UUID().uuidString)"))
                        defer { files.releaseGlobally() }
                        files.clearContents(); files.writeObjects([URL(fileURLWithPath: "/nowhere/a.pdf") as NSURL])
                        let file = FakeDrop(source: nil, pasteboard: files, location: tv.convert(point, to: nil), window: w, mask: [.copy, .generic])
                        _ = tv.draggingEntered(file); _ = tv.draggingUpdated(file)
                        XCTAssertTrue(tv.performDragOperation(file))
                        if !(fileAt >= cell.range.location && fileAt < NSMaxRange(cell.range)) { missed.append("a file, \(place), went to \(fileAt)") }
                        // a note row from the folder tree
                        let pb = NSPasteboard(name: NSPasteboard.Name("MyNotesTests-row-\(UUID().uuidString)"))
                        defer { pb.releaseGlobally() }
                        pb.clearContents(); pb.setString("note-1", forType: .string)
                        let info = FakeDrop(source: nil, pasteboard: pb, location: tv.convert(point, to: nil), window: w, mask: [.link, .copy, .generic])
                        _ = tv.draggingEntered(info); _ = tv.draggingUpdated(info)
                        XCTAssertTrue(tv.performDragOperation(info))
                        dropped += 1
                        let link = (tv.string as NSString).range(of: "Other")
                        if !(link.location >= cell.range.location && link.location < NSMaxRange(cell.range)) { missed.append("a note, \(place), went to \(link.location)") }
                        // the note as it was, for the next place
                        c.load(doc)
                        layout.ensureLayout(for: container)
                    }
                }
            }
        } }
        // AppKit does read many of these places as outside their cell (else this test would show nothing)
        XCTAssertGreaterThan(wrong, 100)
        XCTAssertEqual(dropped, wrong)
        XCTAssertTrue(missed.isEmpty, "\(missed.count) of \(dropped * 2) drops (a file and a note at each place) went outside the cell under the pointer, for example: \(missed.prefix(3).joined(separator: "; "))")
    }
}

/// What AppKit hands a view that something is dropped on, made by hand (a real drag needs the mouse).
private final class FakeDrop: NSObject, NSDraggingInfo {
    let source: Any?, pasteboard: NSPasteboard, location: NSPoint, window: NSWindow?, mask: NSDragOperation
    init(source: Any?, pasteboard: NSPasteboard, location: NSPoint, window: NSWindow?, mask: NSDragOperation) {
        self.source = source; self.pasteboard = pasteboard; self.location = location; self.window = window; self.mask = mask
    }
    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { mask }
    var draggingLocation: NSPoint { location }
    var draggedImageLocation: NSPoint { location }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { source }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation { get { .default } set {} }
    var animatesToDestination: Bool { get { false } set {} }
    var numberOfValidItemsForDrop: Int { get { 1 } set {} }
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}
