// Between a note's text as the core keeps it (`Doc`: paragraphs of styled runs) and what the editor shows
// (an attributed string). Bullets and checkboxes are real characters at the start of their paragraph, marked with
// `.noteMarker`, so the two directions agree exactly; a picture shown in the note is an attachment that still
// carries its file's link.
import AppKit
import MyNotesCore

extension NSAttributedString.Key {
    /// On a list paragraph's marker characters: "bullet", "check" or "checked".
    static let noteMarker = NSAttributedString.Key("MyNotesMarker")
    /// The typeface family the person chose for this text (absent = the standard one).
    static let noteFace = NSAttributedString.Key("MyNotesFace")
    /// On a picture shown in the note: the words its link has when pictures are shown as links.
    static let noteLinkText = NSAttributedString.Key("MyNotesLinkText")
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

enum RichText {
    static let indentStep: CGFloat = 28
    static let markerWidth: CGFloat = 24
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

    /// The attributes of ordinary text in this style.
    static func attributes(_ r: Run, standard: TextStandard) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [
            .font: font(face: r.face ?? standard.face, size: standard.draw(r.size ?? standard.size), bold: r.bold, italic: r.italic),
            .foregroundColor: NSColor.labelColor,
        ]
        if let face = r.face, !face.isEmpty { a[.noteFace] = face }
        if r.underline { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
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
        if kind == .plain { p.headIndent = left } else {
            p.headIndent = left + markerWidth * k
            p.tabStops = [NSTextTab(textAlignment: .left, location: left + markerWidth * k)]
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
        switch kind { case .plain: return nil; case .bullet: return "bullet"; case .check(let d): return d ? "checked" : "check" }
    }

    static func kind(marker: String?) -> ParaKind {
        switch marker { case "bullet": return .bullet; case "check": return .check(false); case "checked": return .check(true); default: return .plain }
    }

    /// The marker characters of a list paragraph (the bullet or checkbox, then a tab). Empty for a plain paragraph.
    static func marker(kind: ParaKind, indent: Int, standard: TextStandard) -> NSAttributedString {
        guard let name = markerName(kind) else { return NSAttributedString() }
        let base: [NSAttributedString.Key: Any] = [
            .font: font(face: standard.face, size: standard.shown, bold: false, italic: false),
            .foregroundColor: NSColor.secondaryLabelColor, .noteMarker: name,
        ]
        let out = NSMutableAttributedString()
        if case .check(let done) = kind {
            let att = NSTextAttachment()
            att.attachmentCell = CheckboxCell(checked: done, side: CGFloat(standard.shown) + 1)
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

    static let pictureTypes: Set<String> = ["png", "jpg", "jpeg", "gif", "tiff", "tif", "heic", "heif", "bmp", "webp"]
    static func isPicture(_ name: String) -> Bool { pictureTypes.contains((name as NSString).pathExtension.lowercased()) }

    /// A picture shown in the note: `width` points wide at most, never larger than the picture itself.
    static func pictureAttachment(_ image: NSImage, width: Int) -> NSTextAttachment {
        let att = NSTextAttachment()
        let w = min(CGFloat(width), max(1, image.size.width))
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
            let para = NSMutableAttributedString()
            para.append(marker(kind: p.kind, indent: p.indent, standard: standard))
            for r in p.runs { para.append(run(r, standard: standard, pictureWidth: Int((Double(pictureWidth) * standard.scale).rounded()), pictures: pictures)) }
            if i < doc.paras.count - 1 { para.append(NSAttributedString(string: "\n", attributes: attributes(Run(""), standard: standard))) }
            para.addAttribute(.paragraphStyle, value: paragraphStyle(kind: p.kind, indent: p.indent, align: p.align, scale: standard.scale), range: NSRange(location: 0, length: para.length))
            out.append(para)
        }
        return out
    }

    static func run(_ r: Run, standard: TextStandard, pictureWidth: Int, pictures: ((String) -> NSImage?)?) -> NSAttributedString {
        var a = attributes(r, standard: standard)
        guard let link = r.link else { return NSAttributedString(string: r.text, attributes: a) }
        if let name = Doc.attachmentName(link) {
            a[.link] = fileURL(name)
            if let image = pictures?(name) {
                let s = NSMutableAttributedString(attachment: pictureAttachment(image, width: pictureWidth))
                a[.noteLinkText] = r.text
                s.addAttributes(a, range: NSRange(location: 0, length: s.length))
                return s
            }
        } else {
            a[.link] = URL(string: link) ?? URL(string: link.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "") ?? link as Any
        }
        return NSAttributedString(string: r.text, attributes: a)
    }

    // MARK: attributed → Doc

    static func doc(from text: NSAttributedString, standard: TextStandard) -> Doc {
        let ns = text.string as NSString
        var paras: [Para] = []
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
                    var r = Run(ns.substring(with: range), bold: isBold(font), italic: isItalic(font))
                    r.underline = ((a[.underlineStyle] as? Int) ?? 0) != 0
                    if let face = a[.noteFace] as? String, !face.isEmpty, face != standard.face { r.face = face }
                    let real = standard.real(Double(font.pointSize))
                    if abs(real - standard.size) > 0.01 { r.size = real }
                    if let name = fileName(a[.link]) {
                        r.link = Doc.attachmentLink(name)
                        if a[.attachment] != nil { r.text = (a[.noteLinkText] as? String) ?? name; r.size = nil }
                    } else if let l = a[.link] {
                        r.link = (l as? URL)?.absoluteString ?? (l as? String)
                    }
                    // a stray attachment character that stands for nothing
                    if r.link == nil { r.text = r.text.replacingOccurrences(of: "\u{FFFC}", with: "") }
                    if !r.text.isEmpty { runs.append(r) }
                }
            }
            paras.append(Para(kind: kind, indent: indent(of: style, scale: standard.scale), align: align(of: style), runs: runs))
            if end >= ns.length {
                // text that ends with a line break has one more, empty, paragraph after it
                if end > contentsEnd && end == ns.length { paras.append(Para()) }
                break
            }
            loc = end
        }
        return Doc(paras: paras).tidied
    }
}
