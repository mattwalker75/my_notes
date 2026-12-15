// Between a note's text as the core keeps it (`Doc`: paragraphs of styled runs) and what the editor shows
// (an attributed string). Bullets and checkboxes are real characters at the start of their paragraph, marked with
// `.noteMarker`, so the two directions agree exactly; a picture shown in the note is an attachment that still
// carries its file's link.
import AppKit
import MyNotesCore

extension NSAttributedString.Key {
    /// On a list paragraph's marker characters: "bullet", "check", "checked" or "number".
    static let noteMarker = NSAttributedString.Key("MyNotesMarker")
    /// The typeface family the person chose for this text (absent = the standard one).
    static let noteFace = NSAttributedString.Key("MyNotesFace")
    /// On a picture shown in the note: the words its link has when pictures are shown as links.
    static let noteLinkText = NSAttributedString.Key("MyNotesLinkText")
    /// On a link's words, when the link's address is not written the way the Mac spells an address it can open
    /// (a space, a letter such as ü): the address exactly as the note has it, so it is saved as it was written.
    static let noteLinkTarget = NSAttributedString.Key("MyNotesLinkTarget")
    /// On text the person made bold or italic in a typeface that has no such letters (Marker Felt has no italic):
    /// the font cannot say it, so it is kept here, beside the font, and is still there when the note is saved.
    static let noteBold = NSAttributedString.Key("MyNotesBold")
    static let noteItalic = NSAttributedString.Key("MyNotesItalic")
}

/// The typeface and size text has until another is chosen.
struct TextStandard: Equatable {
    var face = ""
    var size = 15.0
    /// How large the note is drawn (1 = actual size). Only what is shown is scaled: sizes kept in the note file are
    /// the real ones, so a note looks the same again at 100%.
    var scale = 1.0

    /// The standard size as it is drawn.
    var shown: Double { size * scale }
    /// A size kept in the note → as drawn, and back (to the nearest quarter point, so scaling never invents sizes).
    func draw(_ points: Double) -> Double { points * scale }
    func real(_ drawn: Double) -> Double { ((drawn / scale) * 4).rounded() / 4 }
}

/// The checkbox at the start of a checklist paragraph, drawn in the colours of the look in force.
final class CheckboxCell: NSTextAttachmentCell {
    let checked: Bool
    let side: CGFloat
    init(checked: Bool, side: CGFloat) { self.checked = checked; self.side = side; super.init() }
    required init(coder: NSCoder) { checked = false; side = 15; super.init(coder: coder) }
    override func cellSize() -> NSSize { NSSize(width: side + 2, height: side) }
    override func cellBaselineOffset() -> NSPoint { NSPoint(x: 0, y: -side * 0.18) }
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        let box = NSRect(x: cellFrame.minX + 1, y: cellFrame.minY + 0.5, width: side - 1, height: side - 1)
        let path = NSBezierPath(roundedRect: box, xRadius: side * 0.24, yRadius: side * 0.24)
        if checked {
            Theme.accentNS.setFill(); path.fill()
            let tick = NSBezierPath()
            let flipped = controlView?.isFlipped ?? true
            func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: box.minX + x * box.width, y: flipped ? box.minY + y * box.height : box.maxY - y * box.height) }
            tick.move(to: pt(0.24, 0.53)); tick.line(to: pt(0.43, 0.72)); tick.line(to: pt(0.77, 0.30))
            tick.lineWidth = max(1.6, side * 0.12); tick.lineCapStyle = .round; tick.lineJoinStyle = .round
            NSColor.white.setStroke(); tick.stroke()
        } else {
            NSColor.secondaryLabelColor.setStroke(); path.lineWidth = 1.4; path.stroke()
        }
    }
}

/// The number at the start of a numbered item ("2.", "b.", "ii."). Like a checkbox it is one attachment character,
/// so the number itself is never part of the note's words: it is worked out from the item's place in its list
/// (`RichText.renumber`) and only drawn — typing, pasting and Undo can never leave a wrong number behind in the
/// text. Drawn against the right-hand edge of its room, so the full stops of a list line up.
final class NumberCell: NSTextAttachmentCell {
    var label: String
    let labelFont: NSFont
    /// The room the number has. The cell is exactly this wide whatever it shows, so the tab after it always lands
    /// on its item's own stop and the words of every item in a list start at the same place. A number too long
    /// for its room ("100.", or "viii." in a wide typeface) runs out to the left, its full stop still in line
    /// with the others. (A cell as wide as a long number reached past the stop, and that item's words then
    /// started a whole step further right.)
    let room: CGFloat

    init(label: String, font: NSFont, room: CGFloat) { self.label = label; self.labelFont = font; self.room = room; super.init() }
    required init(coder: NSCoder) { label = "1."; labelFont = NSFont.systemFont(ofSize: 15); room = 22; super.init(coder: coder) }

    private func words(_ color: NSColor) -> NSAttributedString { NSAttributedString(string: label, attributes: [.font: labelFont, .foregroundColor: color]) }
    override func cellSize() -> NSSize { NSSize(width: room, height: ceil(labelFont.ascender - labelFont.descender)) }
    // the number sits on the line the words sit on
    override func cellBaselineOffset() -> NSPoint { NSPoint(x: 0, y: labelFont.descender) }

    /// Drawn by its baseline, against the right-hand edge of the cell (and out past its left-hand edge when long) —
    /// but never further left than where its line starts (`lineStart`, when known): out there it was cut off on
    /// paper ("10." in Menlo 18 printed as half a "1" and a "0.") and crossed the edge of a table cell. A number
    /// too long even for that is drawn a little smaller, so all of it shows and its full stop stays in line.
    private func drawLabel(in frame: NSRect, baseline: CGFloat, color: NSColor, lineStart: CGFloat? = nil) {
        var s = words(color)
        if let lineStart, frame.maxX - lineStart > 1 {
            let space = frame.maxX - lineStart
            var size = labelFont.pointSize, tries = 0
            while s.size().width > space, size > 4, tries < 4 {
                size = max(4, size * space / s.size().width * 0.98); tries += 1
                let smaller = NSFont(descriptor: labelFont.fontDescriptor, size: size) ?? labelFont
                s = NSAttributedString(string: label, attributes: [.font: smaller, .foregroundColor: color])
            }
        }
        s.draw(with: NSRect(x: frame.maxX - s.size().width, y: baseline, width: 0, height: 0), options: [])
    }
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        drawLabel(in: cellFrame, baseline: cellFrame.maxY + labelFont.descender, color: .secondaryLabelColor)
    }
    /// In the colour its place in the text has (dark on a coloured table cell, in either look), and on the very
    /// line the words of its item sit on: the layout says where that is (going by the cell's own frame left the
    /// number a little low).
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int, layoutManager: NSLayoutManager) {
        var color = NSColor.secondaryLabelColor
        if let ts = layoutManager.textStorage, charIndex < ts.length, let c = ts.attribute(.foregroundColor, at: charIndex, effectiveRange: nil) as? NSColor { color = c }
        var baseline = cellFrame.maxY + labelFont.descender
        // where the number's line starts (in a table cell: inside the cell), which a long number may not pass
        var lineStart: CGFloat?
        if let tv = controlView as? NSTextView {
            let own = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: charIndex), effectiveRange: nil)
            lineStart = own.minX + tv.textContainerOrigin.x
        }
        // the tab that follows the number is an ordinary character of the same line: where it sits is the line
        if let tv = controlView as? NSTextView, charIndex + 1 < layoutManager.textStorage?.length ?? 0 {
            let tab = layoutManager.glyphIndexForCharacter(at: charIndex + 1)
            var line = NSRange()
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: tab, effectiveRange: &line)
            if NSLocationInRange(layoutManager.glyphIndexForCharacter(at: charIndex), line) {
                baseline = fragment.minY + layoutManager.location(forGlyphAt: tab).y + tv.textContainerOrigin.y
            }
        }
        drawLabel(in: cellFrame, baseline: baseline, color: color, lineStart: lineStart)
    }
}

/// The invisible table behind "things side by side": one row, a column for each part, no lines. Told apart from a
/// real table by its class.
final class LayoutTable: NSTextTable {}

/// A line across the page: an attachment as wide as the line it is on.
final class RuleCell: NSTextAttachmentCell {
    let thickness: CGFloat
    init(thickness: CGFloat) { self.thickness = thickness; super.init() }
    required init(coder: NSCoder) { thickness = 1; super.init(coder: coder) }
    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect, glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        NSRect(x: 0, y: 0, width: max(20, lineFrag.width - position.x - 2 * textContainer.lineFragmentPadding), height: 14)
    }
    override func cellSize() -> NSSize { NSSize(width: 200, height: 14) }
    override func cellBaselineOffset() -> NSPoint { NSPoint(x: 0, y: -4) }
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        NSColor.tertiaryLabelColor.setFill()
        NSRect(x: cellFrame.minX, y: (cellFrame.midY - thickness / 2).rounded(), width: cellFrame.width, height: thickness).fill()
    }
}

enum RichText {
    static let indentStep: CGFloat = 28
    static let markerWidth: CGFloat = 24
    /// The room in front of a numbered item's words: a little more than a bullet's, for two digits and a full stop.
    static let numberWidth: CGFloat = 28
    static let numberGap: CGFloat = 6
    static let fileScheme = "mynotes-file"
    static let faces = ["Helvetica Neue", "Avenir Next", "Georgia", "Palatino", "Times New Roman", "Menlo", "Courier New", "Marker Felt"]
    static let sizes: [Double] = [11, 12, 13, 14, 15, 16, 18, 20, 24, 28, 32, 40]

    // MARK: fonts

    static func font(face: String?, size: Double, bold: Bool, italic: Bool) -> NSFont {
        let s = CGFloat(size)
        var base: NSFont
        if let face, !face.isEmpty, let f = NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: face]), size: s), f.familyName == face { base = f }
        else { base = NSFont.systemFont(ofSize: s) }
        var traits: NSFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.bold) }
        if italic { traits.insert(.italic) }
        if !traits.isEmpty {
            if let f = NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(traits), size: s) { base = f }
            else if bold, let f = NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(.bold), size: s) { base = f }
        }
        return base
    }

    static func isBold(_ f: NSFont) -> Bool { f.fontDescriptor.symbolicTraits.contains(.bold) }
    static func isItalic(_ f: NSFont) -> Bool { f.fontDescriptor.symbolicTraits.contains(.italic) }

    /// Whether some text is bold (or italic) as the person chose it: its font says so, or it is kept beside the
    /// font because the typeface has no such letters. Text that carries only a font is read from the font.
    static func isBold(_ a: [NSAttributedString.Key: Any], _ font: NSFont) -> Bool { isBold(font) || a[.noteBold] != nil }
    static func isItalic(_ a: [NSAttributedString.Key: Any], _ font: NSFont) -> Bool { isItalic(font) || a[.noteItalic] != nil }

    /// Keeps beside the font in `a` the bold or italic it was asked for and cannot show, and takes away what is
    /// kept there once the font shows it (or it is no longer wanted). Without this, italic words in a typeface
    /// with no italic letters came back from the editor as not italic and lost their marks in the note file.
    static func keepStyle(bold: Bool, italic: Bool, in a: inout [NSAttributedString.Key: Any]) {
        let font = a[.font] as? NSFont
        if bold, font.map(isBold) != true { a[.noteBold] = true } else { a.removeValue(forKey: .noteBold) }
        if italic, font.map(isItalic) != true { a[.noteItalic] = true } else { a.removeValue(forKey: .noteItalic) }
    }

    /// The attributes of ordinary text in this style.
    static func attributes(_ r: Run, standard: TextStandard) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [
            .font: font(face: r.face ?? standard.face, size: standard.draw(r.size ?? standard.size), bold: r.bold, italic: r.italic),
            .foregroundColor: NSColor.labelColor,
        ]
        if let face = r.face, !face.isEmpty { a[.noteFace] = face }
        if r.underline { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        keepStyle(bold: r.bold, italic: r.italic, in: &a)
        return a
    }

    // MARK: paragraphs

    static func paragraphStyle(kind: ParaKind, indent: Int, align: ParaAlign = .left, scale: Double = 1) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        let k = CGFloat(scale)
        p.alignment = align == .center ? .center : (align == .right ? .right : .left)
        let left = CGFloat(indent) * indentStep * k
        p.firstLineHeadIndent = left
        p.lineSpacing = 3 * k
        p.paragraphSpacing = 3 * k
        if kind == .plain {
            p.headIndent = left
            // a new style comes with the Mac's own tab stops, every 28 points whatever the size of the note:
            // without them every stop comes from the interval below, which is drawn at the note's size
            p.tabStops = []
        } else {
            let room = (kind == .number ? numberWidth : markerWidth) * k
            p.headIndent = left + room
            p.tabStops = [NSTextTab(textAlignment: .left, location: left + room)]
        }
        p.defaultTabInterval = indentStep * k
        return p
    }

    static func indent(of style: NSParagraphStyle?, scale: Double = 1) -> Int {
        guard let style else { return 0 }
        return max(0, min(Doc.maxIndent, Int((style.firstLineHeadIndent / (indentStep * CGFloat(scale))).rounded())))
    }

    static func align(of style: NSParagraphStyle?) -> ParaAlign {
        switch style?.alignment { case .center?: return .center; case .right?: return .right; default: return .left }
    }

    static func markerName(_ kind: ParaKind) -> String? {
        switch kind {
        case .plain, .table, .columns: return nil
        case .bullet: return "bullet"
        case .check(let d): return d ? "checked" : "check"
        case .number: return "number"
        case .rule: return "rule"
        }
    }

    // MARK: numbered lists

    /// What a numbered item shows: 1. 2. 3. at the margin, a. b. c. one step in, i. ii. iii. two steps in, then
    /// the same three again further in (as OneNote and Word do). In the note file every level is written 1. 2. 3.
    static func numberLabel(_ n: Int, indent: Int) -> String {
        switch ((indent % 3) + 3) % 3 {
        case 1: return letters(n) + "."
        case 2: return roman(n) + "."
        default: return "\(max(1, n))."
        }
    }

    /// 1 → a … 26 → z, 27 → aa, 28 → ab …
    static func letters(_ number: Int) -> String {
        var n = max(1, number), s = ""
        while n > 0 { n -= 1; s = String(UnicodeScalar(UInt8(97 + n % 26))) + s; n /= 26 }
        return s
    }

    /// 1 → i, 4 → iv, 9 → ix, 14 → xiv … (past 3999 the plain number)
    static func roman(_ number: Int) -> String {
        guard (1...3999).contains(number) else { return "\(max(1, number))" }
        var n = number, s = ""
        for (value, mark) in [(1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"), (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i")] {
            while n >= value { s += mark; n -= value }
        }
        return s
    }

    /// Gives every numbered item in some text the number its place has: counted down each list, starting again
    /// under each new parent and after anything that is not a numbered item (`Doc.listNumbers`), and separately in
    /// each table cell and side-by-side column. Only what the number cells show changes — never the text — so
    /// this can run after every change. Returns where a number changed (those places need drawing again).
    @discardableResult
    static func renumber(_ text: NSAttributedString, scale: Double) -> [Int] {
        let ns = text.string as NSString
        var changed: [Int] = []
        var run: [(at: Int, numbered: Bool, cell: NumberCell?, indent: Int)] = []
        var place: ObjectIdentifier?
        func finish() {
            defer { run.removeAll(keepingCapacity: true) }
            guard run.contains(where: { $0.numbered }) else { return }
            let numbers = Doc.listNumbers(run.map { ($0.numbered, $0.indent) })
            for (i, item) in run.enumerated() {
                guard let cell = item.cell else { continue }
                let label = numberLabel(numbers[i], indent: item.indent)
                if cell.label != label { cell.label = label; changed.append(item.at) }
            }
        }
        var loc = 0
        while loc < ns.length {
            let p = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            let style = text.attribute(.paragraphStyle, at: p.location, effectiveRange: nil) as? NSParagraphStyle
            // a table cell, a column, or the note itself: each has lists of its own
            let here = innermost(of: style).map { ObjectIdentifier($0) }
            if here != place { finish(); place = here }
            let numbered = (text.attribute(.noteMarker, at: p.location, effectiveRange: nil) as? String) == "number"
            let cell = numbered ? (text.attribute(.attachment, at: p.location, effectiveRange: nil) as? NSTextAttachment)?.attachmentCell as? NumberCell : nil
            run.append((p.location, numbered, cell, indent(of: style, scale: scale)))
            if NSMaxRange(p) <= loc { break }
            loc = NSMaxRange(p)
        }
        finish()
        return changed
    }

    static func kind(marker: String?) -> ParaKind {
        switch marker {
        case "bullet": return .bullet
        case "check": return .check(false)
        case "checked": return .check(true)
        case "number": return .number
        case "rule": return .rule
        default: return .plain
        }
    }

    /// The marker characters of a list paragraph (the bullet or checkbox, then a tab). Empty for a plain paragraph.
    /// - style: the paragraph the marker is made for, when there is one: in a coloured table cell a marker is as
    ///   dark as the cell's words, not the look's grey (which is pale in the dark look, on a pale cell).
    static func marker(kind: ParaKind, indent: Int, standard: TextStandard, in style: NSParagraphStyle? = nil) -> NSAttributedString {
        guard let name = markerName(kind) else { return NSAttributedString() }
        let coloured = block(of: style)?.backgroundColor
        let base: [NSAttributedString.Key: Any] = [
            .font: font(face: standard.face, size: standard.shown, bold: false, italic: false),
            .foregroundColor: coloured.map { wordColor(on: $0) } ?? NSColor.secondaryLabelColor, .noteMarker: name,
        ]
        let out = NSMutableAttributedString()
        if kind == .rule {
            // the line is the whole marker: no tab after it, nothing else in its paragraph
            let att = NSTextAttachment()
            att.attachmentCell = RuleCell(thickness: max(1, CGFloat(standard.scale).rounded()))
            let s = NSMutableAttributedString(attachment: att)
            s.addAttributes(base, range: NSRange(location: 0, length: s.length))
            return s
        }
        if case .check(let done) = kind {
            let att = NSTextAttachment()
            att.attachmentCell = CheckboxCell(checked: done, side: CGFloat(standard.shown) + 1)
            let s = NSMutableAttributedString(attachment: att)
            s.addAttributes(base, range: NSRange(location: 0, length: s.length))
            out.append(s)
        } else if kind == .number {
            // (the number it shows is put right by `renumber`, which knows where in its list the item is)
            let att = NSTextAttachment()
            att.attachmentCell = NumberCell(label: numberLabel(1, indent: indent), font: font(face: standard.face, size: standard.shown, bold: false, italic: false),
                                            room: (numberWidth - numberGap) * CGFloat(standard.scale))
            let s = NSMutableAttributedString(attachment: att)
            s.addAttributes(base, range: NSRange(location: 0, length: s.length))
            out.append(s)
        } else {
            out.append(NSAttributedString(string: ["•", "◦", "▪"][min(indent, 2)], attributes: base))
        }
        out.append(NSAttributedString(string: "\t", attributes: base))
        return out
    }

    // MARK: files

    static func fileURL(_ name: String) -> URL {
        var c = URLComponents(); c.scheme = fileScheme; c.host = "file"; c.path = "/" + name
        return c.url ?? URL(string: "\(fileScheme)://file/unnamed")!
    }

    /// The attached file a link stands for; nil for a web link.
    static func fileName(_ link: Any?) -> String? {
        let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
        guard let url, url.scheme == fileScheme else { return nil }
        let name = url.lastPathComponent
        return name.isEmpty || name == "/" ? nil : name
    }

    /// What the editor's text holds for a link that is not to an attached file (a web address, another note): an
    /// address the Mac can open, when one can be made of it.
    static func linkValue(_ target: String) -> Any {
        URL(string: target) ?? URL(string: target.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "") ?? target as Any
    }

    /// Where the link on some text goes, as the note writes it (nil = no link): an attached file's link, or the
    /// address — as it was written, while the text still carries the link made from it. Words given another link
    /// since (an address pasted over them) go by that link.
    static func target(of a: [NSAttributedString.Key: Any]) -> String? {
        guard let link = a[.link] else { return nil }
        if let name = fileName(link) { return Doc.attachmentLink(name) }
        if let written = a[.noteLinkTarget] as? String, (linkValue(written) as AnyObject).isEqual(link) { return written }
        return (link as? URL)?.absoluteString ?? (link as? String)
    }

    static let pictureTypes: Set<String> = ["png", "jpg", "jpeg", "gif", "tiff", "tif", "heic", "heif", "bmp", "webp"]
    static func isPicture(_ name: String) -> Bool { pictureTypes.contains((name as NSString).pathExtension.lowercased()) }

    /// A picture shown in the note: `width` points wide at most (as drawn), never larger than the picture itself —
    /// which, like everything else, is as large as the note is drawn (`scale`): at 200% a small picture is twice
    /// its size too, beside text twice the size.
    static func pictureAttachment(_ image: NSImage, width: Int, scale: Double = 1) -> NSTextAttachment {
        let att = NSTextAttachment()
        let w = min(CGFloat(width), max(1, image.size.width) * CGFloat(scale))
        let h = image.size.width > 0 ? w * image.size.height / image.size.width : w
        att.image = image
        att.bounds = NSRect(x: 0, y: 0, width: w, height: h)
        return att
    }

    // MARK: Doc → attributed

    /// - pictures: gives the picture for an attached file's name when pictures are shown in the note (nil = show links).
    static func attributed(_ doc: Doc, standard: TextStandard, pictureWidth: Int = NoteFile.defaultPictureWidth,
                           pictures: ((String) -> NSImage?)? = nil) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for (i, p) in doc.paras.enumerated() {
            if case .table(let t) = p.kind {
                // a table's cells each end with their own line break, the last one included
                out.append(table(t.tidied, standard: standard, pictureWidth: pictureWidth, pictures: pictures))
                continue
            }
            if case .columns(let c) = p.kind {
                out.append(columns(c.tidied, standard: standard, pictureWidth: pictureWidth, pictures: pictures))
                continue
            }
            let para = NSMutableAttributedString()
            para.append(marker(kind: p.kind, indent: p.indent, standard: standard))
            for r in p.runs { para.append(run(r, standard: standard, pictureWidth: Int((Double(pictureWidth) * standard.scale).rounded()), pictures: pictures)) }
            if i < doc.paras.count - 1 { para.append(NSAttributedString(string: "\n", attributes: attributes(Run(""), standard: standard))) }
            para.addAttribute(.paragraphStyle, value: paragraphStyle(kind: p.kind, indent: p.indent, align: p.align, scale: standard.scale), range: NSRange(location: 0, length: para.length))
            out.append(para)
        }
        renumber(out, scale: standard.scale)
        return out
    }

    // MARK: tables

    static let cellPadding: CGFloat = 5
    /// The colours offered for a cell's background (any "#RRGGBB" in a note file is drawn too).
    static let cellColors: [(name: String, hex: String)] = [
        ("Yellow", "#FFF3B0"), ("Pink", "#FBD5E5"), ("Blue", "#CFE8FC"), ("Green", "#D3F5DC"), ("Orange", "#FFE0C2"), ("Purple", "#E6DDFC"), ("Grey", "#E5E7EB"),
    ]

    static func color(hex: String) -> NSColor? {
        guard let c = NoteTable.color(hex), let v = Int(c.dropFirst(), radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    static func hex(_ color: NSColor?) -> String? {
        guard let c = color?.usingColorSpace(.sRGB) else { return nil }
        func part(_ v: CGFloat) -> Int { max(0, min(255, Int((v * 255).rounded()))) }
        return String(format: "#%02X%02X%02X", part(c.redComponent), part(c.greenComponent), part(c.blueComponent))
    }

    /// The colour of words on a table cell's colour: always dark on the light colours offered (light on a dark one
    /// from a note file), in both looks. With no cell colour, the look's own text colour.
    static func wordColor(on background: NSColor?) -> NSColor {
        guard let bg = background?.usingColorSpace(.sRGB) else { return .labelColor }
        return (0.299 * bg.redComponent + 0.587 * bg.greenComponent + 0.114 * bg.blueComponent) > 0.55 ? .black : .white
    }
    /// The colour words have in a paragraph of this style (it says which table cell the paragraph is in).
    static func wordColor(in style: NSParagraphStyle?) -> NSColor { wordColor(on: block(of: style)?.backgroundColor) }

    /// One cell's block: its place in the table, its width and (when set) least height, its border and colour.
    static func block(in table: NSTextTable, row: Int, column: Int, width: Double, height: Double, background: String?, scale: Double) -> NSTextTableBlock {
        let b = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
        let k = CGFloat(scale)
        b.setContentWidth(CGFloat(width) * k, type: .absoluteValueType)
        if height > 0 { b.setValue(CGFloat(height) * k, type: .absoluteValueType, for: .minimumHeight) }
        b.setWidth(1, type: .absoluteValueType, for: .border)
        b.setWidth(cellPadding * k, type: .absoluteValueType, for: .padding)
        b.setBorderColor(NSColor.tertiaryLabelColor)
        b.verticalAlignment = .topAlignment
        if let background, let c = color(hex: background) { b.backgroundColor = c }
        return b
    }

    /// A table as the editor shows it: every paragraph of every cell carries its cell's block in its paragraph style.
    /// - outer: the blocks the table itself sits in (its column, when it is one of several things side by side).
    static func table(_ t: NoteTable, standard: TextStandard, pictureWidth: Int, pictures: ((String) -> NSImage?)?, outer: [NSTextBlock] = []) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let nsTable = NSTextTable()
        nsTable.numberOfColumns = t.columns
        nsTable.collapsesBorders = true
        nsTable.hidesEmptyCells = false
        let scaledPicture = Int((Double(pictureWidth) * standard.scale).rounded())
        for (r, row) in t.rows.enumerated() {
            for (c, cell) in row.enumerated() {
                let block = block(in: nsTable, row: r, column: c, width: t.widths[c], height: r < t.heights.count ? t.heights[r] : 0, background: cell.background, scale: standard.scale)
                let cellText = NSMutableAttributedString()
                for p in cell.paras {
                    let para = NSMutableAttributedString()
                    para.append(marker(kind: p.kind, indent: p.indent, standard: standard))
                    for run in p.runs { para.append(self.run(run, standard: standard, pictureWidth: scaledPicture, pictures: pictures)) }
                    para.append(NSAttributedString(string: "\n", attributes: attributes(Run(""), standard: standard)))
                    let style = paragraphStyle(kind: p.kind, indent: p.indent, align: p.align, scale: standard.scale).mutableCopy() as! NSMutableParagraphStyle
                    style.textBlocks = outer + [block]
                    para.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: para.length))
                    cellText.append(para)
                }
                // on a coloured cell the words are always dark (the colours offered are light, in both looks);
                // what is typed there later gets the same colour from the editor's typing attributes
                if let bg = cell.background.flatMap(color(hex:)) {
                    let words = wordColor(on: bg)
                    cellText.enumerateAttribute(.link, in: NSRange(location: 0, length: cellText.length)) { link, range, _ in
                        if link == nil { cellText.addAttribute(.foregroundColor, value: words, range: range) }
                    }
                }
                out.append(cellText)
            }
        }
        return out
    }

    // MARK: things side by side

    static let columnPadding: CGFloat = 6
    /// The faint outline of the columns while the insertion point is in them.
    static let guideColor = NSColor.tertiaryLabelColor.withAlphaComponent(0.55)

    static func layoutBlock(in table: LayoutTable, column: Int, width: Double, scale: Double) -> NSTextTableBlock {
        let b = NSTextTableBlock(table: table, startingRow: 0, rowSpan: 1, startingColumn: column, columnSpan: 1)
        let k = CGFloat(scale)
        b.setContentWidth(CGFloat(width) * k, type: .absoluteValueType)
        // a border that is always there but clear, so showing the guide never moves anything
        b.setWidth(1, type: .absoluteValueType, for: .border)
        b.setBorderColor(.clear)
        b.setWidth(columnPadding * k, type: .absoluteValueType, for: .padding)
        b.verticalAlignment = .topAlignment
        return b
    }

    /// Things side by side as the editor shows them: each column's paragraphs carry the column's block; a table in
    /// a column carries the column's block and then its own cell's.
    static func columns(_ c: SideBySide, standard: TextStandard, pictureWidth: Int, pictures: ((String) -> NSImage?)?) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let layout = LayoutTable()
        layout.numberOfColumns = c.columns.count
        layout.collapsesBorders = false
        layout.hidesEmptyCells = false
        let scaledPicture = Int((Double(pictureWidth) * standard.scale).rounded())
        for (i, column) in c.columns.enumerated() {
            let block = layoutBlock(in: layout, column: i, width: i < c.widths.count ? c.widths[i] : SideBySide.defaultWidth, scale: standard.scale)
            for p in column {
                if case .table(let t) = p.kind {
                    out.append(table(t.tidied, standard: standard, pictureWidth: pictureWidth, pictures: pictures, outer: [block]))
                    continue
                }
                let para = NSMutableAttributedString()
                para.append(marker(kind: p.kind, indent: p.indent, standard: standard))
                for run in p.runs { para.append(self.run(run, standard: standard, pictureWidth: scaledPicture, pictures: pictures)) }
                para.append(NSAttributedString(string: "\n", attributes: attributes(Run(""), standard: standard)))
                let style = paragraphStyle(kind: p.kind, indent: p.indent, align: p.align, scale: standard.scale).mutableCopy() as! NSMutableParagraphStyle
                style.textBlocks = [block]
                para.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: para.length))
                out.append(para)
            }
        }
        return out
    }

    /// Every table block a paragraph style has, outermost first.
    static func tableBlocks(of style: NSParagraphStyle?) -> [NSTextTableBlock] { (style?.textBlocks ?? []).compactMap { $0 as? NSTextTableBlock } }
    /// The cell of a real table a paragraph style puts its paragraph in (not a side-by-side column).
    static func block(of style: NSParagraphStyle?) -> NSTextTableBlock? { tableBlocks(of: style).last { !($0.table is LayoutTable) } }
    /// The side-by-side column a paragraph style puts its paragraph in.
    static func layoutBlock(of style: NSParagraphStyle?) -> NSTextTableBlock? { tableBlocks(of: style).first { $0.table is LayoutTable } }
    /// The innermost thing a paragraph is in: a table cell, else a column, else nothing.
    static func innermost(of style: NSParagraphStyle?) -> NSTextTableBlock? { tableBlocks(of: style).last }

    /// - pictureWidth: the widest a picture is drawn (the note's picture width already at the scale of `standard`).
    static func run(_ r: Run, standard: TextStandard, pictureWidth: Int, pictures: ((String) -> NSImage?)?) -> NSAttributedString {
        var a = attributes(r, standard: standard)
        guard let link = r.link else { return NSAttributedString(string: r.text, attributes: a) }
        if let name = Doc.attachmentName(link) {
            a[.link] = fileURL(name)
            if let image = pictures?(name) {
                let s = NSMutableAttributedString(attachment: pictureAttachment(image, width: pictureWidth, scale: standard.scale))
                a[.noteLinkText] = r.text
                s.addAttributes(a, range: NSRange(location: 0, length: s.length))
                return s
            }
        } else {
            a[.link] = linkValue(link)
            // an address the Mac spells another way than the note does is kept beside it as written
            if target(of: a) != link { a[.noteLinkTarget] = link }
        }
        return NSAttributedString(string: r.text, attributes: a)
    }

    // MARK: attributed → Doc

    static func doc(from text: NSAttributedString, standard: TextStandard) -> Doc {
        let ns = text.string as NSString
        // every paragraph of the text, with the table cell it is in (if any)
        var read: [(para: Para, blocks: [NSTextTableBlock])] = []
        var loc = 0
        while loc <= ns.length {
            var start = 0, end = 0, contentsEnd = 0
            ns.getParagraphStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: min(loc, ns.length), length: 0))
            let whole = NSRange(location: start, length: contentsEnd - start)
            var kind = ParaKind.plain
            var contentStart = start
            if whole.length > 0, let name = text.attribute(.noteMarker, at: start, effectiveRange: nil) as? String {
                var eff = NSRange()
                _ = text.attribute(.noteMarker, at: start, longestEffectiveRange: &eff, in: whole)
                kind = self.kind(marker: name); contentStart = NSMaxRange(eff)
            }
            let styleAt = start < ns.length ? start : (ns.length > 0 ? ns.length - 1 : -1)
            let style = styleAt >= 0 && (end > start || start < ns.length) ? text.attribute(.paragraphStyle, at: styleAt, effectiveRange: nil) as? NSParagraphStyle : nil
            var runs: [Run] = []
            let content = NSRange(location: contentStart, length: contentsEnd - contentStart)
            if content.length > 0 {
                text.enumerateAttributes(in: content) { a, range, _ in
                    if a[.noteMarker] != nil { return }   // a marker that strayed from the start of its paragraph
                    let font = (a[.font] as? NSFont) ?? RichText.font(face: standard.face, size: standard.shown, bold: false, italic: false)
                    var r = Run(ns.substring(with: range), bold: isBold(a, font), italic: isItalic(a, font))
                    r.underline = ((a[.underlineStyle] as? Int) ?? 0) != 0
                    if let face = a[.noteFace] as? String, !face.isEmpty, face != standard.face { r.face = face }
                    let real = standard.real(Double(font.pointSize))
                    if abs(real - standard.size) > 0.01 { r.size = real }
                    if let name = fileName(a[.link]) {
                        r.link = Doc.attachmentLink(name)
                        // a picture stands for its link's words; it carries the font those words have (`run`), so
                        // their size is read from it like their bold, italic and typeface
                        if a[.attachment] != nil { r.text = (a[.noteLinkText] as? String) ?? name }
                    } else if a[.link] != nil {
                        r.link = target(of: a)
                    }
                    // a stray attachment character that stands for nothing
                    if r.link == nil { r.text = r.text.replacingOccurrences(of: "\u{FFFC}", with: "") }
                    if !r.text.isEmpty { runs.append(r) }
                }
            }
            let cell = end > start ? tableBlocks(of: style) : []
            if kind == .rule {
                // a line across the page has no words of its own: anything typed beside it is the next paragraph
                read.append((Para(kind: .rule), cell))
                if !runs.isEmpty { read.append((Para(runs: runs), cell)) }
            } else {
                read.append((Para(kind: kind, indent: indent(of: style, scale: standard.scale), align: align(of: style), runs: runs), cell))
            }
            if end >= ns.length {
                // text that ends with a line break has one more, empty, paragraph after it
                if end > contentsEnd && end == ns.length { read.append((Para(), [])) }
                break
            }
            loc = end
        }
        return Doc(paras: fold(read[...], depth: 0, standard: standard)).tidied
    }

    /// Paragraphs that sit in one table (or one set of columns), one after another, become that table (or those
    /// columns). `depth` = how many enclosing blocks have been dealt with already.
    private static func fold(_ read: ArraySlice<(para: Para, blocks: [NSTextTableBlock])>, depth: Int, standard: TextStandard) -> [Para] {
        var paras: [Para] = []
        var i = read.startIndex
        while i < read.endIndex {
            guard read[i].blocks.count > depth else { paras.append(read[i].para); i += 1; continue }
            let first = read[i].blocks[depth]
            var j = i
            while j < read.endIndex, read[j].blocks.count > depth, read[j].blocks[depth].table === first.table { j += 1 }
            let group = read[i..<j]
            i = j
            if first.table is LayoutTable {
                var count = max(1, first.table.numberOfColumns)
                for e in group { count = max(count, e.blocks[depth].startingColumn + 1) }
                count = min(count, SideBySide.maxColumns)
                var side = SideBySide(columns: count)
                for c in 0..<count {
                    let entries = Array(group.filter { $0.blocks[depth].startingColumn == c })
                    side.columns[c] = fold(entries[...], depth: depth + 1, standard: standard)
                    if let b = entries.first?.blocks[depth], b.contentWidthValueType == .absoluteValueType, b.contentWidth > 0 {
                        side.widths[c] = (Double(b.contentWidth) / standard.scale * 2).rounded() / 2
                    }
                }
                paras.append(Para(kind: .columns(side)))
                continue
            }
            var cells: [[Int]: (paras: [Para], block: NSTextTableBlock)] = [:]
            var rows = 0, columns = max(1, first.table.numberOfColumns)
            for e in group {
                let b = e.blocks[depth]
                cells[[b.startingRow, b.startingColumn], default: ([], b)].paras.append(e.para)
                rows = max(rows, b.startingRow + 1); columns = max(columns, b.startingColumn + 1)
            }
            var table = NoteTable(rows: max(1, rows), columns: columns)
            for (key, cell) in cells where key[0] < table.rows.count && key[1] < table.columns {
                table.rows[key[0]][key[1]] = TableCell(paras: cell.paras, background: hex(cell.block.backgroundColor))
                let w = Double(cell.block.contentWidth) / standard.scale
                if cell.block.contentWidthValueType == .absoluteValueType, w > 0 { table.widths[key[1]] = (w * 2).rounded() / 2 }
                let h = Double(cell.block.value(for: .minimumHeight)) / standard.scale
                if h > 0 { table.heights[key[0]] = max(table.heights[key[0]], (h * 2).rounded() / 2) }
            }
            paras.append(Para(kind: .table(table)))
        }
        return paras
    }
}
