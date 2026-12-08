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

    func kind(of para: NSRange) -> ParaKind { RichText.kind(marker: marker(in: para)?.name) }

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
        let style = RichText.paragraphStyle(kind: kind, indent: indent, align: align ?? self.align(of: para), scale: standard.scale)
        let oldLength = marker(in: para)?.length ?? 0
        let new = RichText.marker(kind: kind, indent: indent, standard: standard)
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
        for p in paras { change(p) }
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
        // all of them already that kind of list: back to plain text
        let same = selectedParagraphs().allSatisfy { p in
            switch (kind(of: p), wanted) { case (.bullet, .bullet), (.check, .check): return true; default: return false }
        }
        changeParagraphs { p in
            if same { setParagraph(p, kind: .plain, indent: indent(of: p)) }
            else if case .check(let done) = kind(of: p), case .check = wanted { setParagraph(p, kind: .check(done), indent: indent(of: p)) }
            else { setParagraph(p, kind: wanted, indent: indent(of: p)) }
        }
    }

    /// Makes the selected paragraphs plain text, bullets or checkboxes (a checkbox that is already ticked stays ticked).
    func setList(_ wanted: ParaKind) {
        changeParagraphs { p in
            if case .check = wanted, case .check(let done) = kind(of: p) { setParagraph(p, kind: .check(done), indent: indent(of: p)) }
            else { setParagraph(p, kind: wanted, indent: indent(of: p)) }
        }
    }

    func shiftIndent(_ by: Int) {
        changeParagraphs { p in setParagraph(p, kind: kind(of: p), indent: indent(of: p) + by) }
    }

    // MARK: keys

    override func insertNewline(_ sender: Any?) {
        let sel = selectedRange()
        let para = paragraph(at: sel.location)
        guard let m = marker(in: para) else { super.insertNewline(sender); return }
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
        let para = paragraph(at: sel.location)
        let contentStart = para.location + (marker(in: para)?.length ?? 0)
        // in a list, with several lines selected, or at the start of a line: Tab moves the line in
        if marker(in: para) != nil || sel.length > 0 || sel.location == contentStart { shiftIndent(1) } else { super.insertTab(sender) }
    }

    override func insertBacktab(_ sender: Any?) { shiftIndent(-1) }

    override func deleteBackward(_ sender: Any?) {
        let sel = selectedRange()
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
        if let i = characterIndex(at: event), let ts = textStorage {
            // a click on a checkbox ticks or unticks it
            if let name = ts.attribute(.noteMarker, at: i, effectiveRange: nil) as? String, name != "bullet", ts.attribute(.attachment, at: i, effectiveRange: nil) != nil {
                let para = paragraph(at: i)
                if isEditable { setParagraph(para, kind: .check(name == "check"), indent: indent(of: para)) }
                else if let tick = controller?.onTick {
                    // a note open for reading: its checkboxes still tick. Shown at once here; the note itself is
                    // changed by whoever listens (the paragraph's number and words say which box)
                    let done = name == "check"
                    let words = RichText.doc(from: textStorage!.attributedSubstring(from: para), standard: standard).paras.first?.text ?? ""
                    let number = paragraphNumber(of: para)
                    showCheck(para, done: done)
                    tick(number, done, words)
                }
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
        super.mouseDown(with: event)
    }

    // MARK: ticking a checkbox by its paragraph's number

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
        while true {
            let p = paragraph(at: loc)
            if n == number { return p }
            if NSMaxRange(p) <= loc || NSMaxRange(p) >= ns.length && !(ns.length > 0 && ns.character(at: ns.length - 1) == 10 && NSMaxRange(p) == ns.length) { return nil }
            loc = NSMaxRange(p); n += 1
            if loc > ns.length { return nil }
        }
    }

    /// Draws a checkbox ticked or not without going through editing (the text view may be read-only).
    func showCheck(_ para: NSRange, done: Bool) {
        guard let ts = textStorage, let m = marker(in: para), m.name != "bullet" else { return }
        let new = NSMutableAttributedString(attributedString: RichText.marker(kind: .check(done), indent: indent(of: para), standard: standard))
        if let style = ts.attribute(.paragraphStyle, at: para.location, effectiveRange: nil) { new.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: new.length)) }
        ts.replaceCharacters(in: NSRange(location: para.location, length: m.length), with: new)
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
        let link = ts.attribute(.link, at: range.location, effectiveRange: nil)
        let file = RichText.fileName(link)
        let runs = RichText.doc(from: ts.attributedSubstring(from: range), standard: standard).paras.first?.runs ?? []
        let target = file.map { Doc.attachmentLink($0) } ?? (link as? URL)?.absoluteString ?? (link as? String) ?? ""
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
        guard let i = characterIndex(at: event), let info = linkInfo(at: i) else { return super.menu(for: event) }
        // our own menu for a link or picture: the system's "Edit Link…" can only change the address
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) { let item = menu.addItem(withTitle: title, action: action, keyEquivalent: ""); item.target = self; item.tag = i }
        add(info.fileName == nil ? "Open Link" : "Open", #selector(openLinkFromMenu(_:)))
        if isEditable {
            add(info.fileName == nil ? "Edit Link…" : "Edit Name…", #selector(editLinkFromMenu(_:)))
            if info.fileName == nil { add("Remove Link", #selector(removeLinkFromMenu(_:))) }
        }
        menu.addItem(.separator())
        add(info.fileName == nil ? "Copy Address" : "Copy Name", #selector(copyLinkFromMenu(_:)))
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

    /// Beside what AppKit copies, the selection in the note file's own form, so a paste inside the app keeps its
    /// styling, lists and links.
    private func addMarkup() {
        let sel = selectedRange()
        guard sel.length > 0, let ts = textStorage else { return }
        put(RichText.doc(from: ts.attributedSubstring(from: sel), standard: standard).markup)
    }

    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            controller?.onAttachFiles?(urls); return
        }
        if let clip = NoteTextView.clipboard(), let c = controller {
            // from another note: its attached files are copied into this one first, and the links follow them
            var doc = Doc.parse(clip.markup)
            if let adopt = c.onPasteFromNote, let source = clip.source, !source.isEmpty { doc = adopt(doc, source) }
            insertStyled(c.render(doc)); return
        }
        if pb.string(forType: .string) != nil { pasteAsPlainText(sender); return }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pb.data(forType: type) { controller?.onAttachPicture?(data, type == .png ? "png" : "tiff"); return }
        }
        super.paste(sender)
    }

    /// Puts styled text in place of the selection, as one step that can be undone.
    func insertStyled(_ text: NSAttributedString) {
        guard let ts = textStorage else { return }
        let sel = selectedRange()
        guard shouldChangeText(in: sel, replacementString: text.string) else { return }
        ts.replaceCharacters(in: sel, with: text)
        didChangeText()
        setSelectedRange(NSRange(location: sel.location + text.length, length: 0))
        tidyMarkers()
    }

    /// After a paste: a list marker that ended up in the middle of a line is taken out (a marker only means
    /// something at the start of its paragraph).
    func tidyMarkers() {
        guard let ts = textStorage else { return }
        var stray: [NSRange] = []
        ts.enumerateAttribute(.noteMarker, in: NSRange(location: 0, length: ts.length)) { value, range, _ in
            guard value != nil else { return }
            let para = self.ns.paragraphRange(for: NSRange(location: range.location, length: 0))
            if range.location != para.location { stray.append(range) }
        }
        for r in stray.reversed() where shouldChangeText(in: r, replacementString: "") {
            ts.replaceCharacters(in: r, with: ""); didChangeText()
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isEditable, sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { return .copy }
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isEditable, sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { return .copy }
        return super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if isEditable, let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            let p = convert(sender.draggingLocation, from: nil)
            setSelectedRange(NSRange(location: characterIndexForInsertion(at: p), length: 0))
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
    /// The picture for an attached file's name (nil = not a picture, or it is gone).
    var pictureProvider: ((String) -> NSImage?)?

    var onChange: (() -> Void)?
    var onOpenFile: ((String) -> Void)?
    var onOpenLink: ((URL) -> Void)?
    var onAttachFiles: (([URL]) -> Void)?
    var onAttachPicture: ((Data, String) -> Void)?
    /// A checkbox was clicked in a note open for reading: the paragraph's number, ticked or not, and its words.
    var onTick: ((Int, Bool, String) -> Void)?
    /// "Edit Link…" was chosen for the link at this place in the text.
    var onEditLink: ((Int) -> Void)?
    /// The open note's folder (written to the clipboard with what is cut or copied).
    var noteFolder: (() -> String?)?
    /// Text pasted from another note (its folder given): returns the text with its attached files brought along.
    var onPasteFromNote: ((Doc, String) -> Doc)?
    /// True while a text view is showing the note.
    var hasView: Bool { textView != nil }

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
        tv.scroll(.zero)
        loading = false
        dirty = false
        refreshState()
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

    /// Draws the same text again (after "show pictures" or their size changed), keeping the place.
    func redraw() {
        guard let tv = textView, let ts = tv.textStorage else { return }
        let doc = currentDoc()
        let sel = tv.selectedRange(), visible = tv.visibleRect.origin
        let wasDirty = dirty
        loading = true
        ts.setAttributedString(render(doc))
        loading = false
        dirty = wasDirty
        tv.setSelectedRange(NSRange(location: min(sel.location, ts.length), length: 0))
        tv.scroll(visible)
    }

    /// Draws the note larger or smaller (1 = actual size). The text itself, and what is saved, do not change.
    func setScale(_ scale: Double) {
        guard abs(scale - standard.scale) > 0.001 else { return }
        guard let tv = textView, let ts = tv.textStorage else { standard.scale = scale; return }
        let doc = RichText.doc(from: ts, standard: standard)   // read at the old scale
        let sel = tv.selectedRange(), wasDirty = dirty
        standard.scale = scale
        loading = true
        ts.setAttributedString(render(doc))
        loading = false
        dirty = wasDirty
        tv.typingAttributes = baseTyping()
        tv.setSelectedRange(NSRange(location: min(sel.location, ts.length), length: 0))
        tv.scrollRangeToVisible(tv.selectedRange())
        refreshState()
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

    private func changeFont(_ change: (NSFont, [NSAttributedString.Key: Any]) -> (NSFont, String?)) {
        guard let tv = textView, let ts = tv.textStorage else { return }
        let sel = tv.selectedRange()
        func applied(_ a: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
            var out = a
            let font = (a[.font] as? NSFont) ?? RichText.font(face: standard.face, size: standard.shown, bold: false, italic: false)
            let (f, face) = change(font, a)
            out[.font] = f
            if let face { if face.isEmpty { out.removeValue(forKey: .noteFace) } else { out[.noteFace] = face } }
            return out
        }
        if sel.length == 0 { tv.typingAttributes = applied(tv.typingAttributes); refreshState(); return }
        guard tv.shouldChangeText(in: sel, replacementString: nil) else { return }
        ts.beginEditing()
        ts.enumerateAttributes(in: sel) { a, range, _ in
            if a[.noteMarker] != nil || a[.attachment] != nil { return }
            let new = applied(a)
            ts.addAttribute(.font, value: new[.font]!, range: range)
            if let face = new[.noteFace] { ts.addAttribute(.noteFace, value: face, range: range) } else { ts.removeAttribute(.noteFace, range: range) }
        }
        ts.endEditing()
        tv.didChangeText()
        refreshState()
    }

    private func face(of a: [NSAttributedString.Key: Any]) -> String { (a[.noteFace] as? String) ?? standard.face }

    func toggleBold() {
        let on = !state.bold
        changeFont { f, a in (RichText.font(face: self.face(of: a), size: Double(f.pointSize), bold: on, italic: RichText.isItalic(f)), nil) }
    }

    func toggleItalic() {
        let on = !state.italic
        changeFont { f, a in (RichText.font(face: self.face(of: a), size: Double(f.pointSize), bold: RichText.isBold(f), italic: on), nil) }
    }

    func setFace(_ face: String) {
        changeFont { f, _ in (RichText.font(face: face.isEmpty ? self.standard.face : face, size: Double(f.pointSize), bold: RichText.isBold(f), italic: RichText.isItalic(f)), face) }
    }

    func setSize(_ size: Double) {
        let s = standard.draw(min(max(size, 8), 96))
        changeFont { f, a in (RichText.font(face: self.face(of: a), size: s, bold: RichText.isBold(f), italic: RichText.isItalic(f)), nil) }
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
        if on { ts.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: sel) } else { ts.removeAttribute(.underlineStyle, range: sel) }
        tv.didChangeText()
        refreshState()
    }

    /// The list menu: no list, bullets or a checklist.
    func setList(_ kind: ParaKind) { textView?.setList(kind) }
    func toggleBullets() { textView?.toggleList(.bullet) }
    func toggleChecklist() { textView?.toggleList(.check(false)) }
    func setAlign(_ a: ParaAlign) { textView?.setAlign(a) }
    func indent() { textView?.shiftIndent(1) }
    func outdent() { textView?.shiftIndent(-1) }

    /// Ticks or unticks the checkbox of paragraph `number` in the editor, when that paragraph is a checkbox with
    /// those words (so a box is never ticked in a note that has changed since). True when it was.
    @discardableResult
    func setCheck(paragraph number: Int, done: Bool, words: String) -> Bool {
        guard let tv = textView, let ts = tv.textStorage, let para = tv.paragraph(number: number), case .check = tv.kind(of: para),
              RichText.doc(from: ts.attributedSubstring(from: para), standard: standard).paras.first?.text == words else { return false }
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
        for k in [NSAttributedString.Key.link, .attachment, .noteMarker, .noteLinkText] { out.removeValue(forKey: k) }
        out[.foregroundColor] = NSColor.labelColor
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
        s.bold = RichText.isBold(font); s.italic = RichText.isItalic(font)
        s.underline = ((a[.underlineStyle] as? Int) ?? 0) != 0
        s.face = (a[.noteFace] as? String) ?? ""
        s.size = standard.real(Double(font.pointSize))
        s.kind = tv.kind(of: tv.paragraph(at: sel.location))
        s.align = tv.align(of: tv.paragraph(at: sel.location))
        if s != state { state = s }
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        guard !loading else { return }
        dirty = true
        onChange?()
        refreshState()
    }

    func textViewDidChangeSelection(_ notification: Notification) { if !loading { refreshState() } }

    func textView(_ textView: NSTextView, shouldChangeTypingAttributes old: [String: Any] = [:], toAttributes new: [NSAttributedString.Key: Any] = [:]) -> [NSAttributedString.Key: Any] {
        // what is typed next is never part of a marker, a link or a picture
        typingWithoutLink(new)
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        if let name = RichText.fileName(link) { onOpenFile?(name); return true }
        if let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:)) { onOpenLink?(url); return true }
        return false
    }
}

/// The editor in a SwiftUI layout.
struct NoteEditorView: NSViewRepresentable {
    let controller: EditorController
    var editable = true
    var inset = NSSize(width: 24, height: 18)

    func makeNSView(context: Context) -> NSScrollView {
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
