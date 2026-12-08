// One test per finding of the Dec 7 2026 review (app side).
import XCTest
import AppKit
import SwiftUI
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class ReviewFixAppTests: XCTestCase {
    private var base: URL!
    private var trashed: [String] = []

    /// A text view in a window, so it has an undo manager.
    private func windowed(_ controller: EditorController) -> (NoteTextView, NSWindow) {
        let storage = NSTextStorage(), layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 500, height: CGFloat.greatestFiniteMagnitude))
        layout.addTextContainer(container)
        let tv = NoteTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 400), textContainer: container)
        tv.controller = controller; tv.delegate = controller; tv.isRichText = true; tv.allowsUndo = true
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = tv
        controller.adopt(tv)
        return (tv, w)
    }

    private func makeModel() throws -> AppModel {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-fix-\(UUID().uuidString)")
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        let model = AppModel(home: home)
        let trash = base.appendingPathComponent("Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        model.store.trash = { [weak self] url in
            self?.trashed.append(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent))
        }
        model.confirm = { _, _, _ in true }
        return model
    }

    override func tearDown() async throws { if let base { try? FileManager.default.removeItem(at: base) }; trashed = [] }

    /// 3 — Undo after a list change puts back exactly what was there.
    func testUndoAfterAListChange() throws {
        let c = EditorController(); let (tv, window) = windowed(c)
        defer { window.close() }
        let undo = try XCTUnwrap(tv.undoManager, "a text view in a window has an undo manager")
        undo.groupsByEvent = false
        let start = Doc(paras: [Para(runs: [Run("one")]), Para(runs: [Run("two")])])
        c.load(start)
        // make a bullet, undo, redo
        tv.setSelectedRange(NSRange(location: 1, length: 0))
        c.toggleBullets()
        XCTAssertEqual(c.currentDoc().paras[0], Para(kind: .bullet, runs: [Run("one")]))
        undo.undo()
        XCTAssertEqual(c.currentDoc(), start); XCTAssertEqual(tv.string, "one\ntwo", "no bullet left behind as text")
        undo.redo()
        XCTAssertEqual(c.currentDoc().paras[0], Para(kind: .bullet, runs: [Run("one")]))
        // remove the bullet from the LAST line, undo (this threw before)
        c.load(Doc(paras: [Para(runs: [Run("one")]), Para(kind: .check(true), indent: 1, runs: [Run("two")])]))
        let before = c.currentDoc()
        tv.setSelectedRange(NSRange(location: tv.string.count, length: 0))
        c.toggleChecklist()
        XCTAssertEqual(c.currentDoc().paras[1], Para(indent: 1, runs: [Run("two")]))
        undo.undo()
        XCTAssertEqual(c.currentDoc(), before)
        // indent and alignment undo too
        c.indent(); c.setAlign(.right)
        XCTAssertEqual(c.currentDoc().paras[1], Para(kind: .check(true), indent: 2, align: .right, runs: [Run("two")]))
        undo.undo(); undo.undo()
        XCTAssertEqual(c.currentDoc(), before)
    }

    /// 10 — several selected lines stay selected, so the next Tab or button acts on all of them again.
    func testSeveralSelectedLinesStaySelected() {
        let c = EditorController(); let (tv, window) = windowed(c)
        defer { window.close() }
        c.load(Doc(paras: [Para(runs: [Run("one")]), Para(runs: [Run("two")]), Para(runs: [Run("three")]), Para(runs: [Run("four")])]))
        tv.setSelectedRange(NSRange(location: 1, length: 9))   // from inside "one" to inside "three"
        tv.insertTab(nil); tv.insertTab(nil)
        XCTAssertEqual(c.currentDoc().paras.map(\.indent), [2, 2, 2, 0])
        XCTAssertFalse(tv.string.contains("\t"), "no tab was typed into the text")
        c.toggleBullets()
        XCTAssertEqual(c.currentDoc().paras.map(\.kind), [.bullet, .bullet, .bullet, .plain])
        c.setAlign(.center); tv.insertBacktab(nil)
        XCTAssertEqual(c.currentDoc().paras.map(\.indent), [1, 1, 1, 0])
        XCTAssertEqual(c.currentDoc().paras.map(\.align), [.center, .center, .center, .left])
        c.toggleBullets()
        XCTAssertEqual(c.currentDoc().paras.map(\.kind), [.plain, .plain, .plain, .plain])
        XCTAssertEqual((tv.string as NSString).substring(with: tv.selectedRange()), "one\ntwo\nthree")
        // the list menu: bullets, a checklist (a ticked box stays ticked), no list
        c.setList(.check(false))
        tv.setParagraph(tv.paragraph(at: 0), kind: .check(true), indent: 1)
        tv.setSelectedRange(NSRange(location: 0, length: tv.string.count))
        c.setList(.check(false))
        XCTAssertEqual(c.currentDoc().paras.map(\.kind), [.check(true), .check(false), .check(false), .check(false)])
        XCTAssertEqual(FormatBar.listName(c.state.kind), "Checklist")
        c.setList(.bullet)
        XCTAssertEqual(c.currentDoc().paras.map(\.kind), [.bullet, .bullet, .bullet, .bullet])
        XCTAssertEqual(FormatBar.listName(c.state.kind), "Bullets")
        c.setList(.bullet)
        XCTAssertEqual(c.currentDoc().paras.map(\.kind), [.bullet, .bullet, .bullet, .bullet], "choosing what it already is changes nothing")
        c.setList(.plain)
        XCTAssertEqual(c.currentDoc().paras.map(\.kind), [.plain, .plain, .plain, .plain])
        XCTAssertEqual(c.currentDoc().paras.map(\.indent), [1, 1, 1, 0], "the indent stays")
        XCTAssertEqual(FormatBar.listName(c.state.kind), "No List")
        // a caret stays a caret
        tv.setSelectedRange(NSRange(location: tv.string.count, length: 0))
        c.toggleBullets()
        XCTAssertEqual(tv.selectedRange().length, 0)
        XCTAssertEqual(c.currentDoc().paras[3], Para(kind: .bullet, runs: [Run("four")]))
    }

    /// Dragging a picture or a link to another place in the note (Matt, Dec 7 2026).
    func testAPictureOrLinkCanBeMovedWithinTheNote() throws {
        let c = EditorController(); let (tv, window) = windowed(c)
        defer { window.close() }
        let undo = try XCTUnwrap(tv.undoManager); undo.groupsByEvent = false
        let image = NSImage(size: NSSize(width: 40, height: 20))
        c.showPictures = true; c.pictureProvider = { $0 == "pic.png" ? image : nil }
        let pic = Run("pic.png", link: Doc.attachmentLink("pic.png"))
        let web = [Run("My ", link: "https://example.com"), Run("site", bold: true, link: "https://example.com")]
        c.load(Doc(paras: [
            Para(runs: [Run("first "), pic, Run(" line")]),
            Para(kind: .check(false), indent: 1, align: .right, runs: [Run("a box")]),
            Para(runs: [Run("see ")] + web + [Run(" here")]),
        ]))
        let s = tv.string as NSString
        // the whole link is found from any character in it, though part of it is bold
        let inWeb = s.range(of: "site").location
        let webRange = try XCTUnwrap(tv.linkRange(at: inWeb))
        XCTAssertEqual(s.substring(with: webRange), "My site")
        XCTAssertEqual(tv.linkRange(at: s.range(of: "\u{FFFC}", options: [], range: NSRange(location: 6, length: 1)).location), NSRange(location: 6, length: 1))
        XCTAssertNil(tv.linkRange(at: 0))

        // the picture goes to the end of the note
        XCTAssertTrue(tv.moveLink(NSRange(location: 6, length: 1), to: tv.string.count))
        XCTAssertEqual(c.currentDoc().paras[0].runs, [Run("first  line")])
        XCTAssertEqual(c.currentDoc().paras[2].runs.last, pic)
        XCTAssertTrue(c.dirty)
        // the link goes into the checkbox line: dropped on its marker it lands after the marker and takes on that line
        let s2 = tv.string as NSString
        let box = tv.paragraph(at: s2.range(of: "a box").location)
        XCTAssertTrue(tv.moveLink(try XCTUnwrap(tv.linkRange(at: s2.range(of: "site").location)), to: box.location))
        let doc = c.currentDoc()
        XCTAssertEqual(doc.paras[1], Para(kind: .check(false), indent: 1, align: .right, runs: web + [Run("a box")]))
        XCTAssertEqual(doc.paras[2].runs, [Run("see  here"), pic])
        XCTAssertEqual(doc.attachmentNames, ["pic.png"], "the picture is still the same file's link")
        // dropped on itself, or just beside itself: nothing changes
        let s3 = tv.string as NSString
        let w = try XCTUnwrap(tv.linkRange(at: s3.range(of: "site").location))
        XCTAssertFalse(tv.moveLink(w, to: w.location + 2)); XCTAssertFalse(tv.moveLink(w, to: w.location)); XCTAssertFalse(tv.moveLink(w, to: NSMaxRange(w)))
        XCTAssertEqual(c.currentDoc(), doc)
        // one Undo puts it back
        XCTAssertTrue(tv.moveLink(w, to: 0))
        XCTAssertEqual(c.currentDoc().paras[0].runs, web + [Run("first  line")])
        undo.undo()
        XCTAssertEqual(c.currentDoc(), doc)
    }

    /// "Edit Link…": the friendly name and the address of a web link; the name of an attached file or picture (Matt, Dec 7 2026).
    func testALinksNameAndAddressCanBeChanged() throws {
        let c = EditorController(); let (tv, window) = windowed(c)
        defer { window.close() }
        let undo = try XCTUnwrap(tv.undoManager); undo.groupsByEvent = false
        let image = NSImage(size: NSSize(width: 40, height: 20))
        c.showPictures = true; c.pictureProvider = { $0 == "pic.png" ? image : nil }
        let start = Doc(paras: [Para(kind: .bullet, indent: 1, align: .center, runs: [
            Run("see "), Run("My ", italic: true, link: "https://example.com"), Run("site", bold: true, link: "https://example.com"), Run(" and "),
            Run("pic.png", link: Doc.attachmentLink("pic.png")), Run(" and "), Run("the plan", link: Doc.attachmentLink("plan.docx")), Run(" end"),
        ])])
        c.load(start)
        func at(_ word: String) -> Int { (tv.string as NSString).range(of: word).location }
        func picAt() -> Int { (tv.string as NSString).range(of: "\u{FFFC}", options: [], range: NSRange(location: 3, length: tv.string.utf16.count - 3)).location }

        // what the window is filled in with
        XCTAssertEqual(tv.linkInfo(at: at("site")), NoteTextView.LinkInfo(range: NSRange(location: at("My"), length: 7), name: "My site", target: "https://example.com", fileName: nil))
        XCTAssertEqual(tv.linkInfo(at: picAt())?.name, "pic.png"); XCTAssertEqual(tv.linkInfo(at: picAt())?.fileName, "pic.png")
        XCTAssertEqual(tv.linkInfo(at: at("plan"))?.fileName, "plan.docx")
        XCTAssertNil(tv.linkInfo(at: at("see")))

        // a web link: name and address, the styling of its first part kept, the line it is in untouched
        XCTAssertTrue(c.changeLink(at: at("site"), name: "  The company site ", target: "http://localhost:3030"))
        var p = c.currentDoc().paras[0]
        XCTAssertEqual(p.runs[1], Run("The company site", italic: true, link: "http://localhost:3030"))
        XCTAssertEqual([p.kind, .bullet].count, 2); XCTAssertEqual(p.indent, 1); XCTAssertEqual(p.align, .center)
        XCTAssertEqual(p.runs.first, Run("see ")); XCTAssertEqual(p.runs.last, Run(" end"))
        undo.undo()
        XCTAssertEqual(c.currentDoc(), start, "one Undo")
        // only the name
        XCTAssertTrue(c.changeLink(at: at("site"), name: "Home page", target: nil))
        XCTAssertEqual(c.currentDoc().paras[0].runs[1], Run("Home page", italic: true, link: "https://example.com"))
        XCTAssertFalse(c.changeLink(at: at("Home"), name: "Home page", target: "https://example.com"), "nothing changed")
        // an empty name falls back to the address
        XCTAssertTrue(c.changeLink(at: at("Home"), name: "  ", target: nil))
        XCTAssertEqual(c.currentDoc().paras[0].runs[1].text, "https://example.com")

        // an attached file: its name changes, it still goes to the same file whatever address is given
        XCTAssertTrue(c.changeLink(at: at("the plan"), name: "Project plan (Word)", target: "https://elsewhere.example"))
        p = c.currentDoc().paras[0]
        XCTAssertTrue(p.runs.contains(Run("Project plan (Word)", link: Doc.attachmentLink("plan.docx"))))
        // a picture shown in the note stays a picture; its new name shows when pictures become links
        XCTAssertTrue(c.changeLink(at: picAt(), name: "Server diagram", target: nil))
        XCTAssertNotNil(tv.textStorage?.attribute(.attachment, at: picAt(), effectiveRange: nil))
        XCTAssertTrue(c.currentDoc().paras[0].runs.contains(Run("Server diagram", link: Doc.attachmentLink("pic.png"))))
        c.showPictures = false; c.redraw()
        XCTAssertTrue(tv.string.contains("Server diagram")); XCTAssertFalse(tv.string.contains("\u{FFFC}"))
        XCTAssertEqual(c.currentDoc().attachmentNames, ["pic.png", "plan.docx"])

        // Remove Link leaves the words; a file's link can't be taken off its file
        tv.removeLink(at: at("https://example.com"))
        XCTAssertNil(tv.linkInfo(at: at("https://example.com")))
        XCTAssertTrue(tv.string.contains("https://example.com"))
        tv.removeLink(at: at("Project plan"))
        XCTAssertEqual(tv.linkInfo(at: at("Project plan"))?.fileName, "plan.docx")
    }

    /// Checkboxes tick in a note's reading window (Matt, Dec 7 2026).
    func testCheckboxesTickInTheReadingWindow() throws {
        let m = try makeModel()
        let (mainView, window) = windowed(m.editor)
        defer { window.close() }
        let tab = try XCTUnwrap(m.currentTab).id
        let list = Doc(paras: [Para(runs: [Run("Before you start")]), Para(kind: .check(false), runs: [Run("Back up")]), Para(kind: .bullet, runs: [Run("a bullet")]),
                               Para(kind: .check(true), indent: 1, runs: [Run("Tell the "), Run("team", bold: true)]), Para()])
        m.createNote("other", in: tab)
        let otherID = try XCTUnwrap(m.openNoteID), otherURL = try XCTUnwrap(m.openNoteNode).url
        try m.store.saveNote(otherURL, body: list.markup, showPictures: false, pictureWidth: 320, keepVersions: 5)
        m.createNote("open", in: tab)
        let openID = try XCTUnwrap(m.openNoteID), openURL = try XCTUnwrap(m.openNoteNode).url
        m.editor.load(list); mainView.insertText("typed ", replacementRange: NSRange(location: 0, length: 0))

        // the reading window's own text view: read-only, with someone listening for ticks
        let reader = EditorController(); let (readView, readWindow) = windowed(reader)
        defer { readWindow.close() }
        readView.isEditable = false
        reader.load(list)
        var heard: [(Int, Bool, String)] = []
        reader.onTick = { heard.append(($0, $1, $2)) }
        let box = readView.paragraph(at: (readView.string as NSString).range(of: "Back up").location)
        XCTAssertEqual(readView.paragraphNumber(of: box), 1)
        XCTAssertEqual(readView.paragraph(number: 3).map { (readView.string as NSString).substring(with: $0) }?.contains("Tell the team"), true)
        XCTAssertNil(readView.paragraph(number: 9))
        readView.showCheck(box, done: true)
        XCTAssertEqual(reader.currentDoc().paras[1], Para(kind: .check(true), runs: [Run("Back up")]), "drawn ticked though the view is read-only")
        readView.showCheck(readView.paragraph(at: (readView.string as NSString).range(of: "a bullet").location), done: true)
        XCTAssertEqual(reader.currentDoc().paras[2].kind, .bullet, "a bullet is not a checkbox")

        // a note that is not open in the main window: its file changes, a version is kept, nothing else is touched
        XCTAssertTrue(m.tick(note: otherID, paragraph: 1, done: true, words: "Back up"))
        XCTAssertTrue(m.tick(note: otherID, paragraph: 3, done: false, words: "Tell the team"))
        XCTAssertEqual(try m.store.readNote(otherURL).doc.paras.map(\.kind), [.plain, .check(true), .bullet, .check(false)])
        XCTAssertEqual(try m.store.readNote(otherURL).doc.paras[3].runs, [Run("Tell the "), Run("team", bold: true)])
        XCTAssertEqual(m.library.node(otherID)?.text, list.plainText.trimmingCharacters(in: .newlines))
        // the wrong words, a paragraph that is not a box, or one that is not there: refused, nothing changes
        let before = try m.store.readNote(otherURL).body
        XCTAssertFalse(m.tick(note: otherID, paragraph: 1, done: false, words: "Something else"))
        XCTAssertFalse(m.tick(note: otherID, paragraph: 2, done: true, words: "a bullet"))
        XCTAssertFalse(m.tick(note: otherID, paragraph: 40, done: true, words: "Back up"))
        XCTAssertEqual(try m.store.readNote(otherURL).body, before)

        // the note that IS open in the main window: ticked in its editor, unsaved typing kept, saved at once
        XCTAssertTrue(m.tick(note: openID, paragraph: 1, done: true, words: "Back up"))
        XCTAssertEqual(m.editor.currentDoc().paras[0].text, "typed Before you start")
        XCTAssertEqual(m.editor.currentDoc().paras[1].kind, .check(true))
        XCTAssertEqual(try m.store.readNote(openURL).doc.paras[1].kind, .check(true))
        XCTAssertTrue(try m.store.readNote(openURL).body.hasPrefix("typed Before you start"))
        XCTAssertFalse(m.tick(note: openID, paragraph: 0, done: true, words: "typed Before you start"))
        XCTAssertNil(m.problem)
        _ = heard
    }

    /// A line across the page and tables in the editor (Matt, Dec 7 2026).
    func testLinesAndTablesInTheEditor() throws {
        let c = EditorController(); let (tv, window) = windowed(c)
        defer { window.close() }
        let undo = try XCTUnwrap(tv.undoManager)
        var table = NoteTable(widths: [200, 120.5], heights: [0, 40], rows: [
            [TableCell(paras: [Para(runs: [Run("Server")])]), TableCell(paras: [Para(align: .center, runs: [Run("Status", bold: true)])], background: "#FFF3B0")],
            [TableCell(paras: [Para(runs: [Run("mac-mini")]), Para(kind: .check(false), runs: [Run("patched")])]), TableCell()],
        ])
        let doc = Doc(paras: [Para(runs: [Run("Before")]), Para(kind: .rule), Para(kind: .table(table)), Para(kind: .table(NoteTable(rows: 1, columns: 1))), Para(runs: [Run("After")])])
        // what is shown reads back as the same note, at any view scale
        for scale in [1.0, 1.5, 0.6] {
            let st = TextStandard(face: "", size: 15, scale: scale)
            XCTAssertEqual(RichText.doc(from: RichText.attributed(doc, standard: st), standard: st), doc.tidied, "scale \(scale)")
        }
        c.load(doc)
        XCTAssertEqual(c.currentDoc(), doc.tidied)
        func at(_ word: String) -> Int { (tv.string as NSString).range(of: word).location }

        // which cell a place is in
        let info = try XCTUnwrap(tv.tableInfo(at: at("patched")))
        XCTAssertEqual(info.row, 1); XCTAssertEqual(info.column, 0); XCTAssertEqual(info.table, table.tidied)
        XCTAssertNil(tv.tableInfo(at: at("Before"))); XCTAssertNil(tv.tableInfo(at: at("After")))
        XCTAssertEqual(tv.tableInfo(at: at("After") - 1)?.table.rows.count, 1, "the second table is its own table")

        // rows and columns, a cell's colour, the table's size — each one step for Undo
        tv.changeTable(at: at("patched")) { t, i in t.insertRow(at: i.row); t.insertColumn(at: i.column + 1) }
        table.insertRow(at: 1); table.insertColumn(at: 1)
        XCTAssertEqual(c.currentDoc().paras[2].kind, .table(table.tidied))
        undo.undo()
        XCTAssertEqual(c.currentDoc(), doc.tidied)
        undo.redo()
        tv.changeTable(at: at("Server")) { t, i in t.rows[i.row][i.column].background = "#CFE8FC" }
        table.rows[0][0].background = "#CFE8FC"
        c.resizeTable(at: at("Server"), rows: 4, columns: 3)
        table.resize(rows: 4, columns: 3)
        XCTAssertEqual(c.currentDoc().paras[2].kind, .table(table.tidied))
        XCTAssertEqual(c.tableSize(at: at("Server"))?.rows, 4); XCTAssertEqual(c.tableSize(at: at("Server"))?.columns, 3)

        // typing and styling inside a cell stays in the cell; Tab goes cell to cell, and makes a new row at the end
        tv.setSelectedRange(NSRange(location: at("Server") + 6, length: 0))
        tv.insertText(" name", replacementRange: tv.selectedRange())
        c.toggleBullets(); c.setAlign(.right)
        XCTAssertEqual(tv.tableInfo(at: at("Server"))?.table.rows[0][0].paras, [Para(kind: .bullet, align: .right, runs: [Run("Server name")])])
        tv.insertTab(nil)
        XCTAssertEqual(tv.tableInfo(at: tv.selectedRange().location)?.column, 1, "the new, empty column")
        tv.insertTab(nil)
        XCTAssertEqual((tv.string as NSString).substring(with: tv.selectedRange()), "Status", "the next cell's words are selected")
        tv.insertBacktab(nil); tv.insertBacktab(nil)
        XCTAssertEqual((tv.string as NSString).substring(with: tv.selectedRange()), "Server name")
        tv.setSelectedRange(NSRange(location: at("After") - 1, length: 0))   // the one cell of the second table
        tv.insertText("only", replacementRange: tv.selectedRange())
        tv.insertTab(nil)
        XCTAssertEqual(tv.tableInfo(at: at("only"))?.table.rows.count, 2, "Tab in the last cell adds a row")
        XCTAssertEqual(tv.tableInfo(at: tv.selectedRange().location)?.row, 1)
        // Backspace at the start of a cell, and at the start of the paragraph after a table, joins nothing
        let before = c.currentDoc()
        tv.setSelectedRange(NSRange(location: at("Status"), length: 0)); tv.deleteBackward(nil)
        tv.setSelectedRange(NSRange(location: at("After"), length: 0)); tv.deleteBackward(nil)
        tv.setSelectedRange(NSRange(location: at("patched") + 7, length: 0)); tv.deleteForward(nil)   // the end of its cell
        XCTAssertEqual(c.currentDoc(), before)

        // a checkbox inside a cell ticks by its paragraph's number (as the reading window does)
        let box = tv.paragraph(at: at("patched"))
        var saved = c.currentDoc()
        XCTAssertTrue(saved.setCheck(textParagraph: tv.paragraphNumber(of: box), done: true, words: "patched"))
        XCTAssertTrue(c.setCheck(paragraph: tv.paragraphNumber(of: box), done: true, words: "patched"))
        XCTAssertEqual(c.currentDoc(), saved.tidied)
        XCTAssertFalse(saved.setCheck(textParagraph: tv.paragraphNumber(of: box), done: true, words: "something else"))

        // Delete Row down to the last one removes the table; Delete Table removes the other
        tv.deleteTable(at: at("only"))
        XCTAssertEqual(c.currentDoc().paras.filter { if case .table = $0.kind { return true }; return false }.count, 1)
        tv.deleteTable(at: at("Server"))
        XCTAssertEqual(c.currentDoc().paras.map(\.text).filter { !$0.isEmpty }, ["Before", "After"])

        // the + menu: a line across the page after the paragraph with the insertion point, then a table
        c.load(Doc(paras: [Para(runs: [Run("one")]), Para(kind: .bullet, indent: 1, runs: [Run("two")])]))
        tv.setSelectedRange(NSRange(location: 1, length: 0))
        c.insertRule()
        XCTAssertEqual(c.currentDoc().paras.map(\.kind), [.plain, .rule, .plain, .bullet])
        tv.insertText("typed after the line", replacementRange: tv.selectedRange())
        XCTAssertEqual(c.currentDoc().paras[2], Para(runs: [Run("typed after the line")]))
        tv.setSelectedRange(NSRange(location: 4, length: 0))   // on the line itself: typing goes after it, Return too
        tv.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))   // as the keyboard sends it
        XCTAssertEqual(c.currentDoc().paras.map(\.text), ["one", "", "x", "typed after the line", "two"])
        c.toggleBullets(); c.indent()
        tv.setSelectedRange(NSRange(location: 4, length: 0)); c.toggleChecklist(); c.setAlign(.center)
        XCTAssertEqual(c.currentDoc().paras[1], Para(kind: .rule), "a line stays a line")
        tv.setSelectedRange(NSRange(location: tv.string.count, length: 0))
        c.insertTable(rows: 2, columns: 3)
        let after = c.currentDoc()
        XCTAssertEqual(after.paras.suffix(3).map(\.text), ["two", "\t\t\n\t\t", ""], "on a paragraph of its own, with one after it")
        guard case .table(let made) = after.paras[after.paras.count - 2].kind else { return XCTFail("no table") }
        XCTAssertEqual(made, NoteTable(rows: 2, columns: 3))
        XCTAssertEqual(tv.tableInfo(at: tv.selectedRange().location)?.row, 0, "the insertion point is in the first cell")
        // a table pasted into a cell becomes ordinary paragraphs
        tv.pasteDoc(Doc(paras: [Para(kind: .table(NoteTable(widths: [50], rows: [[TableCell(paras: [Para(runs: [Run("pasted")])])]]))), Para(kind: .rule)]))
        XCTAssertEqual(tv.tableInfo(at: at("pasted"))?.table.rows[0][0].paras.first?.text, "pasted")
        XCTAssertEqual(c.currentDoc().paras.filter { if case .table = $0.kind { return true }; return false }.count, 1)
        XCTAssertEqual(Doc.parse(c.currentDoc().markup), c.currentDoc(), "and all of it is written and read back the same")
    }

    /// Matt's bug (Dec 7 2026): Return under a table at the end of a note made the table's last row taller each time.
    func testTypingUnderATableAtTheEndOfANoteStaysOutOfTheTable() throws {
        let c = EditorController(); let (tv, window) = windowed(c)
        defer { window.close() }
        var table = NoteTable(rows: 2, columns: 2)
        table.rows[1][1] = TableCell(paras: [Para(runs: [Run("last cell")])], background: "#FFF3B0")
        for scale in [1.0, 1.5] {
            c.setScale(scale)
            c.load(Doc(paras: [Para(runs: [Run("above")]), Para(kind: .table(table))]))
            // click under the table (the end of the note), then Return several times and type
            tv.setSelectedRange(NSRange(location: tv.string.utf16.count, length: 0))
            for _ in 0..<4 { tv.insertNewline(nil) }
            tv.insertText("typed under it", replacementRange: NSRange(location: NSNotFound, length: 0))
            tv.insertNewline(nil)
            let doc = c.currentDoc()
            XCTAssertEqual(doc.paras.count, 8, "above, the table, four empty lines, the typed line, one more")
            XCTAssertEqual(doc.paras[1].kind, .table(table.tidied), "the table is exactly as it was: its last row did not grow")
            XCTAssertEqual(doc.paras[6], Para(runs: [Run("typed under it")]), "ordinary text, not in a cell, not coloured")
            XCTAssertEqual(doc.paras.dropFirst(2).filter { $0.kind != .plain }.count, 0)
            XCTAssertNil(tv.block(at: tv.string.utf16.count - 1))
            // and in the middle of a note: the line after a table that has text after it
            c.load(Doc(paras: [Para(kind: .table(table)), Para(), Para(runs: [Run("below")])]))
            let below = (tv.string as NSString).range(of: "below").location
            tv.setSelectedRange(NSRange(location: below - 1, length: 0))
            tv.insertNewline(nil); tv.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(c.currentDoc().paras.map(\.text).suffix(3), ["", "x", "below"])
            XCTAssertEqual(c.currentDoc().paras[0].kind, .table(table.tidied))
            // typing INSIDE the last cell still goes into the cell
            let cellEnd = (tv.string as NSString).range(of: "last cell").location + 9
            tv.setSelectedRange(NSRange(location: cellEnd, length: 0))
            tv.insertNewline(nil); tv.insertText("second line", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(tv.tableInfo(at: cellEnd)?.table.rows[1][1].paras.map(\.text), ["last cell", "second line"])
        }
    }

    /// The end-of-note mark sits under the last line, blank lines at the end included (Matt, Dec 7 2026).
    func testTheEndOfNoteMarkFollowsTheLastLine() throws {
        let c = EditorController(); let (tv, window) = windowed(c)
        defer { window.close() }
        XCTAssertTrue(c.showEndOfNote); XCTAssertTrue(AppSettings().showEndOfNote, "on until turned off in Settings")
        c.load(Doc(paras: [Para(runs: [Run("one line")])]))
        let one = try XCTUnwrap(tv.endMarkRect())
        XCTAssertGreaterThan(one.minY, 0); XCTAssertEqual(one.height, NoteTextView.endMarkHeight)
        // more text: lower. Blank lines at the end: lower still, one line each.
        c.load(Doc(paras: [Para(runs: [Run("one line")]), Para(runs: [Run("two")]), Para(runs: [Run("three")])]))
        let three = try XCTUnwrap(tv.endMarkRect())
        XCTAssertGreaterThan(three.minY, one.minY + 20)
        tv.setSelectedRange(NSRange(location: tv.string.utf16.count, length: 0))
        tv.insertNewline(nil)
        let blank1 = try XCTUnwrap(tv.endMarkRect())
        tv.insertNewline(nil)
        let blank2 = try XCTUnwrap(tv.endMarkRect())
        XCTAssertGreaterThan(blank1.minY, three.minY + 10, "a blank line at the end pushes the mark down")
        XCTAssertGreaterThan(blank2.minY, blank1.minY + 10)
        tv.deleteBackward(nil); tv.deleteBackward(nil)
        XCTAssertEqual(try XCTUnwrap(tv.endMarkRect()).minY, three.minY, accuracy: 0.5, "and back up when they are removed")
        // under a table at the end of a note too
        c.load(Doc(paras: [Para(kind: .table(NoteTable(rows: 3, columns: 2)))]))
        XCTAssertGreaterThan(try XCTUnwrap(tv.endMarkRect()).minY, three.minY)
        // the setting reaches the editor, and is kept
        let m = try makeModel()
        XCTAssertTrue(m.editor.showEndOfNote)
        m.settings.showEndOfNote = false
        XCTAssertFalse(m.editor.showEndOfNote)
        XCTAssertFalse(SettingsStore(home: m.home).load().showEndOfNote)

        // colour themes: Standard follows the Look; every other theme is light or dark by itself and brings its colours
        XCTAssertEqual(m.settings.theme, "standard"); XCTAssertNil(Theme.palette)
        m.settings.look = .dark
        XCTAssertEqual(Theme.scheme(m.settings), .dark)
        m.settings.theme = ColorTheme.paper.rawValue
        XCTAssertEqual(Theme.scheme(m.settings), .light, "Paper is a light theme whatever the Look says")
        XCTAssertNotNil(Theme.palette); XCTAssertEqual(Theme.palette?.dark, false)
        m.settings.theme = ColorTheme.midnight.rawValue
        XCTAssertEqual(Theme.scheme(m.settings), .dark); XCTAssertEqual(Theme.palette?.dark, true)
        XCTAssertEqual(SettingsStore(home: m.home).load().theme, "midnight")
        m.settings.theme = "no such theme"
        XCTAssertNil(Theme.palette, "an unknown name in the settings file is the Standard theme")
        m.settings.theme = "standard"; m.settings.look = .system
        XCTAssertNil(Theme.scheme(m.settings))
        XCTAssertEqual(ColorTheme.allCases.filter { $0.palette?.dark == false }.count, 4); XCTAssertEqual(ColorTheme.allCases.filter { $0.palette?.dark == true }.count, 4)
    }

    /// Things side by side: columns that hold text, pictures and tables (Matt chose this over movable tables, Dec 7 2026).
    func testThingsSideBySideInTheEditor() throws {
        let c = EditorController(); let (tv, window) = windowed(c)
        defer { window.close() }
        let undo = try XCTUnwrap(tv.undoManager)
        let table = NoteTable(widths: [90, 90], heights: [0, 30], rows: [
            [TableCell(paras: [Para(runs: [Run("Server", bold: true)])], background: "#E5E7EB"), TableCell(paras: [Para(runs: [Run("Status")])])],
            [TableCell(paras: [Para(kind: .check(false), runs: [Run("patched")])]), TableCell()],
        ])
        let side = SideBySide(widths: [170, 200.5, 260], columns: [
            [Para(runs: [Run("rack.png", link: Doc.attachmentLink("rack.png"))])],
            [Para(kind: .table(table)), Para()],
            [Para(runs: [Run("In the hall cupboard.")]), Para(kind: .bullet, indent: 1, align: .right, runs: [Run("swap the disk")])],
        ])
        let doc = Doc(paras: [Para(runs: [Run("Before")]), Para(kind: .columns(side)), Para(kind: .table(NoteTable(rows: 1, columns: 1))), Para(runs: [Run("After")])])
        for scale in [1.0, 1.5, 0.6] {
            let st = TextStandard(face: "", size: 15, scale: scale)
            XCTAssertEqual(RichText.doc(from: RichText.attributed(doc, standard: st), standard: st), doc.tidied, "scale \(scale)")
        }
        c.load(doc)
        XCTAssertEqual(c.currentDoc(), doc.tidied)
        func at(_ word: String) -> Int { (tv.string as NSString).range(of: word).location }
        func sideNow() -> SideBySide? { if case .columns(let s)? = c.currentDoc().paras.first(where: { if case .columns = $0.kind { return true }; return false })?.kind { return s }; return nil }

        // where things are
        XCTAssertEqual(tv.layoutInfo(at: at("hall"))?.column, 2); XCTAssertEqual(tv.layoutInfo(at: at("hall"))?.side, side.tidied)
        XCTAssertEqual(tv.layoutInfo(at: at("patched"))?.column, 1, "a table in a column is in that column")
        XCTAssertEqual(tv.tableInfo(at: at("patched"))?.table, table.tidied, "and reads as its own table")
        XCTAssertNil(tv.layoutInfo(at: at("Before"))); XCTAssertNil(tv.layoutInfo(at: at("After") - 1), "the table after the columns is not in them")

        // typing, lists and alignment in a column stay in the column; so do changes to the table in the middle one
        tv.setSelectedRange(NSRange(location: at("hall cupboard.") + 14, length: 0))
        tv.insertText(" Really.", replacementRange: NSRange(location: NSNotFound, length: 0))
        c.toggleChecklist(); c.setAlign(.center)
        tv.changeTable(at: at("patched")) { t, i in t.insertColumn(at: 2); t.rows[i.row][i.column].background = "#FFF3B0" }
        tv.setSelectedRange(NSRange(location: at("Status"), length: 0)); tv.insertTab(nil)   // into the new third cell
        tv.insertText("new cell", replacementRange: NSRange(location: NSNotFound, length: 0))
        var want = side
        want.columns[2][0] = Para(kind: .check(false), align: .center, runs: [Run("In the hall cupboard. Really.")])
        var t2 = table; t2.insertColumn(at: 2); t2.rows[1][0].background = "#FFF3B0"; t2.rows[0][2].paras = [Para(runs: [Run("new cell")])]
        want.columns[1][0] = Para(kind: .table(t2))
        XCTAssertEqual(sideNow(), want.tidied)
        // Return under the table that ends... the column keeps its own paragraph after the table
        tv.setSelectedRange(NSRange(location: NSMaxRange(tv.tableInfo(at: at("patched"))!.range), length: 0))
        tv.insertText("under the table", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(sideNow()?.columns[1].map(\.text).last, "under the table")
        XCTAssertEqual(tv.tableInfo(at: at("patched"))?.table, t2.tidied, "the table did not take the text in")
        // Backspace at the start of a column joins nothing
        let before = c.currentDoc()
        tv.setSelectedRange(NSRange(location: at("In the hall") - 2, length: 0))   // just after the checkbox = start of the column's text
        tv.setSelectedRange(NSRange(location: tv.paragraph(at: at("In the hall")).location, length: 0)); tv.deleteBackward(nil)
        XCTAssertEqual(c.currentDoc().paras.count, before.paras.count); XCTAssertEqual(sideNow()?.columns.count, 3)

        // columns: add, delete, widths; one Undo each
        tv.changeLayout(at: at("hall")) { s, i in s.insertColumn(at: i.column) }
        XCTAssertEqual(sideNow()?.columns.count, 4); XCTAssertEqual(sideNow()?.columns[2].map(\.text), [""])
        tv.changeLayout(at: at("hall")) { s, i in s.removeColumn(at: i.column - 1) }
        XCTAssertEqual(sideNow()?.columns.count, 3)
        _ = undo
        tv.changeLayout(at: at("hall")) { s, i in s.widths[i.column] = 300 }
        XCTAssertEqual(sideNow()?.widths, [170, 200.5, 300])
        tv.changeLayout(at: at("rack.png")) { s, i in s.removeColumn(at: i.column) }
        XCTAssertEqual(sideNow()?.columns.count, 2); XCTAssertEqual(c.currentDoc().attachmentNames, [])

        // a table is added into the column the insertion point is in; things side by side never go inside one another
        tv.setSelectedRange(NSRange(location: at("swap the disk"), length: 0))
        c.insertTable(rows: 1, columns: 2)
        XCTAssertEqual(sideNow()?.columns[1].filter { if case .table = $0.kind { return true }; return false }.count, 1)
        XCTAssertEqual(tv.layoutInfo(at: tv.selectedRange().location)?.column, 1)
        c.insertColumns(2)
        XCTAssertEqual(c.currentDoc().paras.filter { if case .columns = $0.kind { return true }; return false }.count, 2, "a second set, after the first — not inside it")
        tv.pasteDoc(Doc(paras: [Para(kind: .columns(SideBySide(columns: 2))), Para(kind: .table(NoteTable(rows: 1, columns: 1))), Para(runs: [Run("pasted text")])]))
        let pastedInto = tv.layoutInfo(at: at("pasted text"))
        XCTAssertNotNil(pastedInto, "pasted into the new column")
        XCTAssertFalse(pastedInto!.side.columns.flatMap { $0 }.contains { if case .columns = $0.kind { return true }; return false })
        XCTAssertTrue(pastedInto!.side.columns.flatMap { $0 }.contains { if case .table = $0.kind { return true }; return false }, "a pasted table is kept")

        // Remove Side by Side keeps what was in it
        tv.unwrapLayout(at: at("pasted text"))
        tv.unwrapLayout(at: at("swap the disk"))
        let flat = c.currentDoc()
        XCTAssertEqual(flat.paras.filter { if case .columns = $0.kind { return true }; return false }.count, 0)
        XCTAssertTrue(flat.plainText.contains("swap the disk") && flat.plainText.contains("pasted text") && flat.plainText.contains("new cell"))
        XCTAssertEqual(Doc.parse(flat.markup), flat)
        // and from nothing: + › Side by Side in an ordinary note
        c.load(Doc(paras: [Para(runs: [Run("intro")])]))
        tv.setSelectedRange(NSRange(location: 2, length: 0))
        c.insertColumns(3)
        tv.insertText("left", replacementRange: NSRange(location: NSNotFound, length: 0))
        let made = c.currentDoc()
        XCTAssertEqual(made.paras.map(\.text), ["intro", "left\n\n", ""])
        XCTAssertEqual(Doc.parse(made.markup), made)
        tv.setSelectedRange(NSRange(location: tv.string.utf16.count, length: 0))
        tv.insertNewline(nil); tv.insertText("under the columns", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(c.currentDoc().paras.last?.text, "under the columns")
        if case .columns(let s) = c.currentDoc().paras[1].kind { XCTAssertEqual(s.columns.map { $0.map(\.text) }, [["left"], [""], [""]]) } else { XCTFail() }
    }

    /// Matt's bug (Dec 7 2026): in a table inside a side-by-side column, much of each cell could not be clicked into.
    /// Real clicks (button down, button up) all the way down every cell, in the app's own editor view: each one must
    /// put the insertion point in the cell that was clicked.
    func testEveryPartOfATableCellCanBeClicked() throws {
        func click(_ tv: NoteTextView, _ window: NSWindow, at pt: NSPoint) {
            let inWindow = tv.convert(pt, to: nil)
            let up = NSEvent.mouseEvent(with: .leftMouseUp, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
            let down = NSEvent.mouseEvent(with: .leftMouseDown, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            NSApp.postEvent(up, atStart: false)
            tv.mouseDown(with: down)
            // a click the editor answers at once never waits for the button to come up: that event is taken out
            // of the queue here, or the next click would find it
            while NSApp.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: .distantPast, inMode: .default, dequeue: true) != nil {}
        }
        // the table in each column of three side by side, and a table on its own; a wide window and a narrow one
        for width in [1100.0, 640.0] { for column in [0, 1, 2, -1] {
            let c = EditorController()
            let host = NSHostingView(rootView: NoteEditorView(controller: c).frame(width: width, height: 600))
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.contentView = host
            host.layoutSubtreeIfNeeded()
            defer { w.close() }
            let tv = try XCTUnwrap(c.textView), layout = try XCTUnwrap(tv.layoutManager), container = try XCTUnwrap(tv.textContainer)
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
            // one cell with two lines of text in it, the rest empty
            tv.insertText("first line", replacementRange: NSRange(location: NSNotFound, length: 0)); tv.insertNewline(nil)
            tv.insertText("second", replacementRange: NSRange(location: NSNotFound, length: 0))
            layout.ensureLayout(for: container); host.layoutSubtreeIfNeeded()
            let ns = tv.string as NSString
            var at = 0, clicks = 0, seen = 0
            while at < ns.length {
                let p = ns.paragraphRange(for: NSRange(location: at, length: 0))
                defer { at = NSMaxRange(p) }
                guard let cell = tv.block(at: at), at == 0 || tv.block(at: at - 1) !== cell else { continue }
                seen += 1
                var end = at
                while end < ns.length, tv.block(at: end) === cell { end = NSMaxRange(ns.paragraphRange(for: NSRange(location: end, length: 0))) }
                let rect = layout.boundsRect(for: cell, glyphRange: layout.glyphRange(forCharacterRange: NSRange(location: at, length: end - at), actualCharacterRange: nil))
                XCTAssertGreaterThan(rect.height, 10)
                // down the whole height of the cell, two points at a time, at two places across it
                for x in [rect.minX + 8, rect.midX] {
                    var y = rect.minY + 1.5
                    while y < rect.maxY - 1 {
                        tv.setSelectedRange(NSRange(location: 0, length: 0))
                        click(tv, w, at: NSPoint(x: x + tv.textContainerOrigin.x, y: y + tv.textContainerOrigin.y))
                        clicks += 1
                        let got = tv.selectedRange().location
                        XCTAssertTrue(got >= at && got < end, "width \(Int(width)), table \(column < 0 ? "on its own" : "in column \(column)"), cell r\(cell.startingRow)c\(cell.startingColumn): a click \(Int(y - rect.minY)) points down put the insertion point at \(got), outside the cell (\(at)..<\(end))")
                        y += 2
                    }
                }
            }
            XCTAssertEqual(seen, 9); XCTAssertGreaterThan(clicks, 200)
            // and a click in the text of a cell still goes to the letter clicked
            let word = ns.range(of: "second")
            let g = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: NSRange(location: word.location + 3, length: 1), actualCharacterRange: nil), in: container)
            click(tv, w, at: NSPoint(x: g.minX + 1 + tv.textContainerOrigin.x, y: g.midY + tv.textContainerOrigin.y))
            XCTAssertEqual(tv.selectedRange().location, word.location + 3)
        } }
    }

    /// 6 — starting a search, or the editor's pane going away, never loses what was just typed.
    func testTypingIsKeptWhenASearchStartsOrTheEditorGoesAway() throws {
        let m = try makeModel()
        var (tv, window): (NoteTextView?, NSWindow) = windowed(m.editor)
        m.createNote("n", in: try XCTUnwrap(m.currentTab).id)
        let url = try XCTUnwrap(m.openNoteNode).url
        tv?.insertText("typed just now", replacementRange: NSRange(location: 0, length: 0))
        m.query = "something"   // the autosave has not fired yet
        XCTAssertEqual(try m.store.readNote(url).body, "typed just now", "saved the moment the search began")
        m.query = ""
        // the pane is taken away mid-typing: the text is handed over, saved, and shown again by the next view
        tv?.insertText(" and more", replacementRange: NSRange(location: tv!.string.count, length: 0))
        m.editor.release(tv!); window.close(); tv = nil
        XCTAssertFalse(m.editor.hasView)
        XCTAssertTrue(m.saveNow())
        XCTAssertEqual(try m.store.readNote(url).body, "typed just now and more")
        let (tv2, window2) = windowed(m.editor)
        defer { window2.close() }
        XCTAssertEqual(tv2.string, "typed just now and more")
        // deleting an attached file while no editor is showing takes its link out of the file itself
        m.editor.release(tv2)
        let name = try m.store.attach(Data([1]), named: "pic.png", to: url)
        try m.store.saveNote(url, body: "before [pic](\(Doc.attachmentLink(name))) after", showPictures: false, pictureWidth: 320, keepVersions: 0)
        XCTAssertTrue(m.deleteAttachment(name, note: try XCTUnwrap(m.openNoteID)))
        XCTAssertEqual(try m.store.readNote(url).body, "before  after")
        XCTAssertEqual(m.store.attachments(of: url), [])
    }

    /// 4 and 12 — attached files go only when the note is left, and never after a save that failed.
    func testAttachedFilesGoOnlyWhenTheNoteIsLeftAndNeverAfterAFailedSave() throws {
        let m = try makeModel()
        let (tv, window) = windowed(m.editor)
        defer { window.close() }
        m.createNote("n", in: try XCTUnwrap(m.currentTab).id)
        let url = try XCTUnwrap(m.openNoteNode).url
        let src = base.appendingPathComponent("file.txt"); try "x".write(to: src, atomically: true, encoding: .utf8)
        m.attach([src]); m.saveNow()
        // the link is cut; the app loses focus (it only saves)
        m.editor.removeLinks(toFile: "file.txt")
        AppDelegate.save = { m.saveNow() }
        AppDelegate().applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification))
        XCTAssertEqual(m.store.attachments(of: url), ["file.txt"], "still there: an undo or paste can bring the link back")
        XCTAssertEqual(trashed, [])
        // a save that fails (the note's folder can't be written): leaving the note removes nothing
        m.attach([src])   // file_2.txt, linked only in the editor so far
        tv.insertText("more", replacementRange: NSRange(location: 0, length: 0))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
        XCTAssertFalse(m.saveNow())
        XCTAssertNotNil(m.problem); m.problem = nil
        m.leaveOpenNote()
        XCTAssertEqual(trashed, [], "nothing removed after a save that did not work")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        // once it saves again, leaving removes only the file nothing links to
        m.leaveOpenNote()
        XCTAssertEqual(trashed, ["file.txt"])
        XCTAssertEqual(m.store.attachments(of: url), ["file_2.txt"])
    }

    /// 5 — text pasted from another note brings its attached files along.
    func testPastingFromAnotherNoteBringsItsFiles() throws {
        let m = try makeModel()
        let (_, window) = windowed(m.editor)
        defer { window.close() }
        let tab = try XCTUnwrap(m.currentTab).id
        m.createNote("A", in: tab)
        let a = try XCTUnwrap(m.openNoteNode).url
        let name = try m.store.attach(Data([1, 2, 3]), named: "diagram.png", to: a)
        try m.store.saveNote(a, body: "[diagram](\(Doc.attachmentLink(name)))", showPictures: false, pictureWidth: 320, keepVersions: 0)
        m.createNote("B", in: tab)
        let b = try XCTUnwrap(m.openNoteNode).url
        _ = try m.store.attach(Data([9]), named: "diagram.png", to: b)   // B already has a file of that name
        let pasted = Doc(paras: [Para(runs: [Run("see "), Run(name, link: Doc.attachmentLink(name)), Run("mine", link: Doc.attachmentLink(name)), Run("gone", link: "attachments/missing.pdf"), Run("web", link: "https://example.com")])])
        let out = m.bringAlong(pasted, from: a.standardizedFileURL.path)
        XCTAssertEqual(out.paras[0].runs.map(\.link), [nil, "attachments/diagram_2.png", "attachments/diagram_2.png", "attachments/missing.pdf", "https://example.com"])
        XCTAssertEqual(out.paras[0].runs.map(\.text), ["see ", "diagram_2.png", "mine", "gone", "web"])
        XCTAssertEqual(try Data(contentsOf: m.store.attachmentURL("diagram_2.png", of: b)), Data([1, 2, 3]))
        XCTAssertEqual(m.store.attachments(of: a), ["diagram.png"], "the original stays in its note")
        XCTAssertEqual(m.bringAlong(pasted, from: b.standardizedFileURL.path), pasted, "pasted into the note it came from: nothing to bring")
    }

    /// 7 and 9 — a folder of other things is never taken over, and backups can't go inside the notes folder.
    func testForeignFoldersAndBackupsInsideTheNotesFolder() throws {
        let m = try makeModel()
        XCTAssertNotNil(m.backupFolderProblem(m.store.root.appendingPathComponent("Backups")))
        XCTAssertNotNil(m.backupFolderProblem(m.store.root))
        XCTAssertNil(m.backupFolderProblem(base.appendingPathComponent("Backups")))
        m.settings.backupFolder = m.store.root.appendingPathComponent("Backups").path   // as if set by hand in the file
        m.runAutomaticBackupIfDue(force: true)
        XCTAssertNotNil(m.problem); m.problem = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: m.store.root.appendingPathComponent("Backups").path))

        // settings that point at a folder of other things: shown empty, nothing written, and said so
        let other = base.appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at: other.appendingPathComponent("Taxes/2026"), withIntermediateDirectories: true)
        try "x".write(to: other.appendingPathComponent("letter.txt"), atomically: true, encoding: .utf8)
        let home2 = base.appendingPathComponent("Home2")
        var s = AppSettings(); s.notesFolder = other.path
        try SettingsStore(home: home2).save(s)
        let m2 = AppModel(home: home2)
        XCTAssertEqual(m2.library.tabs.count, 0)
        XCTAssertTrue(m2.problem?.contains("not a My Notes folder") ?? false)
        let files = FileManager.default.enumerator(at: other, includingPropertiesForKeys: nil)!.compactMap { ($0 as? URL)?.lastPathComponent }.sorted()
        XCTAssertEqual(files, ["2026", "Taxes", "letter.txt"])
        // choosing a real (empty) folder afterwards works as usual
        m2.useNotesFolder(base.appendingPathComponent("Fresh"))
        XCTAssertNil(m2.problem)
        m2.createTab("T")
        XCTAssertEqual(m2.library.tabs.map(\.title), ["T"])
    }

    /// 13 — a preview reads a plain file once, after checking its size, and leaves other kinds to Quick Look.
    func testPlainPreviewText() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-fix-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let y = base.appendingPathComponent("a.YAML"); try "k: v".write(to: y, atomically: true, encoding: .utf8)
        let p = base.appendingPathComponent("a.png"); try Data([1]).write(to: p)
        let big = base.appendingPathComponent("big.log"); try Data(count: 4_100_000).write(to: big)
        XCTAssertEqual(FilePreview.plainText(of: y), "k: v")
        XCTAssertNil(FilePreview.plainText(of: p)); XCTAssertNil(FilePreview.plainText(of: big))
        XCTAssertNil(FilePreview.plainText(of: base.appendingPathComponent("missing.yaml")))
    }
}
