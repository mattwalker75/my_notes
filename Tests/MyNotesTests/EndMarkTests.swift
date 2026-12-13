// What is drawn under a note's last line, and what stays on screen when the whole text is put in again (Matt,
// Dec 13 2026: with a picture as the last line, switching pictures on and off left the note scrolled past its own
// end with parts of the old drawing still showing, and the "End of note" line was cut short at the pane's sides).
import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class EndMarkTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { $0.close() }; windows = []
    }

    private func editor(_ controller: EditorController, height: CGFloat = 300) throws -> (NoteTextView, NSScrollView) {
        let scroll = NoteEditorView.makeScrollView(controller: controller)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: height), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = scroll
        scroll.frame = NSRect(x: 0, y: 0, width: 600, height: height)
        scroll.layoutSubtreeIfNeeded()
        windows.append(w)
        return (try XCTUnwrap(scroll.documentView as? NoteTextView), scroll)
    }

    private func picture(height: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: 320, height: height))
        image.lockFocus(); NSColor.systemTeal.setFill(); NSRect(x: 0, y: 0, width: 320, height: height).fill(); image.unlockFocus()
        return image
    }

    /// A note of `lines` lines whose last line is a picture, with no line after it.
    private func pictureLast(lines: Int) -> Doc {
        Doc(paras: (1...lines).map { Para(runs: [Run("Line \($0) of the note")]) } + [Para(runs: [Run("big.png", link: Doc.attachmentLink("big.png"))])])
    }

    func testANoteThatGetsShorterIsNotLeftScrolledPastItsEnd() throws {
        let c = EditorController()
        let tall = picture(height: 400)
        c.pictureProvider = { $0 == "big.png" ? tall : nil }
        c.showPictures = true
        let (tv, scroll) = try editor(c)
        c.load(pictureLast(lines: 30))
        tv.layoutManager?.ensureLayout(for: try XCTUnwrap(tv.textContainer))
        tv.sizeToFit()
        let pane = scroll.contentView
        let withPicture = tv.frame.height
        XCTAssertGreaterThan(withPicture, pane.bounds.height + 400, "the note is much taller than the pane")
        tv.scroll(NSPoint(x: 0, y: withPicture - pane.bounds.height))   // at its very end, looking at the picture
        XCTAssertEqual(pane.bounds.maxY, withPicture, accuracy: 1)

        // pictures become links: the 400-point picture is now one line of words
        c.showPictures = false
        c.redraw()
        XCTAssertLessThan(tv.frame.height, withPicture - 300, "the view has the new, shorter height straight away")
        XCTAssertLessThanOrEqual(pane.bounds.maxY, tv.frame.height + 0.5, "the pane does not show past the note's end")
        XCTAssertEqual(pane.bounds.maxY, tv.frame.height, accuracy: 1, "it stays at the end, where it was")
        XCTAssertEqual(c.currentDoc(), pictureLast(lines: 30), "only what is drawn changed")

        // and back: the place is kept
        let place = pane.bounds.origin.y
        c.showPictures = true
        c.redraw()
        XCTAssertEqual(pane.bounds.origin.y, place, accuracy: 1)
        XCTAssertGreaterThan(tv.frame.height, withPicture - 1)

        // the same when the note was changed somewhere else and is shown again in place
        tv.scroll(NSPoint(x: 0, y: tv.frame.height - pane.bounds.height))
        c.show(Doc(paras: [Para(runs: [Run("now a short note")])]))
        XCTAssertEqual(pane.bounds.origin.y, 0, accuracy: 0.5, "a note that fits the pane is at its top")
    }

    /// How see-through one point of the view is when it is drawn afresh (nothing is drawn behind a note's text:
    /// 0 = nothing was drawn there).
    private func alpha(of tv: NoteTextView, at p: NSPoint) throws -> CGFloat {
        let rep = try XCTUnwrap(tv.bitmapImageRepForCachingDisplay(in: tv.bounds))
        tv.cacheDisplay(in: tv.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / tv.bounds.width
        return try XCTUnwrap(rep.colorAt(x: Int(p.x * scale), y: Int(p.y * scale))).alphaComponent
    }

    func testTheEndOfNoteMarkRunsTheWholeWidthOfThePaneWithOrWithoutWords() throws {
        for doc in [Doc(), Doc(paras: [Para(runs: [Run("some words")]), Para(runs: [Run("more words")])])] {
            let c = EditorController()
            c.showEndOfNote = true
            let (tv, _) = try editor(c)
            c.load(doc)
            let mark = try XCTUnwrap(tv.endMarkRect())
            let below = mark.midY + 14
            XCTAssertLessThan(below, tv.bounds.maxY)
            // under the mark the pane is shaded from edge to edge: in the 24 points beside the text's column too
            XCTAssertGreaterThan(try alpha(of: tv, at: NSPoint(x: 4, y: below)), 0, "left edge, \(doc.paras.count) paragraphs")
            XCTAssertGreaterThan(try alpha(of: tv, at: NSPoint(x: tv.bounds.maxX - 4, y: below)), 0, "right edge, \(doc.paras.count) paragraphs")
            XCTAssertGreaterThan(try alpha(of: tv, at: NSPoint(x: tv.bounds.midX, y: below)), 0)
            // and above it nothing is shaded
            XCTAssertEqual(try alpha(of: tv, at: NSPoint(x: 4, y: max(2, mark.minY - 6))), 0, accuracy: 0.001)
            c.showEndOfNote = false
            XCTAssertEqual(try alpha(of: tv, at: NSPoint(x: 4, y: below)), 0, accuracy: 0.001, "switched off in Settings: no mark")
        }
    }
}
