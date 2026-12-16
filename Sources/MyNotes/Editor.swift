// The note editor: an AppKit text view (SwiftUI's own can't do styled text, lists or pasted files) with the
// behaviour a note needs — bullets and checkboxes that continue on Return and nest with Tab, checkboxes that
// tick when clicked, files and pictures that become attachments when pasted or dropped — and the controller the
// formatting bar talks to.
import AppKit
import SwiftUI
import MyNotesCore

/// What the formatting bar shows as "on" for the text at the insertion point.
struct FormatState: Equatable {
    var bold = false
    var italic = false
    var underline = false
    var face = ""
    var size = 15.0
    var kind = ParaKind.plain
    var align = ParaAlign.left
    /// The paragraph's style: 0 = ordinary text, 1 = Heading, 2 = Subheading.
    var heading = 0
    var highlight = false
    var strike = false
}

final class NoteTextView: NSTextView {
    weak var controller: EditorController?
    static let markupType = NSPasteboard.PasteboardType("com.mattwalker.mynotes.markup")
    /// With the markup: the folder of the note it was cut or copied from, so its attached files can follow it.
    static let sourceType = NSPasteboard.PasteboardType("com.mattwalker.mynotes.source")

    /// What is on the clipboard from this app: the text in the note file's form, and the note it came from.
    static func clipboard() -> (markup: String, source: String?)? {
        let pb = NSPasteboard.general
        guard let markup = pb.string(forType: markupType) else { return nil }
        return (markup, pb.string(forType: sourceType))
    }

    private func put(_ markup: String) {
        let pb = NSPasteboard.general
        pb.addTypes([NoteTextView.markupType, NoteTextView.sourceType], owner: nil)
        pb.setString(markup, forType: NoteTextView.markupType)
        pb.setString(controller?.noteFolder?() ?? "", forType: NoteTextView.sourceType)
    }

    var standard: TextStandard { controller?.standard ?? TextStandard() }
    private var ns: NSString { string as NSString }

    // MARK: the end-of-note mark

    static let endMarkHeight: CGFloat = 22

    /// Where the end-of-note mark is drawn: just under the last line of the note (blank lines at the end included).
    func endMarkRect() -> NSRect? {
        guard let lm = layoutManager, let tc = textContainer else { return nil }
        lm.ensureLayout(for: tc)
        var used = lm.usedRect(for: tc)
        // an empty last line (the text ends with a line break) is part of the note too
        let extra = lm.extraLineFragmentRect
        if extra.height > 0 { used = used.union(extra) }
        let x = textContainerOrigin.x + tc.lineFragmentPadding
        return NSRect(x: x, y: textContainerOrigin.y + used.maxY + 2, width: max(40, tc.size.width - 2 * tc.lineFragmentPadding), height: NoteTextView.endMarkHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        // the text's own drawing narrows what can be drawn on to the text's column and leaves it so: with words in
        // the note, the mark below was cut off 24 points short of the pane's sides, while in an empty note it ran
        // the whole width (found Dec 13 2026). What the text narrowed is put back before the mark is drawn.
        NSGraphicsContext.saveGraphicsState()
        super.draw(dirtyRect)
        NSGraphicsContext.restoreGraphicsState()
        guard controller?.showEndOfNote ?? false, let r = endMarkRect(), dirtyRect.maxY >= r.minY - 4 else { return }
        // everything below the mark is tinted, down to the bottom of the pane: past here there is no note
        let midLine = (r.minY + r.height / 2).rounded()
        NSColor.labelColor.withAlphaComponent(0.055).setFill()
        NSBezierPath(rect: NSRect(x: bounds.minX, y: midLine, width: bounds.width, height: max(0, bounds.maxY - midLine))).fill()
        // a faint line with the words in the middle: ── End of note ──
        let words = NSAttributedString(string: "End of note", attributes: [.font: NSFont.systemFont(ofSize: 10.5, weight: .medium), .foregroundColor: NSColor.tertiaryLabelColor])
        let size = words.size()
        let midY = (r.minY + r.height / 2).rounded()
        let gap: CGFloat = 8
        let textX = (r.midX - size.width / 2).rounded()
        // the line runs the whole width of the pane, as the top edge of the tint
        NSColor.tertiaryLabelColor.withAlphaComponent(0.45).setFill()
        NSRect(x: bounds.minX, y: midY, width: max(0, textX - gap - bounds.minX), height: 1).fill()
        NSRect(x: textX + size.width + gap, y: midY, width: max(0, bounds.maxX - (textX + size.width + gap)), height: 1).fill()
        words.draw(at: NSPoint(x: textX, y: midY - size.height / 2))
    }

    // MARK: a note just shown starts at its top

    /// While a window is still laying itself out — at launch, with the note that was open last time — the text view
    /// changes size several times, and at each change AppKit moves the text a little to keep "the same part" in
    /// view. A long note reopened at launch so began some 22 points down, its first line tight under its title
    /// (there since 1.0; found Dec 12 2026). Until the person does something in the note, a change of size leaves
    /// the text where it was.
    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        defer { if changed { drawAllAgain() } }
        guard controller?.settling == true, let clip = enclosingScrollView?.contentView else { super.setFrameSize(newSize); return }
        let before = clip.bounds.origin
        super.setFrameSize(newSize)
        if clip.bounds.origin.y != before.y {
            clip.scroll(to: before)
            enclosingScrollView?.reflectScrolledClipView(clip)
        }
    }

    /// Everything the view shows is drawn again. The text draws only the lines that changed, which is not enough
    /// here: the end-of-note mark and the shading under it are drawn below the last line, and a picture can be
    /// taller than the line that takes its place. Whenever the whole text is put in again (another note, pictures
    /// switched on or off, another size) or the view changes size, what was drawn before must all go — or parts of
    /// a picture and of the old mark stay on screen (seen by Matt, Dec 13 2026).
    func drawAllAgain() {
        needsDisplay = true
        enclosingScrollView?.contentView.needsDisplay = true
    }

    /// After the whole text was put in again in place (pictures switched on or off, the same note saved somewhere
    /// else): the view takes the height of the new text now, not at some later pass, and goes back to the place it
    /// was at — as near as the new text allows. A note that had just become shorter (a tall picture at its end
    /// turned into a one-line link) otherwise stayed scrolled past its own end, with nothing drawn under it.
    func keepPlace(_ origin: NSPoint) {
        if let lm = layoutManager, let tc = textContainer { lm.ensureLayout(for: tc) }
        sizeToFit()
        let pane = enclosingScrollView?.contentView
        let furthest = max(0, frame.height - (pane?.bounds.height ?? frame.height))
        scroll(NSPoint(x: origin.x, y: min(max(origin.y, 0), furthest)))
        if let pane { enclosingScrollView?.reflectScrolledClipView(pane) }
        drawAllAgain()
    }

    override func viewWillStartLiveResize() { controller?.settling = false; super.viewWillStartLiveResize() }
    override func scrollWheel(with event: NSEvent) { controller?.settling = false; super.scrollWheel(with: event) }
    override func keyDown(with event: NSEvent) { controller?.settling = false; super.keyDown(with: event) }

    override func didChangeText() {
        renumber()
        super.didChangeText()
        // a line joined onto the list item below it (its line break deleted or typed over) leaves that item's
        // marker in the middle of the line, where it means nothing and is not saved: it goes, in the same step
        // for Undo. Never while Undo or Redo is at work: they put back exactly what was there. And not while a
        // letter that takes two keys is half typed (an accent waiting for its letter): a change to the text then
        // loses the words after it; the marker goes when the letter is complete.
        if !holdTidying, !hasMarkedText(), !(undoManager?.isUndoing ?? false), !(undoManager?.isRedoing ?? false) { tidyMarkers(); fitHeadings() }
        // the mark moves with the last line: what is under the text is drawn again
        if controller?.showEndOfNote ?? false { needsDisplay = true }
    }

    /// True while markers are being tidied, or while a change is still being made that tidies them itself at its end.
    private var holdTidying = false

    /// Puts the number of every numbered item right for where it is now. Only what is drawn changes, never the
    /// text, so it is safe after any change at all (typing, Tab, paste, Undo): a list can't be left wrongly numbered.
    func renumber() {
        guard let ts = textStorage, let lm = layoutManager else { return }
        for at in RichText.renumber(ts, scale: standard.scale) where at < ts.length {
            let one = NSRange(location: at, length: 1)
            // a long number is drawn out to the left of its cell: the start of its line is drawn again too, so no
            // piece of the number it showed before is left behind (where the line was laid out: no new layout)
            let line = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: at), effectiveRange: nil, withoutAdditionalLayout: true)
            if !line.isEmpty { setNeedsDisplay(line.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)) }
            lm.invalidateLayout(forCharacterRange: one, actualCharacterRange: nil)
            lm.invalidateDisplay(forCharacterRange: one)
        }
    }

    // MARK: paragraphs

    func paragraph(at location: Int) -> NSRange { ns.paragraphRange(for: NSRange(location: min(max(0, location), ns.length), length: 0)) }

    /// The paragraphs the selection touches, last first (so changing one leaves the others' ranges right).
    func selectedParagraphs() -> [NSRange] {
        let sel = selectedRange()
        var out: [NSRange] = []
        var loc = sel.location
        repeat {
            let p = paragraph(at: loc)
            out.append(p)
            if NSMaxRange(p) <= loc { break }
            loc = NSMaxRange(p)
        } while loc < NSMaxRange(sel) && loc < ns.length
        return out.reversed()
    }

    /// The marker at the start of a paragraph: its name and how many characters it takes.
    func marker(in para: NSRange) -> (name: String, length: Int)? {
        guard let ts = textStorage, para.length > 0, para.location < ts.length,
              let name = ts.attribute(.noteMarker, at: para.location, effectiveRange: nil) as? String else { return nil }
        var eff = NSRange()
        _ = ts.attribute(.noteMarker, at: para.location, longestEffectiveRange: &eff, in: para)
        return (name, eff.length)
    }

    /// What a paragraph is: a list item (by its marker), a line across the page, a heading (by its style), or
    /// ordinary text.
    func kind(of para: NSRange) -> ParaKind {
        if let m = marker(in: para) { return RichText.kind(marker: m.name) }
        let level = RichText.heading(of: paragraphStyle(of: para))
        return level > 0 ? .heading(level) : .plain
    }

    /// A paragraph's style; for the empty last line of the note (no character of its own), the one typing has.
    private func paragraphStyle(of para: NSRange) -> NSParagraphStyle? {
        guard let ts = textStorage, ts.length > 0, !(para.length == 0 && para.location >= ts.length) else {
            return typingAttributes[.paragraphStyle] as? NSParagraphStyle
        }
        return ts.attribute(.paragraphStyle, at: min(para.location, ts.length - 1), effectiveRange: nil) as? NSParagraphStyle
    }

    func indent(of para: NSRange) -> Int {
        guard let ts = textStorage, ts.length > 0 else { return RichText.indent(of: typingAttributes[.paragraphStyle] as? NSParagraphStyle, scale: standard.scale) }
        let at = min(para.location, ts.length - 1)
        if para.length == 0 && para.location >= ts.length { return RichText.indent(of: typingAttributes[.paragraphStyle] as? NSParagraphStyle, scale: standard.scale) }
        return RichText.indent(of: ts.attribute(.paragraphStyle, at: at, effectiveRange: nil) as? NSParagraphStyle, scale: standard.scale)
    }

    func align(of para: NSRange) -> ParaAlign {
        guard let ts = textStorage, ts.length > 0, !(para.length == 0 && para.location >= ts.length) else {
            return RichText.align(of: typingAttributes[.paragraphStyle] as? NSParagraphStyle)
        }
        return RichText.align(of: ts.attribute(.paragraphStyle, at: min(para.location, ts.length - 1), effectiveRange: nil) as? NSParagraphStyle)
    }

    /// Lines the selected paragraphs up left, centred or right.
    func setAlign(_ align: ParaAlign) {
        changeParagraphs { p in setParagraph(p, kind: kind(of: p), indent: indent(of: p), align: align) }
    }

    /// Makes a paragraph plain, a bullet or a checkbox at an indent, keeping its text (and its alignment unless one is given).
    func setParagraph(_ para: NSRange, kind: ParaKind, indent rawIndent: Int, align: ParaAlign? = nil) {
        guard let ts = textStorage else { return }
        let indent = max(0, min(Doc.maxIndent, rawIndent))
        var style = RichText.paragraphStyle(kind: kind, indent: indent, align: align ?? self.align(of: para), scale: standard.scale)
        if let ts = textStorage, para.location < ts.length,
           let old = ts.attribute(.paragraphStyle, at: para.location, effectiveRange: nil) as? NSParagraphStyle, !old.textBlocks.isEmpty {
            // a paragraph in a table cell or a side-by-side column stays where it is
            let m = style.mutableCopy() as! NSMutableParagraphStyle
            m.textBlocks = old.textBlocks
            style = m
        }
        let oldLength = marker(in: para)?.length ?? 0
        let new = NSMutableAttributedString(attributedString: RichText.marker(kind: kind, indent: indent, standard: standard, in: style))
        // the marker goes in with the style the paragraph has now: AppKit gives a whole paragraph the style of its
        // first character, without a word to Undo, so a marker with no style of its own put at the start made the
        // paragraph an ordinary one that Undo then never gave back (a heading made a list item came back from Undo
        // as ordinary text in a heading's letters)
        if new.length > 0, let now = paragraphStyle(of: para) { new.addAttribute(.paragraphStyle, value: now, range: NSRange(location: 0, length: new.length)) }
        let sel = selectedRange()
        let markerRange = NSRange(location: para.location, length: oldLength)
        // Two steps, each announced for what it is, so Undo puts back exactly what was there: first the marker
        // characters (a change of text), then the paragraph's style (a change of attributes only). Announcing both
        // as "attributes only" left a stray bullet behind on Undo, or threw (review, Dec 7 2026).
        if !(ts.attributedSubstring(from: markerRange).isEqual(to: new)) {
            guard shouldChangeText(in: markerRange, replacementString: new.string) else { return }
            ts.replaceCharacters(in: markerRange, with: new)
            didChangeText()
        }
        let newPara = NSRange(location: para.location, length: para.length - oldLength + new.length)
        if newPara.length > 0, shouldChangeText(in: newPara, replacementString: nil) {
            ts.addAttribute(.paragraphStyle, value: style, range: newPara)
            didChangeText()
        }
        // the insertion point stays with the text it was in
        let delta = new.length - oldLength
        var loc = sel.location
        if loc >= para.location + oldLength { loc += delta } else if loc > para.location { loc = para.location + new.length }
        setSelectedRange(NSRange(location: max(0, min(loc, ts.length)), length: sel.location >= para.location + oldLength ? min(sel.length, max(0, ts.length - loc)) : 0))
        var typing = typingAttributes
        typing[.paragraphStyle] = style
        typingAttributes = typing
    }

    /// Changes every selected paragraph with `change`, as one step for Undo. When several lines (or part of one)
    /// were selected they stay selected afterwards, so the next Tab or button acts on the same lines.
    private func changeParagraphs(_ change: (NSRange) -> Void) {
        let sel = selectedRange()
        let paras = selectedParagraphs()
        let first = paras.last?.location ?? sel.location
        undoManager?.beginUndoGrouping()
        for p in paras where kind(of: p) != .rule { change(p) }
        undoManager?.endUndoGrouping()
        if sel.length > 0 {
            // from the start of the first line's text to the end of the last line's
            var end = first, loc = first
            for _ in paras {
                let p = paragraph(at: loc)
                let hasBreak = p.length > 0 && ns.character(at: NSMaxRange(p) - 1) == 10
                end = NSMaxRange(p) - (hasBreak ? 1 : 0)
                if NSMaxRange(p) <= loc { break }
                loc = NSMaxRange(p)
            }
            let start = first + (marker(in: paragraph(at: first))?.length ?? 0)
            setSelectedRange(NSRange(location: min(start, end), length: max(0, end - start)))
        }
        controller?.refreshState()
    }

    func toggleList(_ wanted: ParaKind) {
        // all of them already that kind of list: back to plain text (a line across the page among them is never a
        // list item and is left as it is, so it does not count)
        let same = selectedParagraphs().filter { kind(of: $0) != .rule }.allSatisfy { p in
            switch (kind(of: p), wanted) { case (.bullet, .bullet), (.check, .check), (.number, .number): return true; default: return false }
        }
        changeParagraphs { p in
            if same { setParagraph(p, kind: .plain, indent: indent(of: p)) }
            else if case .check(let done) = kind(of: p), case .check = wanted { setParagraph(p, kind: .check(done), indent: indent(of: p)) }
            else { makeListItem(p, wanted) }
        }
    }

    /// Makes a paragraph an item of that kind of list. A line that becomes a NUMBERED item may already start with
    /// a number typed by hand ("2. Call the bank", as lists were written before there were numbered lists): the
    /// typed number goes, the list's own takes its place. (Up to three digits: "2024. was a good year" keeps its.)
    private func makeListItem(_ p: NSRange, _ wanted: ParaKind) {
        let was = kind(of: p)
        setParagraph(p, kind: wanted, indent: indent(of: p))
        guard wanted == .number, was != .number, let ts = textStorage else { return }
        let now = paragraph(at: p.location)
        let start = now.location + (marker(in: now)?.length ?? 0)
        var digits = 0
        while start + digits < NSMaxRange(now), digits < 4, (48...57).contains(ns.character(at: start + digits)) { digits += 1 }
        let typed = NSRange(location: start, length: digits + 2)
        guard (1...3).contains(digits), NSMaxRange(typed) <= NSMaxRange(now), ns.character(at: start + digits) == 46, ns.character(at: start + digits + 1) == 32,
              ts.attribute(.link, at: start, effectiveRange: nil) == nil, shouldChangeText(in: typed, replacementString: "") else { return }
        ts.replaceCharacters(in: typed, with: "")
        didChangeText()
    }

    /// Makes the selected paragraphs plain text, bullets or checkboxes (a checkbox that is already ticked stays ticked).
    func setList(_ wanted: ParaKind) {
        changeParagraphs { p in
            if case .check = wanted, case .check(let done) = kind(of: p) { setParagraph(p, kind: .check(done), indent: indent(of: p)) }
            else { makeListItem(p, wanted) }
        }
    }

    func shiftIndent(_ by: Int) {
        changeParagraphs { p in setParagraph(p, kind: kind(of: p), indent: indent(of: p) + by) }
    }

    /// Makes the selected paragraphs Headings (1), Subheadings (2) or ordinary text (0), as one step for Undo. A
    /// list item made a heading loses its marker (a heading is not also an item); "ordinary text" leaves a list
    /// item as it is. A line across the page is skipped.
    func setHeading(_ level: Int) {
        let wanted: ParaKind = level > 0 ? .heading(min(level, Doc.headingLevels.upperBound)) : .plain
        changeParagraphs { p in
            let now = kind(of: p)
            if level == 0 { if case .heading = now { setParagraph(p, kind: .plain, indent: indent(of: p)) } }
            else if now != wanted { setParagraph(p, kind: wanted, indent: indent(of: p)) }
        }
    }

    /// Every paragraph of the note, last first (so changing one leaves the others' ranges right).
    func allParagraphs() -> [NSRange] {
        var out: [NSRange] = []
        var loc = 0
        while loc < ns.length {
            let p = paragraph(at: loc)
            out.append(p)
            if NSMaxRange(p) <= loc { break }
            loc = NSMaxRange(p)
        }
        return out.reversed()
    }

    /// Unticks every ticked checkbox in the note — in tables and side-by-side columns too — as one step for Undo,
    /// so a checklist can be used again. Returns how many were ticked.
    @discardableResult
    func untickEveryBox() -> Int {
        guard isEditable else { return 0 }
        let ticked = allParagraphs().filter { marker(in: $0)?.name == "checked" }
        guard !ticked.isEmpty else { return 0 }
        let sel = selectedRange()
        undoManager?.beginUndoGrouping()
        for p in ticked { setParagraph(p, kind: .check(false), indent: indent(of: p)) }
        undoManager?.endUndoGrouping()
        // (a box and its tick take the same room, so the insertion point is where it was)
        setSelectedRange(NSRange(location: min(sel.location, ns.length), length: min(sel.length, max(0, ns.length - sel.location))))
        controller?.refreshState()
        return ticked.count
    }

    // MARK: keys

    /// True while the style of the words after a change is being put on record for Undo (`shouldChangeText`).
    private var keepingTail = false

    /// AppKit gives a whole paragraph the style of its first character. So when a change joins two paragraphs (a
    /// line break deleted or typed over) or leaves pasted lines in front of the rest of one, the words after it
    /// take the style of the paragraph they now belong to, without a word to Undo, and Undo then gave them back
    /// with that style: ordinary words joined onto a heading came back from Undo as a heading of their own. Those
    /// words' style is put on record first (as a change of attributes only), so Undo puts it back.
    override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
        if let replacement = replacementString, !keepingTail, let ts = textStorage, NSMaxRange(range) <= ts.length,
           !(undoManager?.isUndoing ?? false), !(undoManager?.isRedoing ?? false),
           ns.substring(with: range).contains("\n") || (replacement.contains("\n") && replacement != "\n") {
            let after = NSMaxRange(range)
            let rest = after < ts.length ? NSMaxRange(paragraph(at: after)) - after : 0
            if rest > 0 {
                keepingTail = true
                _ = super.shouldChangeText(in: NSRange(location: after, length: rest), replacementString: nil)
                keepingTail = false
            }
        }
        return super.shouldChangeText(in: range, replacementString: replacementString)
    }

    override func insertNewline(_ sender: Any?) {
        keepTypingOutOfTheTable()
        let sel = selectedRange()
        let para = paragraph(at: sel.location)
        if marker(in: para) == nil, case .heading = kind(of: para) {
            // Return at the end of a heading: what is typed next is ordinary text (in the middle of a heading,
            // both halves stay headings)
            let contentsEnd = NSMaxRange(para) - (ns.substring(with: para).hasSuffix("\n") ? 1 : 0)
            guard NSMaxRange(sel) >= contentsEnd else { super.insertNewline(sender); return }
            undoManager?.beginUndoGrouping()
            super.insertNewline(sender)
            let newPara = paragraph(at: selectedRange().location)
            setParagraph(newPara, kind: .plain, indent: indent(of: newPara))
            undoManager?.endUndoGrouping()
            controller?.refreshState()
            return
        }
        guard let m = marker(in: para) else { super.insertNewline(sender); return }
        if m.name == "rule" {
            // Return on a line across the page: a new, ordinary paragraph after it
            undoManager?.beginUndoGrouping()
            let hasBreak = para.length > 0 && ns.character(at: NSMaxRange(para) - 1) == 10
            setSelectedRange(NSRange(location: NSMaxRange(para) - (hasBreak ? 1 : 0), length: 0))
            super.insertNewline(sender)
            let newPara = paragraph(at: selectedRange().location)
            setParagraph(newPara, kind: .plain, indent: 0, align: .left)
            undoManager?.endUndoGrouping()
            return
        }
        let contentsLength = para.length - m.length - (ns.substring(with: para).hasSuffix("\n") ? 1 : 0)
        if contentsLength <= 0 && sel.length == 0 {
            // Return on an empty item ends the list (or steps out one level)
            let level = indent(of: para)
            if level > 0 { setParagraph(para, kind: kind(of: para), indent: level - 1) } else { setParagraph(para, kind: .plain, indent: 0) }
            return
        }
        // the new line is the same kind of item, a checkbox unticked
        var next = kind(of: para)
        if case .check = next { next = .check(false) }
        let level = indent(of: para)
        undoManager?.beginUndoGrouping()
        super.insertNewline(sender)
        let newPara = paragraph(at: selectedRange().location)
        if marker(in: newPara) == nil { setParagraph(newPara, kind: next, indent: level) }
        undoManager?.endUndoGrouping()
    }

    override func insertTab(_ sender: Any?) {
        let sel = selectedRange()
        // in a table Tab goes to the next cell, whether or not something is selected
        if block(at: sel.location) != nil { moveToCell(1); return }
        let para = paragraph(at: sel.location)
        let contentStart = para.location + (marker(in: para)?.length ?? 0)
        // in a list, with several lines selected, or at the start of a line: Tab moves the line in
        if marker(in: para) != nil || sel.length > 0 || sel.location == contentStart { shiftIndent(1) } else { super.insertTab(sender) }
    }

    override func insertBacktab(_ sender: Any?) {
        if block(at: selectedRange().location) != nil { moveToCell(-1); return }
        shiftIndent(-1)
    }

    /// A list item's marker is not a place for words. The insertion point can stand in front of it or inside it
    /// (the start of the line is in front of the bullet); what is typed, pasted or dropped there goes to the start
    /// of the item's words, so the item stays an item. On a line across the page it goes into a new paragraph
    /// after the line. Whole lines (what goes in ends with a line break) put in front of the marker go in above the
    /// line instead, which stays as it was: moved after the marker, they took the item's marker for their first line
    /// and left the item's own words without it.
    private func keepOutOfTheMarker(before incoming: String? = nil) {
        let sel = selectedRange()
        guard isEditable, sel.length == 0 else { return }
        let para = paragraph(at: sel.location)
        guard let m = marker(in: para) else { return }
        if let last = incoming?.unicodeScalars.last, CharacterSet.newlines.contains(last), sel.location < para.location + m.length {
            setSelectedRange(NSRange(location: para.location, length: 0))
            return
        }
        if m.name == "rule" { insertNewline(nil) }
        else if sel.location < para.location + m.length { setSelectedRange(NSRange(location: para.location + m.length, length: 0)) }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        keepTypingOutOfTheTable()
        if replacementRange.location == NSNotFound { keepOutOfTheMarker(before: (string as? String) ?? (string as? NSAttributedString)?.string) }
        super.insertText(string, replacementRange: replacementRange)
    }

    /// The first key of a letter that takes two (an accent, or a way of writing that builds each letter up).
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if replacementRange.location == NSNotFound, !hasMarkedText() { keepOutOfTheMarker() }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    /// Words read in from somewhere else (dropped from another app, or pasted as plain words).
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        keepOutOfTheMarker(before: pboard.string(forType: .string))
        return super.readSelection(from: pboard, type: type)
    }

    override func deleteForward(_ sender: Any?) {
        let sel = selectedRange()
        // at the end of a table cell, or just before a table: nothing to pull in (it would break the table)
        if sel.length == 0, let ts = textStorage, sel.location < ts.length, ns.character(at: sel.location) == 10 {
            let here = innermost(at: sel.location), next = sel.location + 1 < ts.length ? innermost(at: sel.location + 1) : nil
            if here !== next, here != nil || next != nil { return }
        }
        super.deleteForward(sender)
    }

    override func deleteBackward(_ sender: Any?) {
        let sel = selectedRange()
        if sel.length == 0, sel.location > 0, marker(in: paragraph(at: sel.location)) == nil || sel.location == paragraph(at: sel.location).location {
            // at the start of a table cell, or of the paragraph just after a table: nothing to join with (joining
            // would merge two cells, or leave nowhere to click after the table)
            let here = innermost(at: sel.location), before = innermost(at: sel.location - 1)
            if here !== before, here != nil || before != nil, sel.location == paragraph(at: sel.location).location { return }
        }
        if sel.length == 0 {
            let para = paragraph(at: sel.location)
            if let m = marker(in: para), sel.location <= para.location + m.length {
                setParagraph(para, kind: .plain, indent: indent(of: para)); return
            }
            if sel.location == para.location, indent(of: para) > 0, marker(in: para) == nil {
                setParagraph(para, kind: .plain, indent: indent(of: para) - 1); return
            }
        }
        super.deleteBackward(sender)
    }

    // MARK: the mouse

    private func characterIndex(at event: NSEvent) -> Int? {
        guard let lm = layoutManager, let tc = textContainer, let ts = textStorage, ts.length > 0 else { return nil }
        var p = convert(event.locationInWindow, from: nil)
        p.x -= textContainerOrigin.x; p.y -= textContainerOrigin.y
        let glyph = lm.glyphIndex(for: p, in: tc)
        guard lm.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tc).insetBy(dx: -3, dy: -2).contains(p) else { return nil }
        let i = lm.characterIndexForGlyph(at: glyph)
        return i < ts.length ? i : nil
    }

    override func mouseDown(with event: NSEvent) {
        controller?.settling = false
        if event.clickCount == 1, dragTableEdge(from: event) || dragLayoutEdge(from: event) { return }
        if let i = characterIndex(at: event), let ts = textStorage {
            // a click on a checkbox ticks or unticks it
            if let name = ts.attribute(.noteMarker, at: i, effectiveRange: nil) as? String, name == "check" || name == "checked", ts.attribute(.attachment, at: i, effectiveRange: nil) != nil {
                let para = paragraph(at: i)
                if isEditable { setParagraph(para, kind: .check(name == "check"), indent: indent(of: para)) }
                else if let tick = controller?.onTick {
                    // a note open for reading: its checkboxes still tick. Shown at once here; the note itself is
                    // changed by whoever listens (the paragraph's number and words say which box)
                    let done = name == "check"
                    let words = self.words(of: para)
                    let number = paragraphNumber(of: para)
                    showCheck(para, done: done)
                    tick(number, done, words)
                }
                return
            }
            // a click on an item's number: the insertion point goes to the start of its words (the number is drawn,
            // it is not something to select or drag)
            if (ts.attribute(.noteMarker, at: i, effectiveRange: nil) as? String) == "number", event.clickCount == 1, !event.modifierFlags.contains(.shift) {
                let para = paragraph(at: i)
                window?.makeFirstResponder(self)
                setSelectedRange(NSRange(location: min(para.location + (marker(in: para)?.length ?? 0), ts.length), length: 0))
                return
            }
            // a picture or a link: press and drag moves it to another place in the note; a plain click opens it
            if event.clickCount == 1, !event.modifierFlags.contains(.shift), let link = ts.attribute(.link, at: i, effectiveRange: nil), let range = linkRange(at: i) {
                if isEditable, dragLink(range, from: event) { return }
                if let name = RichText.fileName(link) { controller?.onOpenFile?(name) }
                else if let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:)) { controller?.onOpenLink?(url) }
                return
            }
        }
        // a click in a table cell that AppKit would take for a click somewhere else
        if event.clickCount == 1, !event.modifierFlags.contains(.shift), let index = cellHit(at: convert(event.locationInWindow, from: nil)) {
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: index, length: 0))
            return
        }
        super.mouseDown(with: event)
    }

    // MARK: ticking a checkbox by its paragraph's number

    /// A paragraph's own words (also when it is in a table cell, where reading it alone gives a one-cell table).
    func words(of para: NSRange) -> String {
        guard let ts = textStorage else { return "" }
        // read as an ordinary paragraph: its cell is taken off the copy first
        let copy = NSMutableAttributedString(attributedString: ts.attributedSubstring(from: para))
        copy.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: copy.length)) { style, range, _ in
            guard let m = (style as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle, !m.textBlocks.isEmpty else { return }
            m.textBlocks = []
            copy.addAttribute(.paragraphStyle, value: m, range: range)
        }
        return RichText.doc(from: copy, standard: standard).paras.first?.text ?? ""
    }

    /// Which paragraph of the note this is (0 = the first).
    func paragraphNumber(of para: NSRange) -> Int {
        var n = 0, loc = 0
        while loc < para.location, loc < ns.length {
            let p = paragraph(at: loc)
            if NSMaxRange(p) <= loc { break }
            loc = NSMaxRange(p); n += 1
        }
        return n
    }

    /// The paragraph with that number, nil when the note has fewer.
    func paragraph(number: Int) -> NSRange? {
        var n = 0, loc = 0
        while loc <= ns.length {
            // past the last character there is one more (empty) paragraph only when the text ends with a line break
            if loc == ns.length, ns.length > 0, ns.character(at: ns.length - 1) != 10 { return nil }
            let p = paragraph(at: loc)
            if n == number { return p }
            if NSMaxRange(p) <= loc { return nil }
            loc = NSMaxRange(p); n += 1
        }
        return nil
    }

    /// Draws a checkbox ticked or not without going through editing (the text view may be read-only).
    func showCheck(_ para: NSRange, done: Bool) {
        guard let ts = textStorage, let m = marker(in: para), m.name == "check" || m.name == "checked" else { return }
        let new = NSMutableAttributedString(attributedString: RichText.marker(kind: .check(done), indent: indent(of: para), standard: standard))
        if let style = ts.attribute(.paragraphStyle, at: para.location, effectiveRange: nil) { new.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: new.length)) }
        ts.replaceCharacters(in: NSRange(location: para.location, length: m.length), with: new)
    }

    // MARK: a line across the page, and tables

    /// With the insertion point in the paragraph just after a table, what is typed next must not belong to the
    /// table. At the very end of a note that paragraph has no character of its own yet, and AppKit then takes the
    /// style of the character before it — the last cell's — so every Return made the table's last row taller
    /// (Matt's bug, Dec 7 2026). The style to type with is put right here.
    func keepTypingOutOfTheTable() {
        guard let ts = textStorage, ts.length > 0 else { return }
        let sel = selectedRange()
        guard sel.length == 0, sel.location > 0, sel.location <= ts.length else { return }
        let inCellHere = sel.location < ts.length && innermost(at: sel.location) != nil
        guard !inCellHere, ns.character(at: sel.location - 1) == 10, innermost(at: sel.location - 1) != nil,
              RichText.innermost(of: typingAttributes[.paragraphStyle] as? NSParagraphStyle) != nil || typingAttributes[.paragraphStyle] == nil else { return }
        var typing = typingAttributes
        typing[.paragraphStyle] = RichText.paragraphStyle(kind: .plain, indent: 0, scale: standard.scale)
        typing[.foregroundColor] = NSColor.labelColor
        typingAttributes = typing
    }

    private func style(at index: Int) -> NSParagraphStyle? {
        guard let ts = textStorage, index >= 0, index < ts.length else { return nil }
        return ts.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle
    }
    /// The cell of a real table the character at `index` is in.
    func block(at index: Int) -> NSTextTableBlock? { RichText.block(of: style(at: index)) }
    /// The side-by-side column the character at `index` is in.
    func layoutBlock(at index: Int) -> NSTextTableBlock? { RichText.layoutBlock(of: style(at: index)) }
    /// The innermost thing the character at `index` is in: a table cell, else a column.
    func innermost(at index: Int) -> NSTextTableBlock? { RichText.innermost(of: style(at: index)) }

    /// A copy of part of the text with the side-by-side columns taken off, so a table in a column reads as a table.
    private func withoutColumns(_ range: NSRange) -> NSAttributedString {
        guard let ts = textStorage else { return NSAttributedString() }
        let copy = NSMutableAttributedString(attributedString: ts.attributedSubstring(from: range))
        copy.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: copy.length)) { style, r, _ in
            guard let m = (style as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle, m.textBlocks.contains(where: { ($0 as? NSTextTableBlock)?.table is LayoutTable }) else { return }
            m.textBlocks = m.textBlocks.filter { !(($0 as? NSTextTableBlock)?.table is LayoutTable) }
            copy.addAttribute(.paragraphStyle, value: m, range: r)
        }
        return copy
    }

    /// Puts a piece of text into a column: every paragraph of it gets the column's block in front of its own.
    private func inColumn(_ piece: NSAttributedString, _ column: NSTextTableBlock?) -> NSAttributedString {
        guard let column else { return piece }
        let out = NSMutableAttributedString(attributedString: piece)
        out.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: out.length)) { style, r, _ in
            let m = ((style as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
            m.textBlocks = [column] + m.textBlocks.filter { !(($0 as? NSTextTableBlock)?.table is LayoutTable) }
            out.addAttribute(.paragraphStyle, value: m, range: r)
        }
        return out
    }

    /// The character nearest a click (also in the empty part of a table cell, where there is no character under it).
    private func nearestCharacter(to event: NSEvent) -> Int? { nearestCharacter(toPoint: convert(event.locationInWindow, from: nil)) }

    private func nearestCharacter(toPoint point: NSPoint) -> Int? {
        guard let lm = layoutManager, let tc = textContainer, let ts = textStorage, ts.length > 0 else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        return min(lm.characterIndex(for: p, in: tc, fractionOfDistanceBetweenInsertionPoints: nil), ts.length - 1)
    }

    /// A table in the text: all its characters, the table itself, and the cell `index` is in.
    struct TableInfo {
        var range: NSRange
        var table: NoteTable
        var row: Int
        var column: Int
    }

    func tableInfo(at index: Int) -> TableInfo? {
        guard let ts = textStorage, let cell = block(at: index) else { return nil }
        var start = paragraph(at: index).location, end = NSMaxRange(paragraph(at: index))
        while start > 0, block(at: start - 1)?.table === cell.table { start = paragraph(at: start - 1).location }
        while end < ts.length, block(at: end)?.table === cell.table { end = NSMaxRange(paragraph(at: end)) }
        let range = NSRange(location: start, length: end - start)
        guard case .table(let table)? = RichText.doc(from: withoutColumns(range), standard: standard).paras.first?.kind else { return nil }
        return TableInfo(range: range, table: table, row: min(cell.startingRow, table.rows.count - 1), column: min(cell.startingColumn, table.columns - 1))
    }

    /// Where a cell's text starts inside a table's own characters.
    private func offset(ofRow row: Int, column: Int, in piece: NSAttributedString) -> Int {
        var found = 0
        piece.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: piece.length)) { style, range, stop in
            if let b = RichText.block(of: style as? NSParagraphStyle), b.startingRow == row, b.startingColumn == column { found = range.location; stop.pointee = true }
        }
        return found
    }

    /// Puts a changed table in place of the one in the text, as one step for Undo; the insertion point goes to `cell`.
    func replaceTable(_ info: TableInfo, with table: NoteTable, cell: (row: Int, column: Int)? = nil) {
        guard let ts = textStorage, let c = controller else { return }
        let t = table.tidied
        // a table in a side-by-side column stays in its column
        let piece = inColumn(c.render(Doc(paras: [Para(kind: .table(t))])), layoutBlock(at: info.range.location))
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        guard shouldChangeText(in: info.range, replacementString: piece.string) else { return }
        ts.replaceCharacters(in: info.range, with: piece)
        didChangeText()
        let to = cell ?? (info.row, info.column)
        let at = offset(ofRow: min(to.row, t.rows.count - 1), column: min(to.column, t.columns - 1), in: piece)
        let m = marker(in: paragraph(at: info.range.location + at))?.length ?? 0
        setSelectedRange(NSRange(location: info.range.location + at + m, length: 0))
    }

    /// Changes the table the character at `index` is in.
    func changeTable(at index: Int, cell: (row: Int, column: Int)? = nil, _ change: (inout NoteTable, TableInfo) -> Void) {
        guard let info = tableInfo(at: index) else { return }
        var t = info.table
        change(&t, info)
        replaceTable(info, with: t, cell: cell)
    }

    /// Takes a table out of the note.
    func deleteTable(at index: Int) {
        guard let ts = textStorage, let info = tableInfo(at: index), shouldChangeText(in: info.range, replacementString: "") else { return }
        ts.replaceCharacters(in: info.range, with: "")
        didChangeText()
        setSelectedRange(NSRange(location: min(info.range.location, ts.length), length: 0))
    }

    /// Tab in a table: the next cell (after the last one, a new row); Shift-Tab: the cell before.
    private func moveToCell(_ by: Int) {
        guard let info = tableInfo(at: selectedRange().location), let ts = textStorage else { return }
        var n = info.row * info.table.columns + info.column + by
        if n < 0 { return }
        if n >= info.table.rows.count * info.table.columns {
            changeTable(at: selectedRange().location, cell: (info.table.rows.count, 0)) { t, _ in t.insertRow(at: t.rows.count) }
            return
        }
        n = max(0, n)
        let piece = ts.attributedSubstring(from: info.range)
        let at = info.range.location + offset(ofRow: n / info.table.columns, column: n % info.table.columns, in: piece)
        // the whole of the cell's text is selected, ready to be typed over
        var end = at
        while end < NSMaxRange(info.range), block(at: end) === block(at: at) { end = NSMaxRange(paragraph(at: end)) }
        let m = marker(in: paragraph(at: at))?.length ?? 0
        setSelectedRange(NSRange(location: at + m, length: max(0, end - 1 - at - m)))
        scrollRangeToVisible(selectedRange())
    }

    /// Puts a line across the page after the paragraph the insertion point is in, and a new paragraph after the line.
    func insertRule() {
        guard isEditable, let ts = textStorage else { return }
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        var para = paragraph(at: selectedRange().location)
        let hasBreak = para.length > 0 && ns.character(at: NSMaxRange(para) - 1) == 10
        let empty = para.length - (hasBreak ? 1 : 0) == 0
        if !empty {
            // a paragraph with words in it keeps them: the line goes on a paragraph of its own after it
            setSelectedRange(NSRange(location: NSMaxRange(para) - (hasBreak ? 1 : 0), length: 0))
            super.insertNewline(nil)
            para = paragraph(at: selectedRange().location)
            if marker(in: para) != nil { setParagraph(para, kind: .plain, indent: 0, align: .left); para = paragraph(at: selectedRange().location) }
        }
        setParagraph(para, kind: .rule, indent: 0, align: .left)
        para = paragraph(at: min(para.location, ts.length))
        setSelectedRange(NSRange(location: para.location, length: 0))
        insertNewline(nil)   // the rule's own Return: an ordinary paragraph after it
    }

    /// Puts a new, empty table after the paragraph the insertion point is in (after the whole table, when it is in one).
    func insertTable(rows: Int, columns: Int) {
        guard isEditable, let ts = textStorage, let c = controller else { return }
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        var at = selectedRange().location
        // the side-by-side column the table goes into, if the insertion point is in one
        let column = at < ts.length ? layoutBlock(at: at) : nil
        if let info = tableInfo(at: min(at, max(0, ts.length - 1))), block(at: at) != nil { at = NSMaxRange(info.range) }
        else {
            let para = paragraph(at: at)
            let hasBreak = para.length > 0 && ns.character(at: NSMaxRange(para) - 1) == 10
            if para.length - (hasBreak ? 1 : 0) > 0 || marker(in: para) != nil {
                // after a paragraph with words in it: on a new paragraph of its own
                setSelectedRange(NSRange(location: NSMaxRange(para) - (hasBreak ? 1 : 0), length: 0))
                super.insertNewline(nil)
                let fresh = paragraph(at: selectedRange().location)
                if marker(in: fresh) != nil || indent(of: fresh) > 0 { setParagraph(fresh, kind: .plain, indent: 0, align: .left) }
                at = paragraph(at: selectedRange().location).location
            } else { at = para.location }
        }
        let piece = inColumn(c.render(Doc(paras: [Para(kind: .table(NoteTable(rows: rows, columns: columns)))])), column)
        guard shouldChangeText(in: NSRange(location: at, length: 0), replacementString: piece.string) else { return }
        ts.replaceCharacters(in: NSRange(location: at, length: 0), with: piece)
        didChangeText()
        ensureParagraph(after: at + piece.length, in: column)
        setSelectedRange(NSRange(location: at, length: 0))
        scrollRangeToVisible(NSRange(location: at, length: piece.length))
    }

    /// After a table (or things side by side) there is always an ordinary paragraph to click into: at the end of
    /// the note the last line break already makes one; before another table, or at the end of a column, one is put in.
    private func ensureParagraph(after: Int, in column: NSTextTableBlock?) {
        guard let ts = textStorage, let c = controller, after < ts.length else { return }
        let nextIsStructure = column == nil ? innermost(at: after) != nil : (block(at: after) != nil || layoutBlock(at: after) !== column)
        guard nextIsStructure else { return }
        let plain = inColumn(NSAttributedString(string: "\n", attributes: c.plainAttributes()), column)
        guard shouldChangeText(in: NSRange(location: after, length: 0), replacementString: "\n") else { return }
        ts.replaceCharacters(in: NSRange(location: after, length: 0), with: plain)
        didChangeText()
    }

    // MARK: things side by side

    /// Things side by side in the text: all their characters, what they hold, and the column `index` is in.
    struct LayoutInfo {
        var range: NSRange
        var side: SideBySide
        var column: Int
    }

    func layoutInfo(at index: Int) -> LayoutInfo? {
        guard let ts = textStorage, let col = layoutBlock(at: index) else { return nil }
        var start = paragraph(at: index).location, end = NSMaxRange(paragraph(at: index))
        while start > 0, layoutBlock(at: start - 1)?.table === col.table { start = paragraph(at: start - 1).location }
        while end < ts.length, layoutBlock(at: end)?.table === col.table { end = NSMaxRange(paragraph(at: end)) }
        let range = NSRange(location: start, length: end - start)
        guard case .columns(let side)? = RichText.doc(from: ts.attributedSubstring(from: range), standard: standard).paras.first?.kind else { return nil }
        return LayoutInfo(range: range, side: side, column: min(col.startingColumn, side.columns.count - 1))
    }

    /// Puts changed columns in place of the ones in the text, as one step for Undo; the insertion point goes to `column`.
    func replaceLayout(_ info: LayoutInfo, with side: SideBySide, column: Int? = nil) {
        guard let ts = textStorage, let c = controller else { return }
        let tidy = side.tidied
        let piece = c.render(Doc(paras: [Para(kind: .columns(tidy))]))
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        guard shouldChangeText(in: info.range, replacementString: piece.string) else { return }
        ts.replaceCharacters(in: info.range, with: piece)
        didChangeText()
        let want = min(column ?? info.column, tidy.columns.count - 1)
        var at = 0
        piece.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: piece.length)) { style, r, stop in
            if RichText.layoutBlock(of: style as? NSParagraphStyle)?.startingColumn == want { at = r.location; stop.pointee = true }
        }
        setSelectedRange(NSRange(location: info.range.location + at, length: 0))
    }

    func changeLayout(at index: Int, column: Int? = nil, _ change: (inout SideBySide, LayoutInfo) -> Void) {
        guard let info = layoutInfo(at: index) else { return }
        var side = info.side
        change(&side, info)
        replaceLayout(info, with: side, column: column)
    }

    /// Takes the columns away and leaves what was in them, one thing after another.
    func unwrapLayout(at index: Int) {
        guard let ts = textStorage, let c = controller, let info = layoutInfo(at: index) else { return }
        // (the empty paragraph at the end gives the last one its line break)
        let piece = c.render(Doc(paras: info.side.columns.flatMap { $0 } + [Para()]))
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        guard shouldChangeText(in: info.range, replacementString: piece.string) else { return }
        ts.replaceCharacters(in: info.range, with: piece)
        didChangeText()
        setSelectedRange(NSRange(location: info.range.location, length: 0))
    }

    /// Puts new, empty columns after the paragraph the insertion point is in (after the whole table or the whole
    /// set of columns, when it is in one: there are no columns inside a table or inside columns).
    func insertColumns(_ count: Int) {
        guard isEditable, let ts = textStorage, let c = controller else { return }
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        var at = selectedRange().location
        let probe = min(at, max(0, ts.length - 1))
        if at < ts.length, let info = layoutInfo(at: probe) { at = NSMaxRange(info.range) }
        else if at < ts.length, let info = tableInfo(at: probe) { at = NSMaxRange(info.range) }
        else {
            let para = paragraph(at: at)
            let hasBreak = para.length > 0 && ns.character(at: NSMaxRange(para) - 1) == 10
            if para.length - (hasBreak ? 1 : 0) > 0 || marker(in: para) != nil {
                setSelectedRange(NSRange(location: NSMaxRange(para) - (hasBreak ? 1 : 0), length: 0))
                super.insertNewline(nil)
                let fresh = paragraph(at: selectedRange().location)
                if marker(in: fresh) != nil || indent(of: fresh) > 0 { setParagraph(fresh, kind: .plain, indent: 0, align: .left) }
                at = paragraph(at: selectedRange().location).location
            } else { at = para.location }
        }
        let piece = c.render(Doc(paras: [Para(kind: .columns(SideBySide(columns: count)))]))
        guard shouldChangeText(in: NSRange(location: at, length: 0), replacementString: piece.string) else { return }
        ts.replaceCharacters(in: NSRange(location: at, length: 0), with: piece)
        didChangeText()
        ensureParagraph(after: at + piece.length, in: nil)
        setSelectedRange(NSRange(location: at, length: 0))
        scrollRangeToVisible(NSRange(location: at, length: piece.length))
        showColumnGuides(force: true)
    }

    private weak var guideTable: LayoutTable?

    /// The columns the insertion point is in show a faint outline (they have no lines of their own); the others don't.
    func showColumnGuides(force: Bool = false) {
        guard let ts = textStorage else { return }
        let sel = selectedRange()
        let current = isEditable && sel.location < ts.length ? layoutBlock(at: sel.location)?.table as? LayoutTable : nil
        guard force || current !== guideTable else { return }
        guideTable = current
        var any = false
        ts.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: ts.length)) { style, _, _ in
            guard let b = RichText.layoutBlock(of: style as? NSParagraphStyle) else { return }
            b.setBorderColor(b.table === current ? RichText.guideColor : .clear); any = true
        }
        if any { needsDisplay = true }
    }

    private func layoutMenu(at index: Int) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) { let item = menu.addItem(withTitle: title, action: action, keyEquivalent: ""); item.target = self; item.tag = index }
        add("Add Column to the Left", #selector(layoutColumnLeft(_:))); add("Add Column to the Right", #selector(layoutColumnRight(_:)))
        add("Delete This Column", #selector(layoutDeleteColumn(_:)))
        menu.addItem(.separator())
        add("Remove Side by Side (Keep What Is in It)", #selector(layoutUnwrap(_:)))
        if let extra = super.menu(for: NSApp.currentEvent ?? NSEvent()) {
            let wanted: Set<Selector> = [#selector(cut(_:)), #selector(copy(_:)), #selector(paste(_:))]
            let keep = extra.items.filter { $0.action.map(wanted.contains) ?? false }
            if !keep.isEmpty { menu.addItem(.separator()); for item in keep { extra.removeItem(item); menu.addItem(item) } }
        }
        return menu
    }

    @objc private func layoutColumnLeft(_ s: NSMenuItem) { changeLayout(at: s.tag, column: layoutInfo(at: s.tag)?.column) { side, i in side.insertColumn(at: i.column) } }
    @objc private func layoutColumnRight(_ s: NSMenuItem) { changeLayout(at: s.tag, column: layoutInfo(at: s.tag).map { $0.column + 1 }) { side, i in side.insertColumn(at: i.column + 1) } }
    @objc private func layoutDeleteColumn(_ s: NSMenuItem) {
        guard let info = layoutInfo(at: s.tag) else { return }
        if info.side.columns.count <= 1 { unwrapLayout(at: s.tag) } else { changeLayout(at: s.tag, column: max(0, info.column - 1)) { side, i in side.removeColumn(at: i.column) } }
    }
    @objc private func layoutUnwrap(_ s: NSMenuItem) { unwrapLayout(at: s.tag) }

    /// The line between two columns that is under `point`: the column to its left, and a character in it.
    func layoutEdge(at point: NSPoint) -> (column: Int, index: Int)? {
        guard let lm = layoutManager, let ts = textStorage, let at = nearestCharacter(toPoint: point), let col = layoutBlock(at: at) else { return nil }
        var start = paragraph(at: at).location, end = NSMaxRange(paragraph(at: at))
        while start > 0, layoutBlock(at: start - 1) === col { start = paragraph(at: start - 1).location }
        while end < ts.length, layoutBlock(at: end) === col { end = NSMaxRange(paragraph(at: end)) }
        let glyphs = lm.glyphRange(forCharacterRange: NSRange(location: start, length: max(1, end - start)), actualCharacterRange: nil)
        var rect = lm.boundsRect(for: col, glyphRange: glyphs)
        rect.origin.x += textContainerOrigin.x; rect.origin.y += textContainerOrigin.y
        guard rect.insetBy(dx: -5, dy: 0).contains(point) else { return nil }
        if abs(point.x - rect.maxX) <= 4 { return (col.startingColumn, at) }
        if abs(point.x - rect.minX) <= 4, col.startingColumn > 0 { return (col.startingColumn - 1, at) }
        return nil
    }

    /// Follows a drag on the line between two columns; on letting go the column has its new width (one step for Undo).
    private func dragLayoutEdge(from down: NSEvent) -> Bool {
        let startPoint = convert(down.locationInWindow, from: nil)
        guard isEditable, let window, let lm = layoutManager, let ts = textStorage,
              let hit = layoutEdge(at: startPoint), let info = layoutInfo(at: hit.index), hit.column < info.side.widths.count else { return false }
        var blocks: [NSTextTableBlock] = []
        ts.enumerateAttribute(.paragraphStyle, in: info.range) { style, _, _ in
            if let b = RichText.layoutBlock(of: style as? NSParagraphStyle), b.startingColumn == hit.column, !blocks.contains(where: { $0 === b }) { blocks.append(b) }
        }
        let scale = CGFloat(standard.scale), original = info.side.widths[hit.column]
        func show(_ points: Double) {
            for b in blocks { b.setContentWidth(CGFloat(points) * scale, type: .absoluteValueType) }
            lm.invalidateLayout(forCharacterRange: info.range, actualCharacterRange: nil)
            needsDisplay = true
        }
        var newSize: Double?
        NSCursor.resizeLeftRight.set()
        while let e = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            if e.type == .leftMouseUp { break }
            let moved = Double((convert(e.locationInWindow, from: nil).x - startPoint.x) / scale)
            newSize = min(max(((original + moved) * 2).rounded() / 2, NoteTable.widthRange.lowerBound), NoteTable.widthRange.upperBound)
            show(newSize!)
        }
        NSCursor.arrow.set()
        guard let size = newSize else { placeInsertionPoint(at: startPoint); return true }
        show(original)   // back as it was, so Undo has the true "before"; then the real change
        guard abs(size - original) >= 0.5 else { return true }
        var side = info.side
        side.widths[hit.column] = size
        replaceLayout(info, with: side)
        showColumnGuides(force: true)
        return true
    }

    /// Pasted text: inside a table cell, tables and lines across the page become ordinary paragraphs (no table in a table).
    func pasteDoc(_ doc: Doc) {
        guard let c = controller, let ts = textStorage else { return }
        let at = selectedRange().location
        guard at < ts.length, let existing = style(at: at), !existing.textBlocks.isEmpty else { insertStyled(c.render(doc)); return }
        if block(at: at) != nil {
            // in a table cell: only ordinary paragraphs, and they take on the cell (and the column it may be in)
            let piece = NSMutableAttributedString(attributedString: c.render(doc.flattened))
            piece.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: piece.length)) { style, range, _ in
                let m = ((style as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                m.textBlocks = existing.textBlocks
                piece.addAttribute(.paragraphStyle, value: m, range: range)
            }
            insertStyled(piece)
        } else {
            // in a side-by-side column: tables are welcome, other columns are opened out
            insertStyled(inColumn(c.render(doc.withoutColumns), layoutBlock(at: at)))
        }
    }

    private func tableMenu(at index: Int) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, to m: NSMenu? = nil, object: Any? = nil) {
            let item = (m ?? menu).addItem(withTitle: title, action: action, keyEquivalent: ""); item.target = self; item.tag = index; item.representedObject = object
        }
        add("Add Row Above", #selector(tableRowAbove(_:))); add("Add Row Below", #selector(tableRowBelow(_:)))
        add("Add Column to the Left", #selector(tableColumnLeft(_:))); add("Add Column to the Right", #selector(tableColumnRight(_:)))
        menu.addItem(.separator())
        add("Delete This Row", #selector(tableDeleteRow(_:))); add("Delete This Column", #selector(tableDeleteColumn(_:)))
        menu.addItem(.separator())
        let colors = NSMenu()
        add("No Colour", #selector(tableCellColor(_:)), to: colors, object: "")
        colors.addItem(.separator())
        for c in RichText.cellColors { add(c.name, #selector(tableCellColor(_:)), to: colors, object: c.hex) }
        for item in colors.items where item.representedObject as? String != "" {
            if let hex = item.representedObject as? String, let color = RichText.color(hex: hex) {
                let swatch = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { r in
                    color.setFill(); NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3).fill()
                    NSColor.tertiaryLabelColor.setStroke(); NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3).stroke(); return true
                }
                item.image = swatch
            }
        }
        let colorItem = menu.addItem(withTitle: "Cell Colour", action: nil, keyEquivalent: ""); colorItem.submenu = colors
        add("Table Size…", #selector(tableSize(_:)))
        menu.addItem(.separator())
        add("Delete Table", #selector(tableDelete(_:)))
        if let extra = super.menu(for: NSApp.currentEvent ?? NSEvent()) {
            // the usual Cut / Copy / Paste stay within reach
            let wanted: Set<Selector> = [#selector(cut(_:)), #selector(copy(_:)), #selector(paste(_:))]
            let keep = extra.items.filter { $0.action.map(wanted.contains) ?? false }
            if !keep.isEmpty { menu.addItem(.separator()); for item in keep { extra.removeItem(item); menu.addItem(item) } }
        }
        return menu
    }

    @objc private func tableRowAbove(_ s: NSMenuItem) { changeTable(at: s.tag, cell: tableInfo(at: s.tag).map { ($0.row, $0.column) }) { t, i in t.insertRow(at: i.row) } }
    @objc private func tableRowBelow(_ s: NSMenuItem) { changeTable(at: s.tag, cell: tableInfo(at: s.tag).map { ($0.row + 1, $0.column) }) { t, i in t.insertRow(at: i.row + 1) } }
    @objc private func tableColumnLeft(_ s: NSMenuItem) { changeTable(at: s.tag, cell: tableInfo(at: s.tag).map { ($0.row, $0.column) }) { t, i in t.insertColumn(at: i.column) } }
    @objc private func tableColumnRight(_ s: NSMenuItem) { changeTable(at: s.tag, cell: tableInfo(at: s.tag).map { ($0.row, $0.column + 1) }) { t, i in t.insertColumn(at: i.column + 1) } }
    @objc private func tableDeleteRow(_ s: NSMenuItem) {
        guard let info = tableInfo(at: s.tag) else { return }
        if info.table.rows.count <= 1 { deleteTable(at: s.tag) } else { changeTable(at: s.tag, cell: (max(0, info.row - 1), info.column)) { t, i in t.removeRow(at: i.row) } }
    }
    @objc private func tableDeleteColumn(_ s: NSMenuItem) {
        guard let info = tableInfo(at: s.tag) else { return }
        if info.table.columns <= 1 { deleteTable(at: s.tag) } else { changeTable(at: s.tag, cell: (info.row, max(0, info.column - 1))) { t, i in t.removeColumn(at: i.column) } }
    }
    @objc private func tableCellColor(_ s: NSMenuItem) {
        let hex = s.representedObject as? String
        changeTable(at: s.tag) { t, i in t.rows[i.row][i.column].background = (hex ?? "").isEmpty ? nil : hex }
    }
    @objc private func tableSize(_ s: NSMenuItem) { controller?.onTableSize?(s.tag) }
    @objc private func tableDelete(_ s: NSMenuItem) { deleteTable(at: s.tag) }

    // MARK: clicking in a table cell

    /// Every table cell in the note: its block and the characters in it (a cell's paragraphs are one after another).
    private func tableCells() -> [(block: NSTextTableBlock, range: NSRange)] {
        guard let ts = textStorage else { return [] }
        var out: [(block: NSTextTableBlock, range: NSRange)] = []
        ts.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: ts.length)) { style, range, _ in
            guard let b = RichText.block(of: style as? NSParagraphStyle) else { return }
            if let last = out.last, last.block === b, NSMaxRange(last.range) == range.location { out[out.count - 1].range.length += range.length }
            else { out.append((b, range)) }
        }
        return out
    }

    /// Where the insertion point belongs for a click at `point` that is inside a table cell — when AppKit would put
    /// it somewhere else. In a table that sits in a side-by-side column, AppKit takes a click in the top or bottom
    /// few points of a cell (its padding) for a click on another paragraph, so much of each cell could not be clicked
    /// into (Matt's bug, Dec 7 2026). nil = not in a cell, or AppKit has it right.
    func cellHit(at point: NSPoint) -> Int? {
        guard let lm = layoutManager else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        // the cell under the point: the smallest one whose rectangle holds it (in a table inside a column the
        // rectangles AppKit reports can overlap)
        var found: (cell: (block: NSTextTableBlock, range: NSRange), glyphs: NSRange, area: CGFloat)?
        for cell in tableCells() {
            let glyphs = lm.glyphRange(forCharacterRange: cell.range, actualCharacterRange: nil)
            let rect = lm.boundsRect(for: cell.block, glyphRange: glyphs)
            guard rect.contains(p), rect.width > 0, rect.height > 0 else { continue }
            if found == nil || rect.width * rect.height < found!.area { found = (cell, glyphs, rect.width * rect.height) }
        }
        guard let found else { return nil }
        let range = found.cell.range
        let natural = characterIndexForInsertion(at: point)
        if natural >= range.location && natural < NSMaxRange(range) { return nil }
        // worked out here, without AppKit's own mapping: the cell's line nearest the click, then the gap between
        // two letters of that line nearest the click
        var line: (rect: NSRect, used: NSRect, glyphs: NSRange, distance: CGFloat)?
        lm.enumerateLineFragments(forGlyphRange: found.glyphs) { rect, used, _, glyphRange, _ in
            let d = p.y < rect.minY ? rect.minY - p.y : (p.y > rect.maxY ? p.y - rect.maxY : 0)
            if line == nil || d < line!.distance { line = (rect, used, glyphRange, d) }
        }
        guard let line, line.glyphs.length > 0 else { return range.location }
        var index = lm.characterIndexForGlyph(at: line.glyphs.location)
        for g in line.glyphs.location..<NSMaxRange(line.glyphs) {
            let left = line.rect.minX + lm.location(forGlyphAt: g).x
            let right = g + 1 < NSMaxRange(line.glyphs) ? line.rect.minX + lm.location(forGlyphAt: g + 1).x : line.used.maxX
            guard p.x > (left + right) / 2 else { break }
            index = lm.characterIndexForGlyph(at: g) + 1
        }
        // not past the line's own line break, and never out of the cell
        if index > range.location, index <= ns.length, ns.character(at: index - 1) == 10 { index -= 1 }
        return min(max(index, range.location), NSMaxRange(range) - 1)
    }

    /// An ordinary click at `point`: the insertion point goes there (into the cell, when it is in one).
    private func placeInsertionPoint(at point: NSPoint) {
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: cellHit(at: point) ?? characterIndexForInsertion(at: point), length: 0))
    }

    // MARK: dragging a table's lines to resize a column or a row

    enum TableEdge: Equatable { case column(Int), row(Int) }

    /// The column or row line of a table that is under `point` (within a few points), with the table it belongs to.
    func tableEdge(at point: NSPoint) -> (edge: TableEdge, index: Int)? {
        guard let lm = layoutManager, let at = nearestCharacter(toPoint: point), let cell = block(at: at) else { return nil }
        // the cell's own rectangle
        var end = at
        while let ts = textStorage, end < ts.length, block(at: end) === cell { end = NSMaxRange(paragraph(at: end)) }
        var start = paragraph(at: at).location
        while start > 0, block(at: start - 1) === cell { start = paragraph(at: start - 1).location }
        let glyphs = lm.glyphRange(forCharacterRange: NSRange(location: start, length: max(1, end - start)), actualCharacterRange: nil)
        var rect = lm.boundsRect(for: cell, glyphRange: glyphs)
        rect.origin.x += textContainerOrigin.x; rect.origin.y += textContainerOrigin.y
        guard rect.insetBy(dx: -5, dy: -5).contains(point) else { return nil }
        let reach: CGFloat = 3
        if abs(point.x - rect.maxX) <= reach { return (.column(cell.startingColumn), at) }
        if abs(point.x - rect.minX) <= reach, cell.startingColumn > 0 { return (.column(cell.startingColumn - 1), at) }
        if abs(point.y - rect.maxY) <= reach { return (.row(cell.startingRow), at) }
        if abs(point.y - rect.minY) <= reach, cell.startingRow > 0 { return (.row(cell.startingRow - 1), at) }
        return nil
    }

    /// Follows a drag on a column or row line, showing the new size as it goes; on letting go the table is changed
    /// (as one step for Undo). True when the press was on such a line.
    private func dragTableEdge(from down: NSEvent) -> Bool {
        let startPoint = convert(down.locationInWindow, from: nil)
        guard isEditable, let window, let lm = layoutManager, let ts = textStorage,
              let hit = tableEdge(at: startPoint), let info = tableInfo(at: hit.index) else { return false }
        // every cell's block of the table, to show the size while dragging
        var blocks: [NSTextTableBlock] = []
        ts.enumerateAttribute(.paragraphStyle, in: info.range) { style, _, _ in
            if let b = RichText.block(of: style as? NSParagraphStyle), !blocks.contains(where: { $0 === b }) { blocks.append(b) }
        }
        let scale = CGFloat(standard.scale)
        var newSize: Double?
        func show(_ points: Double) {
            for b in blocks {
                switch hit.edge {
                case .column(let c) where b.startingColumn == c: b.setContentWidth(CGFloat(points) * scale, type: .absoluteValueType)
                case .row(let r) where b.startingRow == r: b.setValue(CGFloat(points) * scale, type: .absoluteValueType, for: .minimumHeight)
                default: break
                }
            }
            lm.invalidateLayout(forCharacterRange: info.range, actualCharacterRange: nil)
            needsDisplay = true
        }
        let original: Double
        switch hit.edge {
        case .column(let c): original = info.table.widths[c]; NSCursor.resizeLeftRight.set()
        case .row(let r):
            // a row with no set height starts from the height it has now
            var h = info.table.heights[r]
            if h <= 0, let b = blocks.first(where: { $0.startingRow == r }) {
                var first = info.range.location
                ts.enumerateAttribute(.paragraphStyle, in: info.range) { style, range, stop in
                    if RichText.block(of: style as? NSParagraphStyle) === b { first = range.location; stop.pointee = true }
                }
                let g = lm.glyphRange(forCharacterRange: NSRange(location: first, length: 1), actualCharacterRange: nil)
                h = Double((lm.boundsRect(for: b, glyphRange: g).height - 2 * RichText.cellPadding * scale) / scale)
            }
            original = max(0, h); NSCursor.resizeUpDown.set()
        }
        while let e = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            let p = convert(e.locationInWindow, from: nil)
            let moved: Double
            switch hit.edge {
            case .column: moved = Double((p.x - startPoint.x) / scale)
            case .row: moved = Double((p.y - startPoint.y) / scale)
            }
            if e.type == .leftMouseUp { break }
            let lower = { if case .column = hit.edge { return NoteTable.widthRange.lowerBound }; return 12.0 }()
            newSize = min(max(((original + moved) * 2).rounded() / 2, lower), NoteTable.widthRange.upperBound)
            show(newSize!)
        }
        NSCursor.arrow.set()
        guard let size = newSize, abs(size - original) >= 0.5 else {
            // pressed on a line but not dragged: an ordinary click, so the insertion point goes where it was clicked
            if newSize != nil { showOriginal() }
            placeInsertionPoint(at: startPoint)
            return true
        }
        showOriginal()   // back as it was, so Undo has the true "before"; then the real change
        var t = info.table
        switch hit.edge {
        case .column(let c): t.widths[c] = size
        case .row(let r): t.heights[r] = size
        }
        replaceTable(info, with: t)
        return true

        func showOriginal() {
            switch hit.edge {
            case .column: show(original)
            case .row(let r):
                if info.table.heights[r] > 0 { show(info.table.heights[r]) } else {
                    for b in blocks where b.startingRow == r { b.setValue(0, type: .absoluteValueType, for: .minimumHeight) }
                    lm.invalidateLayout(forCharacterRange: info.range, actualCharacterRange: nil)
                }
            }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.userInfo?["mynotes"] != nil { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: ["mynotes": true]))
    }

    /// Over a column or row line of a table the pointer shows that the line can be dragged.
    override func mouseMoved(with event: NSEvent) {
        if isEditable, let hit = tableEdge(at: convert(event.locationInWindow, from: nil)) {
            if case .column = hit.edge { NSCursor.resizeLeftRight.set() } else { NSCursor.resizeUpDown.set() }
            return
        }
        if isEditable, layoutEdge(at: convert(event.locationInWindow, from: nil)) != nil { NSCursor.resizeLeftRight.set(); return }
        super.mouseMoved(with: event)
    }

    // MARK: a link's own menu, and changing it

    /// What a link is: where it is in the text, the name shown, where it goes, and whether it is an attached file.
    struct LinkInfo: Equatable {
        var range: NSRange
        var name: String
        var target: String
        var fileName: String?
    }

    func linkInfo(at index: Int) -> LinkInfo? {
        guard let ts = textStorage, let range = linkRange(at: index) else { return nil }
        let attributes = ts.attributes(at: range.location, effectiveRange: nil)
        let file = RichText.fileName(attributes[.link])
        let runs = RichText.doc(from: ts.attributedSubstring(from: range), standard: standard).paras.first?.runs ?? []
        // (a web address as it was written, not as the Mac spells it to open it)
        let target = RichText.target(of: attributes) ?? ""
        return LinkInfo(range: range, name: runs.map(\.text).joined(), target: target, fileName: file)
    }

    /// Gives the link at `index` another name and (for a web link) another address, as one step for Undo. The
    /// styling of its first character is kept. A picture shown in the note keeps being a picture; its name is what
    /// its link says when pictures are shown as links.
    @discardableResult
    func changeLink(at index: Int, name: String, target: String?) -> Bool {
        guard let ts = textStorage, let c = controller, let info = linkInfo(at: index) else { return false }
        let newName = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        var run = RichText.doc(from: ts.attributedSubstring(from: info.range), standard: standard).paras.first?.runs.first ?? Run("")
        run.link = info.fileName == nil ? (target ?? info.target) : info.target
        run.text = newName.isEmpty ? (info.fileName ?? run.link ?? info.name) : newName
        guard run.text != info.name || run.link != info.target else { return false }
        let piece = NSMutableAttributedString(attributedString: c.render(Doc(paras: [Para(runs: [run])])))
        if let style = ts.attribute(.paragraphStyle, at: info.range.location, effectiveRange: nil) {
            piece.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: piece.length))
        }
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        guard shouldChangeText(in: info.range, replacementString: piece.string) else { return false }
        ts.replaceCharacters(in: info.range, with: piece)
        didChangeText()
        setSelectedRange(NSRange(location: info.range.location + piece.length, length: 0))
        return true
    }

    /// Takes the link off some words, leaving the words (a web link only; an attached file's link is the file).
    func removeLink(at index: Int) {
        guard let ts = textStorage, let info = linkInfo(at: index), info.fileName == nil else { return }
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        guard shouldChangeText(in: info.range, replacementString: nil) else { return }
        ts.removeAttribute(.link, range: info.range)
        didChangeText()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let i = characterIndex(at: event), let info = linkInfo(at: i) else {
            if isEditable, let at = nearestCharacter(to: event) {
                if block(at: at) != nil { return tableMenu(at: at) }
                if layoutBlock(at: at) != nil { return layoutMenu(at: at) }
            }
            return super.menu(for: event)
        }
        // our own menu for a link or picture: the system's "Edit Link…" can only change the address
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) { let item = menu.addItem(withTitle: title, action: action, keyEquivalent: ""); item.target = self; item.tag = i }
        let toNote = Doc.noteID(info.target) != nil
        add(toNote ? "Open Note" : (info.fileName == nil ? "Open Link" : "Open"), #selector(openLinkFromMenu(_:)))
        if isEditable {
            add(info.fileName == nil ? "Edit Link…" : "Edit Name…", #selector(editLinkFromMenu(_:)))
            if info.fileName == nil { add("Remove Link", #selector(removeLinkFromMenu(_:))) }
        }
        // (a link to a note has no address anyone would paste somewhere)
        if !toNote {
            menu.addItem(.separator())
            add(info.fileName == nil ? "Copy Address" : "Copy Name", #selector(copyLinkFromMenu(_:)))
        }
        return menu
    }

    @objc private func openLinkFromMenu(_ sender: NSMenuItem) {
        guard let info = linkInfo(at: sender.tag) else { return }
        if let name = info.fileName { controller?.onOpenFile?(name) } else if let url = URL(string: info.target) { controller?.onOpenLink?(url) }
    }
    @objc private func editLinkFromMenu(_ sender: NSMenuItem) { controller?.onEditLink?(sender.tag) }
    @objc private func removeLinkFromMenu(_ sender: NSMenuItem) { removeLink(at: sender.tag) }
    @objc private func copyLinkFromMenu(_ sender: NSMenuItem) {
        guard let info = linkInfo(at: sender.tag) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(info.fileName ?? info.target, forType: .string)
    }

    // MARK: moving a picture or a link by dragging it

    /// The whole of the link (or picture) the character at `index` belongs to.
    func linkRange(at index: Int) -> NSRange? {
        guard let ts = textStorage, index < ts.length, let link = ts.attribute(.link, at: index, effectiveRange: nil) else { return nil }
        // one link can be several runs (part of it bold): widen while the neighbours carry the same link
        func same(_ at: Int) -> Bool { (ts.attribute(.link, at: at, effectiveRange: nil) as AnyObject?)?.isEqual(link) ?? false }
        let para = paragraph(at: index)
        var start = index, end = index + 1
        while start > para.location, same(start - 1) { start -= 1 }
        while end < NSMaxRange(para), end < ts.length, same(end) { end += 1 }
        return NSRange(location: start, length: end - start)
    }

    /// Follows the mouse after a press on a link or picture. Returns false when the button came up without a drag
    /// (a click); true when it was dragged, in which case the piece has been moved to where it was let go.
    private func dragLink(_ range: NSRange, from down: NSEvent) -> Bool {
        guard let window else { return false }
        let start = down.locationInWindow
        var dragging = false
        while let e = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            let p = e.locationInWindow
            if e.type == .leftMouseUp {
                if dragging {
                    NSCursor.arrow.set()
                    moveLink(range, to: characterIndexForInsertion(at: convert(p, from: nil)))
                }
                return dragging
            }
            if !dragging, hypot(p.x - start.x, p.y - start.y) < 4 { continue }
            dragging = true
            NSCursor.closedHand.set()
            autoscroll(with: e)
            // the insertion point shows where it would land
            setSelectedRange(NSRange(location: dropIndex(characterIndexForInsertion(at: convert(p, from: nil)), moving: range), length: 0))
        }
        return dragging
    }

    /// Where a piece dropped at `index` really goes: never inside a list marker, and nowhere when dropped on itself.
    func dropIndex(_ index: Int, moving range: NSRange) -> Int {
        guard let ts = textStorage else { return index }
        var i = max(0, min(index, ts.length))
        let para = paragraph(at: i)
        if let m = marker(in: para), i < para.location + m.length { i = para.location + m.length }
        if i > range.location && i < NSMaxRange(range) { i = range.location }
        return i
    }

    /// Moves a link or picture to another place in the note, as one step for Undo. It takes on the paragraph it
    /// lands in (its indent, list and alignment). Returns false when that is where it already was.
    @discardableResult
    func moveLink(_ range: NSRange, to index: Int) -> Bool {
        guard let ts = textStorage, range.length > 0, NSMaxRange(range) <= ts.length else { return false }
        let at = dropIndex(index, moving: range)
        guard at < range.location || at > NSMaxRange(range) else { setSelectedRange(NSRange(location: NSMaxRange(range), length: 0)); return false }
        let piece = NSMutableAttributedString(attributedString: ts.attributedSubstring(from: range))
        // the paragraph style of where it lands, so one paragraph never ends up with two styles
        let styleAt = at < ts.length ? at : max(0, ts.length - 1)
        if ts.length > 0, let style = ts.attribute(.paragraphStyle, at: at > 0 && (at == ts.length || ns.character(at: at - 1) != 10) ? at - 1 : styleAt, effectiveRange: nil) {
            piece.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: piece.length))
        }
        let dest = at > range.location ? at - range.length : at
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        guard shouldChangeText(in: range, replacementString: "") else { return false }
        ts.replaceCharacters(in: range, with: "")
        didChangeText()
        guard shouldChangeText(in: NSRange(location: dest, length: 0), replacementString: piece.string) else { return false }
        ts.replaceCharacters(in: NSRange(location: dest, length: 0), with: piece)
        didChangeText()
        setSelectedRange(NSRange(location: dest + piece.length, length: 0))
        scrollRangeToVisible(NSRange(location: dest, length: piece.length))
        return true
    }

    // MARK: copy, paste, drop

    override func copy(_ sender: Any?) {
        super.copy(sender)
        addMarkup()
    }

    override func cut(_ sender: Any?) {
        let sel = selectedRange()
        let markup = sel.length > 0 ? textStorage.map { RichText.doc(from: $0.attributedSubstring(from: sel), standard: standard).markup } : nil
        super.cut(sender)
        if let markup { put(markup) }
    }

    /// What goes to other apps when text is copied or dragged out: the same as ever, except that a numbered item's
    /// number and a checkbox — which are drawn here, not typed — go as characters ("2." / "☐" / "☑"), so a list
    /// pasted into a mail still has its numbers. A selection that starts at an item's first word takes the item's
    /// number with it. (A paste inside the app uses the note's own form, which `copy` puts beside this.)
    override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        // (the text view asks under the old names of these kinds as well as the new)
        let asWords = type == .string || type.rawValue == "NSStringPboardType"
        let asRTF = type == .rtf || type.rawValue == "NSRTFPboardType"
        let asRTFD = type == .rtfd || type.rawValue == "NSRTFDPboardType"
        guard asWords || asRTF || asRTFD, let ts = textStorage, selectedRanges.count == 1 else { return super.writeSelection(to: pboard, type: type) }
        var sel = selectedRange()
        guard sel.length > 0, NSMaxRange(sel) <= ts.length else { return super.writeSelection(to: pboard, type: type) }
        let first = paragraph(at: sel.location)
        if let m = marker(in: first), m.name != "rule", sel.location == first.location + m.length { sel = NSRange(location: first.location, length: sel.length + m.length) }
        var drawn = false
        ts.enumerateAttribute(.noteMarker, in: sel) { value, _, stop in
            if let name = value as? String, name == "number" || name == "check" || name == "checked" { drawn = true; stop.pointee = true }
        }
        guard drawn else { return super.writeSelection(to: pboard, type: type) }
        let out = NoteTextView.spelledOut(ts.attributedSubstring(from: sel))
        let all = NSRange(location: 0, length: out.length)
        if asWords { return pboard.setString(out.string, forType: type) }
        let data = asRTF ? out.rtf(from: all, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
                         : out.rtfd(from: all, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
        guard let data else { return super.writeSelection(to: pboard, type: type) }
        return pboard.setData(data, forType: type)
    }

    /// Some of the note's text with what is drawn at the start of list items written out as characters.
    static func spelledOut(_ text: NSAttributedString) -> NSAttributedString {
        let out = NSMutableAttributedString(attributedString: text)
        var marks: [(range: NSRange, words: String)] = []
        out.enumerateAttribute(.attachment, in: NSRange(location: 0, length: out.length)) { value, range, _ in
            guard let cell = (value as? NSTextAttachment)?.attachmentCell else { return }
            if let number = cell as? NumberCell { marks.append((range, number.label)) }
            else if let box = cell as? CheckboxCell { marks.append((range, box.checked ? "☑" : "☐")) }
        }
        for mark in marks.reversed() {
            var attributes = out.attributes(at: mark.range.location, effectiveRange: nil)
            attributes[.attachment] = nil; attributes[.noteMarker] = nil
            out.replaceCharacters(in: mark.range, with: NSAttributedString(string: mark.words, attributes: attributes))
        }
        return out
    }

    /// Beside what AppKit copies, the selection in the note file's own form, so a paste inside the app keeps its
    /// styling, lists and links.
    private func addMarkup() {
        let sel = selectedRange()
        guard sel.length > 0, let ts = textStorage else { return }
        put(RichText.doc(from: ts.attributedSubstring(from: sel), standard: standard).markup)
    }

    /// The Mac's colour window (open for a colour code's "Other…" in Settings) sends every colour picked in it to
    /// the text being edited as well. A note has no text colours, so nothing here takes one.
    override func changeColor(_ sender: Any?) {}

    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            controller?.onAttachFiles?(urls); return
        }
        if let clip = NoteTextView.clipboard(), let c = controller {
            // from another note: its attached files are copied into this one first, and the links follow them
            var doc = Doc.parse(clip.markup)
            if let adopt = c.onPasteFromNote, let source = clip.source, !source.isEmpty { doc = adopt(doc, source) }
            pasteDoc(doc); return
        }
        if let words = pb.string(forType: .string) { pasteWords(words, sender); return }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pb.data(forType: type) { controller?.onAttachPicture?(data, type == .png ? "png" : "tiff"); return }
        }
        super.paste(sender)
    }

    /// Words from another app come in as plain words, as they always did — and a web address among them becomes a
    /// link, so it can be clicked (Matt, Dec 12 2026). An address pasted over some chosen words makes those words
    /// the link instead. One step for Undo either way.
    private func pasteWords(_ words: String, _ sender: Any?) {
        keepOutOfTheMarker(before: words)
        guard let ts = textStorage, !Links.webAddresses(in: words).isEmpty else { pasteAsPlainText(sender); return }
        let sel = selectedRange()
        if let address = Links.loneWebAddress(words), let url = URL(string: address), canBecomeLink(sel), shouldChangeText(in: sel, replacementString: nil) {
            ts.addAttribute(.link, value: url, range: sel)
            didChangeText()
            setSelectedRange(NSRange(location: NSMaxRange(sel), length: 0))
            return
        }
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        pasteAsPlainText(sender)
        // what went in is from where the selection began to where the insertion point is now
        let end = selectedRange().location
        guard end > sel.location, end <= ts.length else { return }
        let pasted = NSRange(location: sel.location, length: end - sel.location)
        for found in Links.webAddresses(in: ns.substring(with: pasted)) {
            let range = NSRange(location: pasted.location + found.range.location, length: found.range.length)
            guard let url = URL(string: found.address), shouldChangeText(in: range, replacementString: nil) else { continue }
            ts.addAttribute(.link, value: url, range: range)
            didChangeText()
        }
    }

    /// Whether some chosen words can be made into a link: ordinary words of one paragraph, not a link, picture,
    /// list marker or web address already.
    private func canBecomeLink(_ range: NSRange) -> Bool {
        guard let ts = textStorage, range.length > 0, NSMaxRange(range) <= ts.length else { return false }
        let chosen = ns.substring(with: range)
        guard !chosen.contains("\n"), !chosen.contains("\u{FFFC}"), !chosen.trimmingCharacters(in: .whitespaces).isEmpty, Links.webAddresses(in: chosen).isEmpty else { return false }
        var plain = true
        ts.enumerateAttributes(in: range) { a, _, stop in
            if a[.link] != nil || a[.attachment] != nil || a[.noteMarker] != nil { plain = false; stop.pointee = true }
        }
        return plain
    }

    /// Puts styled text in place of the selection, as one step that can be undone. With the insertion point in
    /// front of a list item's marker (where a drop on the bullet lands, or ⌘←) it goes to the start of the item's
    /// words, and on a line across the page into a new paragraph after the line: put in front of the marker it
    /// made the marker a stray one, which was then tidied away.
    func insertStyled(_ text: NSAttributedString) {
        guard let ts = textStorage else { return }
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        keepOutOfTheMarker(before: text.string)
        let sel = selectedRange()
        let text = fitted(text, at: sel.location)
        guard shouldChangeText(in: sel, replacementString: text.string) else { return }
        ts.replaceCharacters(in: sel, with: text)
        // (the markers are tidied once the insertion point is in its place)
        holdTidying = true
        didChangeText()
        holdTidying = false
        setSelectedRange(NSRange(location: sel.location + text.length, length: 0))
        tidyMarkers()
        fitHeadings()
    }

    /// Text with no line break in it (a link, an attached file, a dropped note, pasted words) joins the paragraph it
    /// goes into, so it takes that paragraph's look. The first character of a paragraph decides the look of all of
    /// it: put in at the start of a table cell with a look of its own, it took the cell out of its table (and a
    /// column's words out of the columns, or a centred line off the centre). A list item put in at the start of a
    /// line still makes the line an item, in the same cell or column.
    private func fitted(_ text: NSAttributedString, at location: Int) -> NSAttributedString {
        guard let ts = textStorage, text.length > 0, !text.string.contains("\n") else { return text }
        let para = paragraph(at: location)
        let style = para.location < ts.length ? ts.attribute(.paragraphStyle, at: para.location, effectiveRange: nil) as? NSParagraphStyle
                                              : typingAttributes[.paragraphStyle] as? NSParagraphStyle
        guard let here = style else { return text }
        let out = NSMutableAttributedString(attributedString: text)
        let whole = NSRange(location: 0, length: out.length)
        if location == para.location, text.attribute(.noteMarker, at: 0, effectiveRange: nil) != nil {
            out.enumerateAttribute(.paragraphStyle, in: whole) { value, range, _ in
                let m = ((value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                m.textBlocks = here.textBlocks
                out.addAttribute(.paragraphStyle, value: m, range: range)
            }
        } else {
            out.addAttribute(.paragraphStyle, value: here, range: whole)
        }
        // and the colours words have there: in a coloured table cell dark words (links keep theirs) and the light
        // yellow behind highlighted ones, as when the note is opened. (Pasted or dropped into such a cell, words
        // kept the look's own colours: white words, and the dark look's highlight, on a light cell.)
        let words = RichText.wordColor(in: here), highlight = RichText.highlightColor(in: here)
        out.enumerateAttributes(in: whole) { a, range, _ in
            guard a[.noteMarker] == nil else { return }
            if a[.link] == nil { out.addAttribute(.foregroundColor, value: words, range: range) }
            if a[.noteHighlight] != nil { out.addAttribute(.backgroundColor, value: highlight, range: range) }
        }
        return out
    }

    /// After any change to the text: a list marker that ended up in the middle of a line is taken out (a marker
    /// only means something at the start of its paragraph). So is a second marker right behind a paragraph's own:
    /// two of the same kind, one after the other, look like one long marker and were missed. And words that came
    /// in looking like more of the marker — words read in right after a marker take on the look of the character
    /// before them — are made ordinary words: as part of the marker they were drawn grey and left out when the
    /// note was saved.
    func tidyMarkers() {
        guard let ts = textStorage, !holdTidying else { return }
        holdTidying = true
        defer { holdTidying = false }
        var stray: [NSRange] = [], words: [NSRange] = []
        ts.enumerateAttribute(.noteMarker, in: NSRange(location: 0, length: ts.length)) { value, range, _ in
            guard value != nil else { return }
            // paragraph by paragraph (what looks like one marker can run on past a line break)
            var at = range.location
            while at < NSMaxRange(range) {
                var start = 0, next = 0, contentsEnd = 0
                self.ns.getParagraphStart(&start, end: &next, contentsEnd: &contentsEnd, for: NSRange(location: at, length: 0))
                // the part in this paragraph; a line break is never taken out here
                let end = min(NSMaxRange(range), contentsEnd)
                let piece = NSRange(location: at, length: max(0, end - at))
                at = max(next, at + 1)
                guard piece.length > 0 else { continue }
                guard piece.location == start else { stray.append(piece); continue }
                // the paragraph's own marker stays; what follows it is another marker (out) or words (kept)
                let own = self.markerLength(at: start, before: end)
                // a line of words read in with the marker's look (the second line of words dropped right behind a
                // marker): not a marker at all, but words, which were shown and not saved. (A bullet alone, its gap
                // taken away, is still the bullet.)
                if own == 0, piece.length > 1 || !self.isMarkerSign(at: start) { words.append(piece); continue }
                guard own > 0 else { continue }
                var i = start + own, from = start + own
                while i < end {
                    let second = self.markerLength(at: i, before: end)
                    if second == 0 { i += 1; continue }
                    if i > from { words.append(NSRange(location: from, length: i - from)) }
                    stray.append(NSRange(location: i, length: second))
                    i += second; from = i
                }
                if i > from { words.append(NSRange(location: from, length: i - from)) }
            }
        }
        for r in words where shouldChangeText(in: r, replacementString: nil) {
            ts.removeAttribute(.noteMarker, range: r)
            ts.addAttribute(.foregroundColor, value: NSColor.labelColor, range: r)
            didChangeText()
        }
        for r in stray.reversed() where shouldChangeText(in: r, replacementString: "") {
            ts.replaceCharacters(in: r, with: ""); didChangeText()
        }
    }

    /// After any change to the text: words in a heading have a heading's look, and words in ordinary text an
    /// ordinary look. A paragraph's style says what it is, and AppKit keeps one style for a whole paragraph, so
    /// after a join (Backspace at the start of a line, Delete at the end of one), a paste, a drop or a change of
    /// the paragraph's style, words can carry the look of the paragraph they came from (`.noteHeading` says
    /// which): they are given the size and boldness of the one they are in now, in the same step for Undo. A size
    /// the person chose stays. Never while Undo or Redo is at work: they put back exactly what was there.
    func fitHeadings() {
        guard let ts = textStorage, !holdTidying, ts.length > 0 else { return }
        let whole = NSRange(location: 0, length: ts.length)
        ts.ensureAttributesAreFixed(in: whole)
        var wrong: [(range: NSRange, level: Int)] = []
        ts.enumerateAttribute(.paragraphStyle, in: whole) { style, range, _ in
            let level = RichText.heading(of: style as? NSParagraphStyle)
            ts.enumerateAttribute(.noteHeading, in: range) { value, r, _ in
                guard (value as? Int ?? 0) != level else { return }
                // (a list marker keeps its own look; a heading has none)
                ts.enumerateAttribute(.noteMarker, in: r) { marker, piece, _ in
                    guard marker == nil else { return }
                    if let last = wrong.last, last.level == level, NSMaxRange(last.range) == piece.location { wrong[wrong.count - 1].range.length += piece.length }
                    else { wrong.append((piece, level)) }
                }
            }
        }
        guard !wrong.isEmpty else { return }
        holdTidying = true
        defer { holdTidying = false }
        let standard = self.standard
        for w in wrong where shouldChangeText(in: w.range, replacementString: nil) {
            ts.beginEditing()
            ts.enumerateAttributes(in: w.range) { a, r, _ in
                let fitted = RichText.refit(a, from: a[.noteHeading] as? Int ?? 0, to: w.level, standard: standard)
                for key in [NSAttributedString.Key.font, .noteHeading, .noteBold, .noteItalic] {
                    if let value = fitted[key] { ts.addAttribute(key, value: value, range: r) } else { ts.removeAttribute(key, range: r) }
                }
            }
            ts.endEditing()
            didChangeText()
        }
    }

    /// The bullets a bullet item can start with (one for each depth).
    private static let bulletSigns: Set<unichar> = Set((0...2).map { (RichText.marker(kind: .bullet, indent: $0, standard: TextStandard()).string as NSString).character(at: 0) })

    /// How many characters at `at` (and before `end`) are a list marker: its sign — a bullet, or a drawn box, number
    /// or line — and the gap after it. 0 when what is there is not a marker.
    private func markerLength(at: Int, before end: Int) -> Int {
        guard let ts = textStorage, at < end, end <= ts.length else { return 0 }
        let gap = at + 1 < end && ns.character(at: at + 1) == 9
        let cell = (ts.attribute(.attachment, at: at, effectiveRange: nil) as? NSTextAttachment)?.attachmentCell
        if cell is RuleCell { return 1 }
        if cell is CheckboxCell || cell is NumberCell { return gap ? 2 : 1 }
        return gap && NoteTextView.bulletSigns.contains(ns.character(at: at)) ? 2 : 0
    }

    /// Whether the character at `at` is the sign of a list marker (a bullet, or a drawn box, number or line), with
    /// or without the gap after it.
    private func isMarkerSign(at: Int) -> Bool {
        guard let ts = textStorage, at < ts.length else { return false }
        let cell = (ts.attribute(.attachment, at: at, effectiveRange: nil) as? NSTextAttachment)?.attachmentCell
        return cell is RuleCell || cell is CheckboxCell || cell is NumberCell || NoteTextView.bulletSigns.contains(ns.character(at: at))
    }

    /// A row dragged out of the folder tree carries its item's id as words (a tab's with "tab:" in front). Dropped on
    /// a note's text, a NOTE becomes a link to it; a directory or tab is not taken (before, the id itself was
    /// dropped into the text as a row of letters and digits).
    func treeItem(on pasteboard: NSPasteboard) -> (id: String, kind: NodeKind)? {
        guard let words = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty, !words.contains("\n") else { return nil }
        let id = words.hasPrefix("tab:") ? String(words.dropFirst(4)) : words
        guard let kind = controller?.itemKind?(id) else { return nil }
        return (id, kind)
    }

    /// Chosen text dragged to another place in the same note moves there as what it is, the way Cut and Paste move
    /// it: list items stay list items, and a word taken from an item leaves the item's number or box behind. (What a
    /// drag carries is written for other apps, with numbers and boxes spelled out as characters; read back here they
    /// became typed characters.) With Option held it is copied instead. One step for Undo. Dropped on itself, nothing
    /// happens.
    func moveSelection(to index: Int, copying: Bool) -> Bool {
        guard isEditable, let ts = textStorage, selectedRanges.count == 1 else { return false }
        let sel = selectedRange()
        guard sel.length > 0, NSMaxRange(sel) <= ts.length, index >= 0, index <= ts.length,
              index < sel.location || index > NSMaxRange(sel) else { return false }
        let doc = RichText.doc(from: ts.attributedSubstring(from: sel), standard: standard)
        undoManager?.beginUndoGrouping()
        defer { undoManager?.endUndoGrouping() }
        var at = index
        if !copying {
            let before = ts.length
            guard shouldChangeText(in: sel, replacementString: "") else { return false }
            ts.replaceCharacters(in: sel, with: "")
            didChangeText()
            // (taking it out can take a list item's mark with it, where two lines are joined)
            if at > sel.location { at = max(sel.location, at - (before - ts.length)) }
        }
        setSelectedRange(NSRange(location: min(at, ts.length), length: 0))
        let before = ts.length
        pasteDoc(doc)
        // what was moved is chosen where it landed, as after any drag of text
        let added = ts.length - before, end = selectedRange().location
        if added > 0, end >= added { setSelectedRange(NSRange(location: end - added, length: added)) }
        return true
    }

    /// Where something dropped at the pointer goes: in a table cell, the cell under the pointer, as for a click
    /// (AppKit's own reading of the point is wrong in much of a cell, and a note dropped there landed in another).
    private func placeForDrop(_ sender: NSDraggingInfo) -> Int {
        let point = convert(sender.draggingLocation, from: nil)
        return cellHit(at: point) ?? characterIndexForInsertion(at: point)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isEditable, sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { return .copy }
        if let item = treeItem(on: sender.draggingPasteboard) { return isEditable && item.kind == .note ? .link : [] }
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isEditable, sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { return .copy }
        if let item = treeItem(on: sender.draggingPasteboard) {
            guard isEditable, item.kind == .note else { return [] }
            // the insertion point shows where the link would land
            setSelectedRange(NSRange(location: placeForDrop(sender), length: 0))
            return .link
        }
        return super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if isEditable, let source = sender.draggingSource as? NoteTextView, source === self {
            window?.makeFirstResponder(self)
            let index = placeForDrop(sender)
            // (as the drag's source the text view offers Copy and "Generic", which within one text means Move;
            // Option held leaves only Copy)
            return moveSelection(to: index, copying: sender.draggingSourceOperationMask.isDisjoint(with: [.move, .generic]))
        }
        if let item = treeItem(on: sender.draggingPasteboard) {
            guard isEditable, item.kind == .note, let c = controller else { return false }
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: placeForDrop(sender), length: 0))
            c.insertNoteLink(item.id)
            return true
        }
        if isEditable, let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            setSelectedRange(NSRange(location: placeForDrop(sender), length: 0))
            controller?.onAttachFiles?(urls)
            return true
        }
        return super.performDragOperation(sender)
    }
}

/// The editor as the rest of the app drives it: load a note's text, read it back, apply a style, and hear about changes.
@MainActor
final class EditorController: NSObject, ObservableObject, NSTextViewDelegate {
    private(set) weak var textView: NoteTextView?
    @Published var state = FormatState()
    /// True from the first change until the text is read back for saving.
    private(set) var dirty = false

    var standard = TextStandard()
    var showPictures = false
    var pictureWidth = NoteFile.defaultPictureWidth
    /// A faint "End of note" line under the last line (Settings › Appearance).
    var showEndOfNote = true { didSet { if showEndOfNote != oldValue { textView?.needsDisplay = true } } }
    /// The picture for an attached file's name (nil = not a picture, or it is gone).
    var pictureProvider: ((String) -> NSImage?)?

    var onChange: (() -> Void)?
    var onOpenFile: ((String) -> Void)?
    var onOpenLink: ((URL) -> Void)?
    var onAttachFiles: (([URL]) -> Void)?
    var onAttachPicture: ((Data, String) -> Void)?
    /// "Table Size…" was chosen for the table at this place in the text.
    var onTableSize: ((Int) -> Void)?
    /// A checkbox was clicked in a note open for reading: the paragraph's number, ticked or not, and its words.
    var onTick: ((Int, Bool, String) -> Void)?
    /// "Edit Link…" was chosen for the link at this place in the text.
    var onEditLink: ((Int) -> Void)?
    /// The name of the note with that id, nil when there is none (for a link to another note: what it says it opens).
    var noteTitle: ((String) -> String?)?
    /// What the item with that id is, nil when it is not an item of the notes (a row dragged out of the folder tree
    /// carries its id: a note dropped on the text becomes a link to it, a directory or tab is not taken).
    var itemKind: ((String) -> NodeKind?)?
    /// The open note's folder (written to the clipboard with what is cut or copied).
    var noteFolder: (() -> String?)?
    /// Text pasted from another note (its folder given): returns the text with its attached files brought along.
    var onPasteFromNote: ((Doc, String) -> Doc)?
    /// True while a text view is showing the note.
    var hasView: Bool { textView != nil }
    /// The list of the note's headings is open (the formatting bar's popover).
    @Published var showingHeadings = false

    /// A note has just been put in the view and nothing has been done in it yet: its text stays where it is
    /// (at the top) while the view's size is still changing (`NoteTextView.setFrameSize`).
    var settling = false
    /// The text last loaded or saved: what a newly made text view starts with when the old one is already gone.
    private var shadow: Doc?
    private var loading = false

    /// A text view made by SwiftUI takes over: it shows what the previous one showed (the window was rebuilt, the
    /// view was switched), or the text waiting to be shown.
    func adopt(_ tv: NoteTextView) {
        guard tv !== textView else { return }
        let doc = textView?.textStorage.map { RichText.doc(from: $0, standard: standard) } ?? shadow
        let wasDirty = dirty
        textView = tv
        if let doc { apply(doc); dirty = wasDirty }
    }

    func render(_ doc: Doc) -> NSAttributedString {
        RichText.attributed(doc, standard: standard, pictureWidth: pictureWidth, pictures: showPictures ? pictureProvider : nil)
    }

    /// Shows this text (replacing what was there; nothing to undo back to).
    func load(_ doc: Doc) {
        shadow = doc
        dirty = false
        apply(doc)
    }

    private func apply(_ doc: Doc) {
        guard let tv = textView, let ts = tv.textStorage else { return }
        loading = true
        ts.setAttributedString(render(doc))
        tv.undoManager?.removeAllActions()
        tv.typingAttributes = baseTyping()
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        typeAsTheParagraphHere(tv)
        tv.scroll(.zero)
        settling = true
        loading = false
        dirty = false
        tv.drawAllAgain()
        refreshState()
    }

    /// With the whole text just put in, the insertion point may be in a heading while what is typed next still has
    /// an ordinary look (the selection did not move, so AppKit did not look again): it is given the heading's,
    /// and the bar says the heading's size.
    private func typeAsTheParagraphHere(_ tv: NoteTextView) {
        guard let ts = tv.textStorage, ts.length > 0 else { return }
        let para = tv.paragraph(at: tv.selectedRange().location)
        guard para.location < ts.length, case .heading = tv.kind(of: para) else { return }
        var a = tv.typingAttributes
        a[.paragraphStyle] = ts.attribute(.paragraphStyle, at: para.location, effectiveRange: nil)
        tv.typingAttributes = a   // (the delegate gives it the heading's look)
    }

    private func baseTyping() -> [NSAttributedString.Key: Any] {
        var a = RichText.attributes(Run(""), standard: standard)
        a[.paragraphStyle] = RichText.paragraphStyle(kind: .plain, indent: 0, scale: standard.scale)
        return a
    }

    /// The text as it is now.
    func currentDoc() -> Doc {
        guard let ts = textView?.textStorage else { return shadow ?? Doc() }
        return RichText.doc(from: ts, standard: standard)
    }

    /// Called once the text has been saved.
    func markSaved(_ doc: Doc) { dirty = false; shadow = doc }

    /// Shows this text in place of what is there and keeps the place in the note: the same note was changed and
    /// saved somewhere else (its own window, or the main one). Nothing to undo back to, as after `load`.
    func show(_ doc: Doc) {
        shadow = doc
        dirty = false
        guard let tv = textView, let ts = tv.textStorage else { return }
        let sel = tv.selectedRange(), visible = tv.visibleRect.origin
        loading = true
        ts.setAttributedString(render(doc))
        tv.undoManager?.removeAllActions()
        loading = false
        dirty = false
        tv.setSelectedRange(NSRange(location: min(sel.location, ts.length), length: 0))
        tv.keepPlace(visible)
        refreshState()
    }

    /// Reading becomes writing, or writing becomes reading again (a note in a window of its own). What was done
    /// while writing can't be undone once the note is only read: Undo would change words nobody can type in.
    func setEditable(_ on: Bool) {
        guard let tv = textView, tv.isEditable != on else { return }
        tv.isEditable = on
        if !on { tv.undoManager?.removeAllActions() }
    }

    /// Draws the same text again (after "show pictures" or their size changed), keeping the place.
    func redraw() {
        guard let tv = textView, let ts = tv.textStorage else { return }
        let doc = currentDoc()
        let sel = tv.selectedRange(), visible = tv.visibleRect.origin
        let wasDirty = dirty, before = ts.string, picturesBefore = shownPictures(in: ts)
        loading = true
        ts.setAttributedString(render(doc))
        // a shown picture is one character and the same picture as a link is its whole name: once pictures were
        // switched, the steps Undo has kept name places that now hold other words, so they are let go (as after
        // `load`). Another colour or picture size leaves every character where it was, and Undo with it.
        if ts.string != before { tv.undoManager?.removeAllActions() }
        loading = false
        dirty = wasDirty
        // for the same reason the selection is carried across by its words, not by its number: with a picture
        // above it the insertion point otherwise landed inside the picture's file name, or at the end of the note
        let picturesNow = shownPictures(in: ts)
        func carried(_ place: Int) -> Int { EditorController.carry(place, from: picturesBefore, to: picturesNow, length: ts.length) }
        let start = carried(sel.location), end = carried(NSMaxRange(sel))
        tv.setSelectedRange(NSRange(location: start, length: max(0, end - start)))
        tv.keepPlace(visible)
    }

    /// Every picture a text shows, in order: where its one character is, and how long its link's words are (what
    /// stands in its place when pictures are shown as links).
    private func shownPictures(in text: NSAttributedString) -> [(at: Int, words: Int)] {
        var found: [(at: Int, words: Int)] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard value != nil else { return }
            for at in range.location..<NSMaxRange(range) {
                let a = text.attributes(at: at, effectiveRange: nil)
                guard let name = RichText.fileName(a[.link]) else { continue }   // (a checkbox or a number, not a picture)
                found.append((at, ((a[.noteLinkText] as? String) ?? name).utf16.count))
            }
        }
        return found
    }

    /// Where a place in the text is once pictures were switched on or off: every picture that became its link's
    /// words, or the other way round, moves what comes after it. A place inside words that became one picture is
    /// just after that picture.
    private static func carry(_ place: Int, from before: [(at: Int, words: Int)], to now: [(at: Int, words: Int)], length: Int) -> Int {
        var old = 0, new = 0   // the same place, in the text as it was and as it is
        var b = before[...], n = now[...]
        while old < place {
            if let pb = b.first, pb.at == old {
                // a picture before: still a picture, or now its words
                if let pn = n.first, pn.at == new { n.removeFirst(); new += 1 } else { new += pb.words }
                b.removeFirst(); old += 1
            } else if let pn = n.first, pn.at == new {
                // words before, one picture now
                n.removeFirst()
                old += pn.words; new += 1
                if old > place { break }
            } else {
                // the same characters in both, up to the next picture in either
                let step = min(place - old, (b.first?.at ?? Int.max) - old, (n.first?.at ?? Int.max) - new)
                guard step > 0 else { break }
                old += step; new += step
            }
        }
        return min(max(new, 0), length)
    }

    /// Draws the note larger or smaller (1 = actual size). The text itself, and what is saved, do not change.
    func setScale(_ scale: Double) {
        guard abs(scale - standard.scale) > 0.001 else { return }
        var scaled = standard
        scaled.scale = scale
        setStandard(scaled)
    }

    /// Shows the same text by another standard: another standard typeface or size (Settings), or the note drawn
    /// larger or smaller. Only what is drawn changes: the text, whether it is still to be saved, what is selected
    /// and the place in the note all stay. (`load` here once said "nothing to save" after a save that had failed,
    /// and what was typed was never written.)
    func setStandard(_ new: TextStandard) {
        guard new != standard else { return }
        guard let tv = textView, let ts = tv.textStorage else { standard = new; return }
        let doc = RichText.doc(from: ts, standard: standard)   // read by the old standard
        let sel = tv.selectedRange(), wasDirty = dirty
        let visible = tv.visibleRect.origin, reading = topLine(of: tv)
        standard = new
        loading = true
        ts.setAttributedString(render(doc))
        // the steps Undo has kept hold the letters and indents as they were drawn before: put back now, they
        // would read as a typeface or size nobody chose and be saved as one. So there is nothing to undo back to.
        tv.undoManager?.removeAllActions()
        loading = false
        dirty = wasDirty
        tv.typingAttributes = baseTyping()
        // the characters are the same ones, so what was selected still is; and the pane stays on the part being
        // read (it used to go to the insertion point: the top of the note, for one that was opened and only read)
        tv.setSelectedRange(NSRange(location: min(sel.location, ts.length), length: min(sel.length, ts.length - min(sel.location, ts.length))))
        typeAsTheParagraphHere(tv)
        keepTopLine(reading, or: visible, in: tv)
        refreshState()
    }

    /// The line the top edge of the pane is in: the character that line starts with, and how far down the line the
    /// edge is (0 = at its top, 1 = at its bottom). Nothing while the very top of the note is showing.
    private func topLine(of tv: NoteTextView) -> (start: Int, part: CGFloat)? {
        guard let lm = tv.layoutManager, let tc = tv.textContainer, tv.textStorage?.length ?? 0 > 0 else { return nil }
        let edge = tv.visibleRect.minY - tv.textContainerOrigin.y
        guard edge > 0 else { return nil }
        var line = NSRange()
        let rect = lm.lineFragmentRect(forGlyphAt: lm.glyphIndex(for: NSPoint(x: tc.lineFragmentPadding, y: edge), in: tc), effectiveRange: &line)
        guard rect.height > 0 else { return nil }
        return (lm.characterIndexForGlyph(at: line.location), min(max((edge - rect.minY) / rect.height, 0), 1))
    }

    /// After the whole text was put in again at another size: the line that was at the top of the pane is at its
    /// top again, as far down the line as before. With no such line (the top of the note was showing) the pane
    /// stays where it was.
    private func keepTopLine(_ top: (start: Int, part: CGFloat)?, or origin: NSPoint, in tv: NoteTextView) {
        guard let top, let lm = tv.layoutManager, let tc = tv.textContainer, let length = tv.textStorage?.length, length > 0 else { tv.keepPlace(origin); return }
        lm.ensureLayout(for: tc)
        let rect = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: min(top.start, length - 1)), effectiveRange: nil)
        tv.keepPlace(NSPoint(x: origin.x, y: tv.textContainerOrigin.y + rect.minY + top.part * rect.height))
    }

    /// The text view is being taken away (its pane was closed): what it shows is kept, so nothing typed is lost and
    /// the next view starts from it.
    func release(_ tv: NoteTextView) {
        guard tv === textView, let ts = tv.textStorage else { return }
        shadow = RichText.doc(from: ts, standard: standard)
        textView = nil
    }

    func focus() { if let tv = textView { tv.window?.makeFirstResponder(tv) } }

    // MARK: styles

    /// What the bar's typeface, size, Bold and Italic say about some text: `face` "" = the standard typeface,
    /// `size` as drawn, bold and italic as the person chose them (also where the typeface cannot show them).
    private struct Look { var face: String; var size: Double; var bold: Bool; var italic: Bool }

    private func changeFont(_ change: (inout Look) -> Void) {
        guard let tv = textView, let ts = tv.textStorage else { return }
        let sel = tv.selectedRange()
        func applied(_ a: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
            var out = a
            let font = (a[.font] as? NSFont) ?? RichText.font(face: standard.face, size: standard.shown, bold: false, italic: false)
            var look = Look(face: (a[.noteFace] as? String) ?? "", size: Double(font.pointSize), bold: RichText.isBold(a, font), italic: RichText.isItalic(a, font))
            change(&look)
            // a heading's words are always bold
            if (a[.noteHeading] as? Int ?? 0) > 0 { look.bold = true }
            out[.font] = RichText.font(face: look.face.isEmpty ? standard.face : look.face, size: look.size, bold: look.bold, italic: look.italic)
            if look.face.isEmpty { out.removeValue(forKey: .noteFace) } else { out[.noteFace] = look.face }
            // bold or italic the new font cannot show is kept beside it, so it is not lost
            RichText.keepStyle(bold: look.bold, italic: look.italic, in: &out)
            return out
        }
        if sel.length == 0 { tv.typingAttributes = applied(tv.typingAttributes); refreshState(); return }
        guard tv.shouldChangeText(in: sel, replacementString: nil) else { return }
        ts.beginEditing()
        ts.enumerateAttributes(in: sel) { a, range, _ in
            if a[.noteMarker] != nil || a[.attachment] != nil { return }
            let new = applied(a)
            for key in [NSAttributedString.Key.font, .noteFace, .noteBold, .noteItalic] {
                if let value = new[key] { ts.addAttribute(key, value: value, range: range) } else { ts.removeAttribute(key, range: range) }
            }
        }
        ts.endEditing()
        tv.didChangeText()
        refreshState()
    }

    func toggleBold() {
        let on = !state.bold
        changeFont { $0.bold = on }
    }

    func toggleItalic() {
        let on = !state.italic
        changeFont { $0.italic = on }
    }

    func setFace(_ face: String) {
        changeFont { $0.face = face }
    }

    func setSize(_ size: Double) {
        let s = standard.draw(min(max(size, 8), 96))
        changeFont { $0.size = s }
    }

    func toggleUnderline() {
        guard let tv = textView, let ts = tv.textStorage else { return }
        let on = !state.underline
        let sel = tv.selectedRange()
        if sel.length == 0 {
            var a = tv.typingAttributes
            if on { a[.underlineStyle] = NSUnderlineStyle.single.rawValue } else { a.removeValue(forKey: .underlineStyle) }
            tv.typingAttributes = a; refreshState(); return
        }
        guard tv.shouldChangeText(in: sel, replacementString: nil) else { return }
        if on {
            // only the words: a list's bullets, numbers and boxes (and the gap after them), a line across the
            // page and pictures are left alone, as Bold and Italic leave them
            ts.beginEditing()
            ts.enumerateAttributes(in: sel) { a, range, _ in
                if a[.noteMarker] != nil || a[.attachment] != nil { return }
                ts.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            }
            ts.endEditing()
        } else { ts.removeAttribute(.underlineStyle, range: sel) }
        tv.didChangeText()
        refreshState()
    }

    func toggleStrikethrough() {
        let on = !state.strike
        markWords(on, keys: [.strikethroughStyle]) { _ in [.strikethroughStyle: NSUnderlineStyle.single.rawValue] }
    }

    func toggleHighlight() {
        let on = !state.highlight
        markWords(on, keys: [.noteHighlight, .backgroundColor]) { style in [.noteHighlight: true, .backgroundColor: RichText.highlightColor(in: style)] }
    }

    /// Puts a mark on the selected words, or takes it off (one step for Undo); with nothing selected, on what is
    /// typed next. Only words: a list's bullets, numbers and boxes, a line across the page, pictures and line
    /// breaks are left alone, as Underline leaves them.
    private func markWords(_ on: Bool, keys: [NSAttributedString.Key], _ mark: (NSParagraphStyle?) -> [NSAttributedString.Key: Any]) {
        guard let tv = textView, let ts = tv.textStorage else { return }
        let sel = tv.selectedRange()
        if sel.length == 0 {
            var a = tv.typingAttributes
            if on { for (k, v) in mark(a[.paragraphStyle] as? NSParagraphStyle) { a[k] = v } } else { for k in keys { a.removeValue(forKey: k) } }
            tv.typingAttributes = a; refreshState(); return
        }
        guard tv.shouldChangeText(in: sel, replacementString: nil) else { return }
        ts.beginEditing()
        if on {
            let ns = ts.string as NSString
            ts.enumerateAttributes(in: sel) { a, range, _ in
                if a[.noteMarker] != nil || a[.attachment] != nil { return }
                let marks = mark(a[.paragraphStyle] as? NSParagraphStyle)
                var start = range.location
                for i in range.location..<NSMaxRange(range) where ns.character(at: i) == 10 {
                    if i > start { ts.addAttributes(marks, range: NSRange(location: start, length: i - start)) }
                    start = i + 1
                }
                if NSMaxRange(range) > start { ts.addAttributes(marks, range: NSRange(location: start, length: NSMaxRange(range) - start)) }
            }
        } else { for k in keys { ts.removeAttribute(k, range: sel) } }
        ts.endEditing()
        tv.didChangeText()
        refreshState()
    }

    /// The paragraph style of the selected paragraphs: 1 = Heading, 2 = Subheading, 0 = ordinary text.
    func setHeading(_ level: Int) { textView?.setHeading(level) }

    /// The note's headings, in order (for the list of headings to jump to).
    func headings() -> [DocHeading] { currentDoc().headings }

    /// Goes to a heading: it is shown near the top of the pane, with the insertion point at the start of its words.
    func jump(to heading: DocHeading) {
        guard let tv = textView, let ts = tv.textStorage, let para = tv.paragraph(number: heading.paragraph) else { return }
        settling = false
        tv.window?.makeFirstResponder(tv)
        tv.setSelectedRange(NSRange(location: min(para.location + (tv.marker(in: para)?.length ?? 0), ts.length), length: 0))
        guard let lm = tv.layoutManager, let tc = tv.textContainer, ts.length > 0 else { return }
        lm.ensureLayout(for: tc)
        let line = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: min(para.location, ts.length - 1)), effectiveRange: nil)
        // (the first line of the note: the very top, as when the note was opened)
        tv.keepPlace(NSPoint(x: 0, y: line.minY < 1 ? 0 : tv.textContainerOrigin.y + line.minY - 8))
    }

    func insertRule() { textView?.insertRule() }
    func insertTable(rows: Int, columns: Int) { textView?.insertTable(rows: rows, columns: columns) }
    /// Things side by side: that many empty columns.
    func insertColumns(_ count: Int) { textView?.insertColumns(count) }
    /// The size of the table at this place in the text.
    func tableSize(at index: Int) -> (rows: Int, columns: Int)? { textView?.tableInfo(at: index).map { ($0.table.rows.count, $0.table.columns) } }
    func resizeTable(at index: Int, rows: Int, columns: Int) { textView?.changeTable(at: index) { t, _ in t.resize(rows: rows, columns: columns) } }
    /// The attributes of ordinary text in an ordinary paragraph.
    func plainAttributes() -> [NSAttributedString.Key: Any] { baseTyping() }

    /// The list menu: no list, bullets or a checklist.
    func setList(_ kind: ParaKind) { textView?.setList(kind) }
    func toggleBullets() { textView?.toggleList(.bullet) }
    func toggleNumbers() { textView?.toggleList(.number) }
    func toggleChecklist() { textView?.toggleList(.check(false)) }
    func setAlign(_ a: ParaAlign) { textView?.setAlign(a) }
    func indent() { textView?.shiftIndent(1) }
    func outdent() { textView?.shiftIndent(-1) }
    /// Unticks every ticked box in the note (one Undo step). Returns how many there were.
    @discardableResult
    func untickEveryBox() -> Int { textView?.untickEveryBox() ?? 0 }

    /// Ticks or unticks the checkbox of paragraph `number` in the editor, when that paragraph is a checkbox with
    /// those words (so a box is never ticked in a note that has changed since). True when it was.
    @discardableResult
    func setCheck(paragraph number: Int, done: Bool, words: String) -> Bool {
        guard let tv = textView, let ts = tv.textStorage, let para = tv.paragraph(number: number), case .check = tv.kind(of: para),
              tv.words(of: para) == words else { return false }
        let sel = tv.selectedRange()
        tv.undoManager?.beginUndoGrouping()
        tv.setParagraph(para, kind: .check(done), indent: tv.indent(of: para))
        tv.undoManager?.endUndoGrouping()
        tv.setSelectedRange(NSRange(location: min(sel.location, ts.length), length: min(sel.length, max(0, ts.length - sel.location))))
        return true
    }

    func linkInfo(at index: Int) -> NoteTextView.LinkInfo? { textView?.linkInfo(at: index) }
    @discardableResult
    func changeLink(at index: Int, name: String, target: String?) -> Bool { textView?.changeLink(at: index, name: name, target: target) ?? false }

    /// The words selected (what a new link would be called).
    var selectedText: String {
        guard let tv = textView else { return "" }
        return (tv.string as NSString).substring(with: tv.selectedRange()).replacingOccurrences(of: "\u{FFFC}", with: "")
    }

    /// Puts a link in place of the selection.
    func insertLink(name: String, target: String) {
        guard let tv = textView else { return }
        var r = Run(name.isEmpty ? target : name, link: target)
        r.bold = state.bold; r.italic = state.italic
        tv.insertStyled(render(Doc(paras: [Para(runs: [r])])))
        tv.typingAttributes = typingWithoutLink(tv.typingAttributes)
    }

    /// Puts links to attached files at the insertion point (pictures are drawn when the note shows pictures).
    func insertFiles(_ names: [String]) {
        guard let tv = textView, !names.isEmpty else { return }
        var runs: [Run] = []
        for (i, n) in names.enumerated() {
            if i > 0 { runs.append(Run(" ")) }
            runs.append(Run(n, link: Doc.attachmentLink(n)))
        }
        runs.append(Run(" "))
        tv.insertStyled(render(Doc(paras: [Para(runs: runs)])))
        tv.typingAttributes = typingWithoutLink(tv.typingAttributes)
    }

    /// Takes every link to this attached file out of the text. Returns true when there was one.
    @discardableResult
    func removeLinks(toFile name: String) -> Bool {
        guard let tv = textView, let ts = tv.textStorage else { return false }
        var ranges: [NSRange] = []
        ts.enumerateAttribute(.link, in: NSRange(location: 0, length: ts.length)) { value, range, _ in
            if RichText.fileName(value)?.lowercased() == name.lowercased() { ranges.append(range) }
        }
        for r in ranges.reversed() where tv.shouldChangeText(in: r, replacementString: "") {
            ts.replaceCharacters(in: r, with: ""); tv.didChangeText()
        }
        return !ranges.isEmpty
    }

    private func typingWithoutLink(_ a: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        var out = a
        for k in [NSAttributedString.Key.link, .attachment, .noteMarker, .noteLinkText, .noteLinkTarget] { out.removeValue(forKey: k) }
        // the look's own text colour — or, in a coloured table cell, the dark colour that cell's words have
        out[.foregroundColor] = RichText.wordColor(in: out[.paragraphStyle] as? NSParagraphStyle)
        return out
    }

    // MARK: what the bar shows

    func refreshState() {
        guard let tv = textView, let ts = tv.textStorage else { return }
        let sel = tv.selectedRange()
        var a = tv.typingAttributes
        if sel.length > 0, sel.location < ts.length {
            // the first real character of the selection speaks for it
            var at = sel.location
            while at < NSMaxRange(sel) - 1, ts.attribute(.noteMarker, at: at, effectiveRange: nil) != nil { at += 1 }
            a = ts.attributes(at: at, effectiveRange: nil)
        }
        let font = (a[.font] as? NSFont) ?? RichText.font(face: standard.face, size: standard.shown, bold: false, italic: false)
        var s = FormatState()
        s.bold = RichText.isBold(a, font); s.italic = RichText.isItalic(a, font)
        s.underline = ((a[.underlineStyle] as? Int) ?? 0) != 0
        s.face = (a[.noteFace] as? String) ?? ""
        s.size = standard.real(Double(font.pointSize))
        s.kind = tv.kind(of: tv.paragraph(at: sel.location))
        s.align = tv.align(of: tv.paragraph(at: sel.location))
        s.heading = RichText.heading(s.kind)
        s.highlight = a[.noteHighlight] != nil
        s.strike = ((a[.strikethroughStyle] as? Int) ?? 0) != 0
        if s != state { state = s }
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        guard !loading else { return }
        textView?.renumber()   // (also after an Undo or Redo, which may not come by way of the text view's own didChangeText)
        dirty = true
        onChange?()
        refreshState()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard !loading else { return }
        textView?.keepTypingOutOfTheTable()
        textView?.showColumnGuides()
        refreshState()
    }

    func textView(_ textView: NSTextView, shouldChangeTypingAttributes old: [String: Any] = [:], toAttributes new: [NSAttributedString.Key: Any] = [:]) -> [NSAttributedString.Key: Any] {
        // What is typed next is never part of a marker or a picture, and at a link's two ends it stays outside the
        // link. Typed inside a link's words (the same link just before and just after) it belongs to the link:
        // left out, the letter split the link into two links with an ordinary letter between them.
        var out = typingWithoutLink(new)
        // what is typed has the look of the paragraph it goes into: a heading's, or ordinary text's
        let level = RichText.heading(of: out[.paragraphStyle] as? NSParagraphStyle), was = out[.noteHeading] as? Int ?? 0
        if level != was { out = RichText.refit(out, from: was, to: level, standard: standard) }
        if let ts = textView.textStorage {
            let sel = textView.selectedRange()
            let before = sel.location - 1, after = NSMaxRange(sel)
            if before >= 0, after < ts.length {
                let left = ts.attributes(at: before, effectiveRange: nil), right = ts.attributes(at: after, effectiveRange: nil)
                if let link = left[.link], let other = right[.link], (link as AnyObject).isEqual(other), left[.attachment] == nil, right[.attachment] == nil {
                    out[.link] = link
                    if let written = left[.noteLinkTarget] { out[.noteLinkTarget] = written }
                    // (in the colour the link's own words have, so it stays one piece in a coloured table cell too)
                    if let color = left[.foregroundColor] { out[.foregroundColor] = color }
                }
            }
        }
        return out
    }

    /// What resting the pointer on a link says. The Mac would show the link's own address, which for a link to a
    /// note or to an attached file is nothing a person can read.
    func textView(_ textView: NSTextView, willDisplayToolTip tooltip: String, forCharacterAt characterIndex: Int) -> String? {
        guard let ts = textView.textStorage, characterIndex < ts.length, let link = ts.attribute(.link, at: characterIndex, effectiveRange: nil) else { return tooltip }
        return linkHelp(link) ?? tooltip
    }

    /// The words for a link to a note or an attached file (nil for a web link: its address says it best).
    func linkHelp(_ link: Any) -> String? {
        if let name = RichText.fileName(link) { return "Opens the attached file “\(name)”" }
        guard let id = Doc.noteID((link as? URL)?.absoluteString ?? (link as? String)) else { return nil }
        return noteTitle?(id).map { "Opens the note “\($0)”" } ?? "The note this link goes to is no longer there"
    }

    /// Puts a link to another note in place of the selection, called what that note is called (or `name`).
    func insertNoteLink(_ id: String, name: String = "") {
        let shown = name.trimmingCharacters(in: .whitespacesAndNewlines)
        insertLink(name: shown.isEmpty ? (noteTitle?(id) ?? "") : shown, target: Doc.noteLink(id))
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        if let name = RichText.fileName(link) { onOpenFile?(name); return true }
        if let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:)) { onOpenLink?(url); return true }
        return false
    }
}

/// Find inside a note (Edit › Find in This Note…, ⌘F): the Mac's own find bar, on the note's text in the window in
/// front. The app's menus carry these commands themselves: a text view only answers ⌘F when a menu sends it, and
/// without them ⌘F went to the search box at the top instead (found in the Dec 12 2026 review).
@MainActor
enum FindInNote {
    /// The note's text in a window: the one that has the keys, else the first one showing in that window.
    static func textView(in window: NSWindow?) -> NoteTextView? {
        guard let window else { return nil }
        if let tv = window.firstResponder as? NoteTextView { return tv }
        func first(_ view: NSView) -> NoteTextView? {
            if let tv = view as? NoteTextView, !tv.isHiddenOrHasHiddenAncestor { return tv }
            for v in view.subviews { if let found = first(v) { return found } }
            return nil
        }
        return window.contentView.flatMap(first)
    }

    /// Shows the find bar (or finds the next / previous match…) in that note's text.
    static func run(_ action: NSTextFinder.Action, in tv: NoteTextView) {
        // the note takes the keys — unless they are in this note's own find bar (which sits in the note's scroll
        // view): Find Next pressed there must leave them there, or the next letters typed, meant for the word to
        // look for, would replace the word just found in the note
        let keys = tv.window?.firstResponder
        let inFindBar = tv.enclosingScrollView.map { bar in (keys as? NSView)?.isDescendant(of: bar) ?? false } ?? false
        if keys !== tv, !inFindBar { tv.window?.makeFirstResponder(tv) }
        let item = NSMenuItem()
        item.tag = action.rawValue
        tv.performTextFinderAction(item)
    }

    /// From the menus: the note in the window in front. While the search results cover the open note there is no
    /// note to look in.
    static func run(_ action: NSTextFinder.Action, model: AppModel) {
        // (the Help window in front: its own search box, never the find bar of a note behind it)
        if runInHelp(action, front: NSApp.keyWindow) { return }
        // (no window in front at all, as when the app is behind another one: the main window's note)
        guard let tv = textView(in: NSApp.keyWindow ?? NSApp.mainWindow ?? model.editor.textView?.window), !(tv === model.editor.textView && model.isSearching) else { NSSound.beep(); return }
        run(action, in: tv)
    }
}

/// The editor in a SwiftUI layout.
struct NoteEditorView: NSViewRepresentable {
    let controller: EditorController
    var editable = true
    var inset = NSSize(width: 24, height: 24)

    func makeNSView(context: Context) -> NSScrollView { NoteEditorView.makeScrollView(controller: controller, editable: editable, inset: inset) }

    /// The editor itself: the note's text view in its scroll view (which is also where the Mac's find bar goes).
    static func makeScrollView(controller: EditorController, editable: Bool = true, inset: NSSize = NSSize(width: 24, height: 24)) -> NSScrollView {
        // TextKit 1 on purpose: attachment cells (the checkboxes) and exact hit-testing need its layout manager
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        let tv = NoteTextView(frame: .zero, textContainer: container)
        tv.controller = controller
        tv.delegate = controller
        tv.isEditable = editable
        tv.isSelectable = true
        tv.isRichText = true
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isContinuousSpellCheckingEnabled = true
        tv.textContainerInset = inset
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.linkTextAttributes = [.foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
        tv.insertionPointColor = Theme.accentNS
        tv.registerForDraggedTypes([.fileURL])
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = tv
        controller.adopt(tv)
        return scroll
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: ()) {
        guard let tv = scroll.documentView as? NoteTextView else { return }
        MainActor.assumeIsolated { tv.controller?.release(tv) }
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? NoteTextView else { return }
        if tv.isEditable != editable { tv.isEditable = editable }
        if tv.textContainerInset != inset { tv.textContainerInset = inset }
        tv.insertionPointColor = Theme.accentNS
    }
}
