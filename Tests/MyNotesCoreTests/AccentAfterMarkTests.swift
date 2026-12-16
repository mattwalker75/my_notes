// An accent typed after a letter can be a character of its own (U+0301 and its like), and Swift takes the last
// character of a mark together with an accent right after it for ONE Character: "</u>" + accent no longer starts
// with "</u>". The reader looked for `<u>`, `</u>`, `</font>` and `<font` that way, so underlined words (or words in
// another typeface or size) followed at once by such an accent were read back as words with the mark typed in
// them, and the underline ran on to the end of the line. Found Dec 15 2026 by a checker's generated notes; the
// fault was as old as the reader. Marks are now compared scalar by scalar, like everything else in the reader.
import XCTest
@testable import MyNotesCore

final class AccentAfterMarkTests: XCTestCase {
    private let accent = "\u{0301}"

    func testAnAccentRightAfterAMarkDoesNotHideTheMark() {
        // the end of underline
        var doc = Doc.parse("<u>a</u>\(accent)b")
        XCTAssertEqual(doc.paras[0].runs, [Run("a", underline: true), Run(accent + "b")])
        // the end of another typeface or size
        doc = Doc.parse("<font face=\"Georgia\" size=\"18\">a</font>\(accent)b")
        XCTAssertEqual(doc.paras[0].runs, [Run("a", face: "Georgia", size: 18), Run(accent + "b")])
        // the start of underline
        doc = Doc.parse("x<u>\(accent)y</u> z")
        XCTAssertEqual(doc.paras[0].runs, [Run("x"), Run(accent + "y", underline: true), Run(" z")])
        // the start of another typeface (its ">" is found by scalars already; kept here so it stays so)
        doc = Doc.parse("x<font size=\"18\">\(accent)y</font> z")
        XCTAssertEqual(doc.paras[0].runs, [Run("x"), Run(accent + "y", size: 18), Run(" z")])
        // in a table cell, and in the older formats, the same reader is at work
        XCTAssertEqual(Doc.parse("<u>a</u>\(accent)b", format: 1).paras[0].runs, [Run("a", underline: true), Run(accent + "b")])
        XCTAssertEqual(Doc.parse("<u>a</u>\(accent)b", format: 2).paras[0].runs, [Run("a", underline: true), Run(accent + "b")])
    }

    /// Every pair of styles, one run after the other, the second starting with an accent: what is written reads
    /// back exactly.
    func testRunsThatStartWithAnAccentReadBackExactlyAfterEveryStyle() {
        var styles: [Run] = []
        for bits in 0..<32 {
            for font in 0..<3 {
                var r = Run("")
                r.bold = bits & 1 != 0; r.italic = bits & 2 != 0; r.underline = bits & 4 != 0; r.highlight = bits & 8 != 0; r.strike = bits & 16 != 0
                if font == 1 { r.face = "Georgia" }
                if font == 2 { r.size = 18 }
                styles.append(r)
            }
        }
        var checked = 0
        for first in styles {
            for second in styles where !first.sameStyle(second) {
                var a = first, b = second
                a.text = "a"; b.text = accent + "b"
                for kind in [ParaKind.plain, .bullet, .heading(1)] {
                    let doc = Doc(paras: [Para(kind: kind, runs: [a, b, Run(" end")])])
                    let markup = doc.markup
                    XCTAssertEqual(Doc.parse(markup), doc.tidied, "written as: \(markup)")
                    checked += 1
                }
                // and in a table cell
                let table = Doc(paras: [Para(kind: .table(NoteTable(widths: [160], rows: [[TableCell(paras: [Para(runs: [a, b])])]])))])
                XCTAssertEqual(Doc.parse(table.markup), table.tidied, "written as: \(table.markup)")
            }
        }
        XCTAssertGreaterThan(checked, 20_000, "the pairs were really gone through")
    }
}
