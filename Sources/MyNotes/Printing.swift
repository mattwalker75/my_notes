// A note on paper: File › Export as PDF… and File › Print…. The note is laid out again for the page — black on
// white whatever look the window has, its name and where it is at the top, pictures and tables kept on the sheet —
// and the Mac's own printing does the rest (the pages, the PDF file).
import AppKit
import MyNotesCore

/// The text view a note is printed from: nothing at the top of each sheet, the note's name and the page's number
/// at the foot.
final class PrintTextView: NSTextView {
    var noteTitle = ""
    override var pageHeader: NSAttributedString { NSAttributedString() }
    override var pageFooter: NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let page = NSPrintOperation.current?.currentPage ?? 1
        return NSAttributedString(string: "\(noteTitle)  ·  \(page)", attributes: [
            .font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor(white: 0.45, alpha: 1), .paragraphStyle: style])
    }
}

@MainActor
enum NotePrinter {
    static let margin: CGFloat = 54   // three quarters of an inch all round
    static let linkBlue = NSColor(srgbRed: 0.0, green: 0.33, blue: 0.80, alpha: 1)

    /// The paper as this Mac has it set (A4, Letter…), with the note's margins; a note wider than the sheet is made
    /// smaller to fit rather than cut off.
    static func paper() -> NSPrintInfo {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.topMargin = margin; info.bottomMargin = margin; info.leftMargin = margin; info.rightMargin = margin
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.dictionary()[NSPrintInfo.AttributeKey.headerAndFooter] = true
        return info
    }

    /// The size the note's name has on paper: the largest thing on the sheet, so larger than a Heading in its text
    /// (which is 1.5 times the text's size), and never smaller than the 22 points it always had.
    static func nameSize(textSize: Double) -> Double {
        max(22, (TextStandard(face: "", size: textSize, scale: 1).size(heading: 1) * 1.2).rounded())
    }

    /// The note laid out for the sheet. `place` = where the note is ("My work › project 1"), said under its name.
    static func page(title: String, place: String, doc: Doc, face: String, size: Double, pictureWidth: Int, pictures: ((String) -> NSImage?)?, on info: NSPrintInfo) -> PrintTextView {
        let width = max(200, info.paperSize.width - info.leftMargin - info.rightMargin)
        let standard = TextStandard(face: face, size: size, scale: 1)
        let text = NSMutableAttributedString()
        let top = NSMutableParagraphStyle(); top.paragraphSpacing = 2
        text.append(NSAttributedString(string: title + "\n", attributes: [.font: RichText.font(face: face, size: nameSize(textSize: size), bold: true, italic: false), .foregroundColor: NSColor.labelColor, .paragraphStyle: top]))
        let under = NSMutableParagraphStyle(); under.paragraphSpacing = 14
        text.append(NSAttributedString(string: (place.isEmpty ? " " : place) + "\n", attributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: under]))
        // pictures are never wider than the sheet
        text.append(RichText.attributed(doc, standard: standard, pictureWidth: min(pictureWidth, Int(width) - 12), pictures: pictures))
        // On paper a link is its words, underlined so it can be seen for one. A web address stays a link (blue, and
        // one that can be clicked in the PDF); a link to another note or to an attached file goes nowhere outside
        // the app, so there it is only the words.
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            guard let link = attributes[.link] else { return }
            let target = ((link as? URL)?.absoluteString ?? (link as? String) ?? "").lowercased()
            let web = target.hasPrefix("http://") || target.hasPrefix("https://") || target.hasPrefix("mailto:")
            if !web { text.removeAttribute(.link, range: range) }
            guard attributes[.attachment] == nil else { return }   // a picture is not underlined
            text.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            if web { text.addAttribute(.foregroundColor, value: linkBlue, range: range) }
        }

        // highlighted words on paper: the light yellow, whatever look the window has (in a coloured table cell
        // the colour that shows on that cell, as on screen)
        text.enumerateAttribute(.noteHighlight, in: NSRange(location: 0, length: text.length)) { on, range, _ in
            guard on != nil else { return }
            let cell = RichText.block(of: text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle)?.backgroundColor
            text.addAttribute(.backgroundColor, value: cell.map(RichText.highlightColor(onCell:)) ?? RichText.highlightOnPaper, range: range)
        }

        // (a table or side-by-side columns wider than the sheet need nothing special: the Mac's text tables
        // squeeze into the width they are given, so nothing runs off the edge)
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        layout.addTextContainer(container)
        let view = PrintTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100), textContainer: container)
        view.noteTitle = title
        view.isEditable = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.isVerticallyResizable = false; view.isHorizontallyResizable = false
        // paper is light: the words are dark and the links blue, whatever look the window has
        view.appearance = NSAppearance(named: .aqua)
        view.linkTextAttributes = [.foregroundColor: linkBlue, .underlineStyle: NSUnderlineStyle.single.rawValue]
        layout.ensureLayout(for: container)
        view.frame.size.height = ceil(layout.usedRect(for: container).height) + 2
        return view
    }

    /// Writes the pages as a PDF file. False when the Mac could not make it.
    @discardableResult
    static func savePDF(_ view: NSView, on info: NSPrintInfo, to url: URL) -> Bool {
        let job = info.copy() as! NSPrintInfo
        job.jobDisposition = .save
        job.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        let op = NSPrintOperation(view: view, printInfo: job)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        return op.run()
    }

    /// The Mac's print window, on the app's window in front.
    static func print(_ view: PrintTextView, on info: NSPrintInfo) {
        let op = NSPrintOperation(view: view, printInfo: info)
        op.jobTitle = view.noteTitle
        if let window = NSApp.keyWindow ?? NSApp.mainWindow { op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil) } else { op.run() }
    }
}
