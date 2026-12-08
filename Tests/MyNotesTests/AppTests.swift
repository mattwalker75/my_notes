import XCTest
import AppKit
@testable import MyNotes
@testable import MyNotesCore

@MainActor
private func makeTextView(_ controller: EditorController) -> NoteTextView {
    let storage = NSTextStorage(), layout = NSLayoutManager()
    storage.addLayoutManager(layout)
    let container = NSTextContainer(size: NSSize(width: 500, height: CGFloat.greatestFiniteMagnitude))
    layout.addTextContainer(container)
    let tv = NoteTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 400), textContainer: container)
    tv.controller = controller; tv.delegate = controller; tv.isRichText = true; tv.allowsUndo = true
    controller.adopt(tv)
    return tv
}

@MainActor
final class RichTextTests: XCTestCase {
    let standard = TextStandard(face: "", size: 15)
    let sample = Doc(paras: [
        Para(runs: [Run("Plain, "), Run("bold", bold: true), Run(" and "), Run("both", bold: true, italic: true), Run(" then "), Run("under", underline: true)]),
        Para(kind: .bullet, runs: [Run("a bullet")]),
        Para(kind: .bullet, indent: 1, runs: [Run("sub with "), Run("Georgia", face: "Georgia", size: 18)]),
        Para(kind: .check(false), runs: [Run("to do")]),
        Para(kind: .check(true), indent: 2, runs: [Run("done", italic: true)]),
        Para(indent: 3, runs: [Run("tabbed over")]),
        Para(align: .center, runs: [Run("centred")]),
        Para(kind: .bullet, indent: 1, align: .right, runs: [Run("right bullet")]),
        Para(),
        Para(runs: [Run("See "), Run("the dashboard", link: "https://example.com/a?x=1"), Run(" and "), Run("diagram.png", link: Doc.attachmentLink("my diagram.png"))]),
        Para(kind: .bullet),
        Para(runs: [Run("last", face: "Menlo")]),
    ])

    func testWhatTheEditorShowsReadsBackAsTheSameText() {
        let a = RichText.attributed(sample, standard: standard)
        XCTAssertEqual(RichText.doc(from: a, standard: standard), sample.tidied)
        // and with another standard typeface and size, nothing is recorded as "chosen" that wasn't
        let other = TextStandard(face: "Georgia", size: 13)
        let plain = Doc(paras: [Para(runs: [Run("just text "), Run("bold", bold: true)])])
        XCTAssertEqual(RichText.doc(from: RichText.attributed(plain, standard: other), standard: other), plain)
        XCTAssertEqual(RichText.doc(from: NSAttributedString(string: ""), standard: standard), Doc(paras: [Para()]))
        XCTAssertEqual(RichText.doc(from: RichText.attributed(Doc(paras: [Para(runs: [Run("a")]), Para()]), standard: standard), standard: standard).paras.count, 2)
    }

    func testAPictureShownInTheNoteIsStillItsFilesLink() {
        let image = NSImage(size: NSSize(width: 800, height: 400))
        let doc = Doc(paras: [Para(runs: [Run("see "), Run("my words", link: Doc.attachmentLink("pic.png")), Run(" ok")])])
        let a = RichText.attributed(doc, standard: standard, pictureWidth: 200, pictures: { $0 == "pic.png" ? image : nil })
        XCTAssertTrue(a.string.contains("\u{FFFC}"))
        let att = a.attribute(.attachment, at: 4, effectiveRange: nil) as? NSTextAttachment
        XCTAssertEqual(att?.bounds.size, NSSize(width: 200, height: 100))
        XCTAssertEqual(RichText.doc(from: a, standard: standard), doc, "the link's own words come back when pictures are links again")
        XCTAssertEqual(RichText.fileName(RichText.fileURL("my diagram (1).png")), "my diagram (1).png")
        XCTAssertNil(RichText.fileName(URL(string: "https://example.com/x.png")))
    }

    func testListsContinueNestAndEnd() {
        let c = EditorController(); let tv = makeTextView(c)
        c.load(Doc(paras: [Para(runs: [Run("one")])]))
        tv.setSelectedRange(NSRange(location: 3, length: 0))
        c.toggleChecklist()
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .check(false), runs: [Run("one")])])
        tv.insertNewline(nil); tv.insertText("two", replacementRange: tv.selectedRange())
        tv.insertTab(nil)
        XCTAssertEqual(c.currentDoc().paras, [Para(kind: .check(false), runs: [Run("one")]), Para(kind: .check(false), indent: 1, runs: [Run("two")])])
        // Return on an empty item steps out a level, then ends the list
        tv.insertNewline(nil)
        XCTAssertEqual(c.currentDoc().paras.last, Para(kind: .check(false), indent: 1))
        tv.insertNewline(nil)
        XCTAssertEqual(c.currentDoc().paras.last, Para(kind: .check(false), indent: 0))
        tv.insertNewline(nil)
        XCTAssertEqual(c.currentDoc().paras.last, Para())
        tv.insertText("plain", replacementRange: tv.selectedRange())
        XCTAssertEqual(c.currentDoc().paras.last, Para(runs: [Run("plain")]), "typing after a list is not part of a marker")
        // tick the first box, turn the second into a bullet, then back to plain with backspace at its start
        tv.setParagraph(tv.paragraph(at: 0), kind: .check(true), indent: 0)
        XCTAssertEqual(c.currentDoc().paras[0].kind, .check(true))
        let second = tv.paragraph(at: (tv.string as NSString).range(of: "two").location)
        tv.setSelectedRange(NSRange(location: second.location + 2, length: 0))
        c.toggleBullets()
        XCTAssertEqual(c.currentDoc().paras[1], Para(kind: .bullet, indent: 1, runs: [Run("two")]))
        tv.setSelectedRange(NSRange(location: tv.paragraph(at: second.location).location + 2, length: 0))
        tv.deleteBackward(nil)
        XCTAssertEqual(c.currentDoc().paras[1], Para(indent: 1, runs: [Run("two")]))
        tv.setSelectedRange(NSRange(location: tv.paragraph(at: second.location).location, length: 0))
        tv.deleteBackward(nil)
        XCTAssertEqual(c.currentDoc().paras[1], Para(runs: [Run("two")]))
        XCTAssertTrue(c.dirty)
    }

    func testStylesApplyToTheSelectionAndToWhatIsTypedNext() {
        let c = EditorController(); let tv = makeTextView(c)
        c.load(Doc(paras: [Para(runs: [Run("hello world")])]))
        tv.setSelectedRange(NSRange(location: 0, length: 5))
        c.toggleBold(); c.toggleUnderline(); c.setFace("Georgia"); c.setSize(20)
        XCTAssertEqual(c.currentDoc().paras[0].runs, [Run("hello", bold: true, underline: true, face: "Georgia", size: 20), Run(" world")])
        XCTAssertTrue(c.state.bold && c.state.underline); XCTAssertEqual(c.state.face, "Georgia")
        c.toggleBold(); c.setFace("")
        XCTAssertEqual(c.currentDoc().paras[0].runs, [Run("hello", underline: true, size: 20), Run(" world")])
        tv.setSelectedRange(NSRange(location: 11, length: 0))
        c.toggleItalic()
        tv.insertText("!", replacementRange: tv.selectedRange())
        XCTAssertEqual(c.currentDoc().paras[0].runs.last, Run("!", italic: true))
        // a link, then the words after it are not part of it
        c.insertLink(name: "site", target: "https://example.com")
        tv.insertText(" after", replacementRange: tv.selectedRange())
        let runs = c.currentDoc().paras[0].runs
        XCTAssertEqual(runs[runs.count - 2].link, "https://example.com"); XCTAssertNil(runs.last?.link)
        // files in, then one out
        c.insertFiles(["a.pdf", "b.png"])
        XCTAssertEqual(c.currentDoc().attachmentNames, ["a.pdf", "b.png"])
        XCTAssertTrue(c.removeLinks(toFile: "A.PDF"))
        XCTAssertEqual(c.currentDoc().attachmentNames, ["b.png"])
    }

    func testTheViewScaleChangesWhatIsDrawnAndNeverTheNote() {
        // at any scale, what is shown reads back as exactly the same note
        for scale in [0.5, 0.9, 1.3, 1.5, 2.0, 3.0] {
            let st = TextStandard(face: "", size: 15, scale: scale)
            XCTAssertEqual(RichText.doc(from: RichText.attributed(sample, standard: st), standard: st), sample.tidied, "scale \(scale)")
        }
        let c = EditorController(); let tv = makeTextView(c)
        c.load(sample)
        let before = c.currentDoc()
        XCTAssertEqual((tv.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize, 15)
        c.setScale(2)
        XCTAssertEqual((tv.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize, 30)
        XCTAssertEqual(c.currentDoc(), before); XCTAssertFalse(c.dirty, "looking larger is not a change to the note")
        // working while enlarged: sizes chosen are real sizes, lists and indents still count in levels
        XCTAssertEqual(c.state.size, 15)
        tv.setSelectedRange(NSRange(location: 0, length: 5))
        c.setSize(20)
        XCTAssertEqual(c.state.size, 20)
        XCTAssertEqual(c.currentDoc().paras[0].runs[0], Run("Plain", size: 20))
        tv.setSelectedRange(NSRange(location: tv.string.count, length: 0))
        tv.insertNewline(nil); tv.insertText("typed big", replacementRange: tv.selectedRange())
        c.toggleBullets(); c.indent(); c.indent()
        XCTAssertEqual(c.currentDoc().paras.last, Para(kind: .bullet, indent: 2, runs: [Run("typed big", face: "Menlo")]))
        let enlarged = c.currentDoc()
        c.setScale(0.7); c.setScale(1)
        XCTAssertEqual(c.currentDoc(), enlarged)
        XCTAssertTrue(c.dirty)
    }

    func testAlignmentAppliesToTheSelectedParagraphsAndSurvivesListChanges() {
        let c = EditorController(); let tv = makeTextView(c)
        c.load(Doc(paras: [Para(runs: [Run("one")]), Para(runs: [Run("two")]), Para(runs: [Run("three")])]))
        tv.setSelectedRange(NSRange(location: 1, length: 5))   // in "one" and "two"
        c.setAlign(.center)
        XCTAssertEqual(c.currentDoc().paras.map(\.align), [.center, .center, .left])
        XCTAssertEqual(c.state.align, .center)
        tv.setSelectedRange(NSRange(location: 5, length: 0))
        c.toggleBullets(); c.indent()
        XCTAssertEqual(c.currentDoc().paras[1], Para(kind: .bullet, indent: 1, align: .center, runs: [Run("two")]))
        c.setAlign(.right)
        XCTAssertEqual(c.currentDoc().paras.map(\.align), [.center, .right, .left])
        tv.setSelectedRange(NSRange(location: tv.string.count, length: 0))
        XCTAssertEqual(c.state.align, .left)
        c.setAlign(.left)
        XCTAssertFalse(c.currentDoc().markup.contains("{left}"))
        XCTAssertEqual(c.currentDoc().markup, "{center} one\n    {right} - two\nthree")
    }

    func testANewTextViewTakesOverWhatTheOldOneShowed() {
        let c = EditorController()
        var first: NoteTextView? = makeTextView(c)
        c.load(sample)
        first?.insertText("X", replacementRange: NSRange(location: 0, length: 0))
        let edited = c.currentDoc()
        let second = makeTextView(c)
        XCTAssertEqual(c.currentDoc(), edited); XCTAssertTrue(c.dirty)
        XCTAssertTrue(c.textView === second)
        first = nil
        // and with no view at all, what was loaded is still there for the next one
        let d = EditorController(); d.load(sample)
        XCTAssertEqual(d.currentDoc(), sample)
        _ = makeTextView(d)
        XCTAssertEqual(d.currentDoc(), sample.tidied)
    }
}

@MainActor
final class AppModelTests: XCTestCase {
    private var base: URL!

    private func makeModel() throws -> (AppModel, NoteTextView) {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-app-\(UUID().uuidString)")
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        let model = AppModel(home: home)
        let trash = base.appendingPathComponent("Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        model.store.trash = { try FileManager.default.moveItem(at: $0, to: trash.appendingPathComponent(UUID().uuidString + "-" + $0.lastPathComponent)) }
        model.confirm = { _, _, _ in true }
        return (model, makeTextView(model.editor))
    }

    override func tearDown() async throws { if let base { try? FileManager.default.removeItem(at: base) } }

    func testWritingANoteSavesItAsAReadableFile() throws {
        let (m, tv) = try makeModel()
        XCTAssertEqual(m.library.tabs.map(\.title), ["Notes"], "a new notes folder starts with one tab")
        let tab = try XCTUnwrap(m.currentTab)
        m.createDirectory("project 1", in: tab.id)
        let dir = try XCTUnwrap(m.library.tabs[0].children.first)
        m.createNote("How I deploy", in: dir.id)
        let id = try XCTUnwrap(m.openNoteID)
        XCTAssertTrue(m.expanded.contains(dir.id)); XCTAssertEqual(m.selected, id)
        tv.insertText("Back up first", replacementRange: tv.selectedRange())
        m.editor.toggleChecklist()
        m.saveNow()
        let file = base.appendingPathComponent("Notes/Notes_tab/project_1/How_I_deploy_note/note.yaml")
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(text.contains("title: \"How I deploy\"\n")); XCTAssertTrue(text.contains("body: |2-\n  - [ ] Back up first\n"), text)
        XCTAssertEqual(m.library.node(id)?.text, "Back up first")
        XCTAssertEqual(m.hits.count, 0)
        m.query = "back up"
        XCTAssertEqual(m.hits.map(\.title), ["How I deploy"])
        m.query = ""

        // renamed while open: the folder follows and typing still saves to it
        m.rename(id, to: "Deploying")
        tv.insertText(" always", replacementRange: NSRange(location: tv.string.count, length: 0))
        m.saveNow()
        let moved = base.appendingPathComponent("Notes/Notes_tab/project_1/Deploying_note/note.yaml")
        XCTAssertTrue(try String(contentsOf: moved, encoding: .utf8).contains("- [ ] Back up first always"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(m.openNote?.title, "Deploying")

        // tags and the picture switch
        m.setTags(id, ["ops", "#deploy"])
        XCTAssertEqual(m.openNote?.tags, ["ops", "deploy"])
        m.setShowPictures(false)
        XCTAssertTrue(try String(contentsOf: moved, encoding: .utf8).contains("pictures: \"links\""))
        XCTAssertNil(m.problem)
    }

    func testAttachedFilesAndDeletingThem() throws {
        let (m, _) = try makeModel()
        m.createNote("n", in: try XCTUnwrap(m.currentTab).id)
        let id = try XCTUnwrap(m.openNoteID)
        let src = base.appendingPathComponent("my doc.txt"); try "hello".write(to: src, atomically: true, encoding: .utf8)
        m.attach([src, base])
        XCTAssertEqual(m.notice, "Folders can't be attached, only files.")
        m.attachPicture(Data([1, 2, 3]), ext: "png")
        m.saveNow()
        let note = try XCTUnwrap(m.library.node(id))
        XCTAssertEqual(m.store.attachments(of: note.url).count, 2)
        XCTAssertEqual(m.editor.currentDoc().attachmentNames.count, 2)
        XCTAssertTrue(m.deleteAttachment("my_doc.txt", note: id))
        XCTAssertEqual(m.store.attachments(of: note.url).count, 1)
        XCTAssertEqual(m.editor.currentDoc().attachmentNames.count, 1)
        // the link taken out by hand: the file goes when the note is left, not before
        m.editor.removeLinks(toFile: m.store.attachments(of: note.url)[0])
        m.saveNow()
        XCTAssertEqual(m.store.attachments(of: note.url).count, 1)
        m.closeNote()
        XCTAssertEqual(m.store.attachments(of: note.url).count, 0)
        // a note that is not open
        let name = try m.store.attach(src, to: note.url)
        try m.store.saveNote(note.url, body: "see [x](\(Doc.attachmentLink(name))) there", showPictures: false, pictureWidth: 320, keepVersions: 0)
        XCTAssertTrue(m.deleteAttachment(name, note: id))
        XCTAssertEqual(try m.store.readNote(note.url).body, "see  there")
    }

    func testDeletingIsGuardedAndMovingWorksAcrossTabs() throws {
        let (m, _) = try makeModel()
        let tab = try XCTUnwrap(m.currentTab)
        m.createTab("Other")
        let other = try XCTUnwrap(m.currentTab); XCTAssertEqual(other.title, "Other")
        m.selectTab(tab.id)
        m.createDirectory("d", in: tab.id)
        let d = try XCTUnwrap(m.library.tabs[0].children.first)
        m.createNote("inside", in: d.id)
        let note = try XCTUnwrap(m.openNoteID)
        m.delete(d.id)
        XCTAssertEqual(m.problem, "The directory “d” still holds 1 note. Move or delete what is in it first.")
        m.problem = nil
        XCTAssertNotNil(m.library.node(d.id))
        // to the other tab: at its top level; the open note stays open
        m.move(d.id, into: other.id)
        XCTAssertEqual(m.library.trail(to: note).map(\.title), ["Other", "d", "inside"])
        XCTAssertEqual(m.openNoteID, note)
        m.drop(note, on: other.id)
        XCTAssertEqual(m.library.trail(to: note).map(\.title), ["Other", "inside"])
        m.createNote("second", in: other.id)
        let second = try XCTUnwrap(m.openNoteID)
        m.drop(second, on: note)
        XCTAssertEqual(m.library.tabs[1].children.map(\.title), ["d", "second", "inside"], "dropped on a note = placed before it")
        // onto the top edge of the FIRST directory of a tab: the note goes above it, to the very top
        XCTAssertEqual(m.library.tabs[1].children.map(\.title), ["d", "second", "inside"])
        m.drop(note, on: d.id, place: .before)
        XCTAssertEqual(m.library.tabs[1].children.map(\.title), ["inside", "d", "second"])
        // onto its middle: into it; onto the bottom edge of a closed directory or of a note: just after it
        m.drop(second, on: d.id, place: .into)
        XCTAssertEqual(m.library.tabs[1].children.map(\.title), ["inside", "d"])
        m.expanded.remove(d.id)
        m.drop(note, on: d.id, place: .after)
        XCTAssertEqual(m.library.tabs[1].children.map(\.title), ["d", "inside"])
        m.drop(second, on: note, place: .after)
        XCTAssertEqual(m.library.tabs[1].children.map(\.title), ["d", "inside", "second"], "after the last one = at the end")
        m.drop(second, on: d.id, place: .after)
        XCTAssertEqual(m.library.tabs[1].children.map(\.title), ["d", "second", "inside"])
        // the bottom edge of an OPEN directory with something in it = the top of what it holds
        m.drop(note, on: d.id, place: .into); m.expanded.insert(d.id)
        m.drop(second, on: d.id, place: .after)
        XCTAssertEqual(m.library.node(d.id)?.children.map(\.title), ["second", "inside"])
        m.drop(note, on: d.id, place: .before); m.drop(second, on: note, place: .after)
        XCTAssertEqual(m.library.tabs[1].children.map(\.title), ["inside", "second", "d"])
        m.drop(d.id, on: note, place: .before); m.drop(note, on: second, place: .after)
        XCTAssertEqual(m.library.tabs[1].children.map(\.title), ["d", "second", "inside"])
        // a directory dropped on its own edge or into itself changes nothing
        m.drop(d.id, on: d.id, place: .before)
        XCTAssertEqual(m.library.tabs[1].children.map(\.title), ["d", "second", "inside"]); XCTAssertNil(m.problem)
        // which part of a row means what
        XCTAssertEqual([2, 14, 26].map { AppModel.dropPlace(y: $0, height: 28, isContainer: true) }, [.before, .into, .after])
        XCTAssertEqual([2, 13, 15, 26].map { AppModel.dropPlace(y: $0, height: 28, isContainer: false) }, [.before, .before, .after, .after])
        // where new things go: into the selected directory (or the directory of the selected note); with nothing
        // selected, the top level of the tab — so several can be made there one after another
        m.selectTab(other.id); m.selected = d.id
        XCTAssertEqual(m.targetContainer?.id, d.id)
        m.selected = nil
        XCTAssertEqual(m.targetContainer?.id, other.id)
        m.createDirectory("top one", in: m.targetContainer!.id)
        XCTAssertEqual(m.targetContainer?.title, "top one", "the new directory is selected, as before")
        m.selected = nil
        m.createDirectory("top two", in: m.targetContainer!.id)
        m.selected = nil
        m.createNote("top note", in: m.targetContainer!.id)
        XCTAssertEqual(Set(m.library.tabs[1].children.map(\.title)).isSuperset(of: ["top one", "top two", "top note"]), true)
        XCTAssertEqual(m.targetContainer?.id, other.id, "a note at the top level: new things still go to the top level")
        for id in m.library.tabs[1].children.filter({ ["top one", "top two", "top note"].contains($0.title) }).map(\.id) { m.delete(id) }
        XCTAssertNil(m.problem)
        m.selectTab(tab.id)
        // tabs need names of their own: said before anything is made, and refused if asked anyway
        XCTAssertEqual(m.tabNameProblem(" other "), "There is already a tab called “Other”. Each tab needs a name of its own.")
        XCTAssertNil(m.tabNameProblem("Other", except: other.id), "a tab may keep its own name")
        XCTAssertNil(m.tabNameProblem("Third")); XCTAssertNil(m.tabNameProblem("  "))
        m.createTab("OTHER")
        XCTAssertEqual(m.problem, "There is already a tab called “Other”. Each tab needs a name of its own."); m.problem = nil
        m.rename(tab.id, to: "other")
        XCTAssertNotNil(m.problem); m.problem = nil
        XCTAssertEqual(m.library.tabs.map(\.title), ["Notes", "Other"])
        // names in one place: said before anything is made, and a move onto a taken name is blocked with the reason
        XCTAssertEqual(m.nameProblem(" SECOND ", kind: .note, in: other.id), "“Other” already has a note called “second”. Two notes in the same place can't have the same name.")
        XCTAssertNil(m.nameProblem("second", kind: .directory, in: other.id), "a directory may share a note's name")
        XCTAssertNil(m.nameProblem("second", kind: .note, in: other.id, except: second), "a note may keep its own name")
        XCTAssertNil(m.nameProblem("second", kind: .note, in: d.id), "another place")
        m.createNote("Second", in: other.id)
        XCTAssertNotNil(m.problem); m.problem = nil
        m.selectTab(tab.id)
        m.createNote("second", in: tab.id)
        let twin = try XCTUnwrap(m.openNoteID)
        m.move(twin, into: other.id)
        XCTAssertEqual(m.problem, "It can't be moved there: “Other” already has a note called “second”. Rename one of them first."); m.problem = nil
        XCTAssertEqual(m.library.trail(to: twin).map(\.title), ["Notes", "second"], "it stayed where it was")
        m.rename(twin, to: "second copy"); m.move(twin, into: other.id)
        XCTAssertNil(m.problem); XCTAssertEqual(m.library.tab(containing: twin)?.title, "Other")
        m.drop(twin, on: d.id, place: .into)
        // tabs: before, after, to the end
        m.createTab("Third")
        let third = try XCTUnwrap(m.currentTab).id
        XCTAssertEqual(m.library.tabs.map(\.title), ["Notes", "Other", "Third"])
        m.moveTab(third, after: tab.id)
        XCTAssertEqual(m.library.tabs.map(\.title), ["Notes", "Third", "Other"])
        m.moveTab(tab.id, after: other.id)
        XCTAssertEqual(m.library.tabs.map(\.title), ["Third", "Other", "Notes"])
        m.moveTab(tab.id, before: third)
        XCTAssertEqual(m.library.tabs.map(\.title), ["Notes", "Third", "Other"])
        m.delete(third)
        XCTAssertEqual(m.library.tabs.map(\.title), ["Notes", "Other"])
        // the switch in Settings
        m.move(note, into: d.id)
        m.settings.allowDeletingWithData = true
        m.open(note)
        m.delete(other.id)
        XCTAssertNil(m.problem)
        XCTAssertEqual(m.library.tabs.map(\.title), ["Notes"])
        XCTAssertNil(m.openNoteID, "the open note went with its tab")
        XCTAssertEqual(SettingsStore(home: m.home).load().allowDeletingWithData, true)
        // the view scale: in steps, inside its range, kept in settings
        m.zoom(2); XCTAssertEqual(m.settings.noteZoom, 120); XCTAssertEqual(m.editor.standard.scale, 1.2)
        m.zoom(100); XCTAssertEqual(m.settings.noteZoom, 300)
        m.zoom(-100); XCTAssertEqual(m.settings.noteZoom, 50)
        XCTAssertEqual(SettingsStore(home: m.home).load().noteZoom, 50)
        m.zoom(0); XCTAssertEqual(m.settings.noteZoom, 100)
    }

    func testVersionsAndReveal() throws {
        let (m, tv) = try makeModel()
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        m.store.now = { clock }
        m.createNote("n", in: try XCTUnwrap(m.currentTab).id)
        let id = try XCTUnwrap(m.openNoteID)
        tv.insertText("first", replacementRange: tv.selectedRange()); m.saveNow()
        clock += 3600
        tv.insertText(" second", replacementRange: tv.selectedRange()); m.saveNow()
        XCTAssertEqual(m.versions.map { m.versionText($0).plainText }, ["first"])
        m.restore(m.versions[0])
        XCTAssertEqual(m.editor.currentDoc().plainText, "first")
        XCTAssertEqual(m.versions.map { m.versionText($0).plainText }, ["first second", "first"])
        // delete the version reverted from (asked first; to the Trash), then one no longer wanted
        var asked: [String] = []
        m.confirm = { title, _, _ in asked.append(title); return asked.count != 1 }
        XCTAssertFalse(m.deleteVersion(m.versions[0], when: "then"), "Cancel keeps it")
        XCTAssertEqual(m.versions.count, 2)
        XCTAssertTrue(m.deleteVersion(m.versions[0], when: "then"))
        XCTAssertEqual(asked, ["Delete the version from then?", "Delete the version from then?"])
        XCTAssertEqual(m.versions.map { m.versionText($0).plainText }, ["first"])
        XCTAssertEqual(m.editor.currentDoc().plainText, "first", "the note itself is not changed")
        XCTAssertTrue(m.deleteVersion(m.versions[0], when: "then"))
        XCTAssertEqual(m.versions.count, 0)
        XCTAssertThrowsError(try m.store.deleteVersion(NoteVersion(url: m.store.root.appendingPathComponent("Notes_tab/n_note/note.yaml"), date: Date())), "only a file in a versions folder")
        XCTAssertNil(m.problem)
        m.confirm = { _, _, _ in true }
        m.closeNote(); m.selected = nil
        m.reveal(id)
        XCTAssertEqual(m.openNoteID, id)
        // the menu bar panel's list: the notes changed most recently, newest first
        clock += 60
        m.createNote("later", in: try XCTUnwrap(m.currentTab).id)
        XCTAssertEqual(MenuBarPanel.recent(m.library).map(\.title), ["later", "n"])
        XCTAssertEqual(MenuBarPanel.recent(m.library, count: 1).map(\.title), ["later"])
        XCTAssertFalse(AppSettings().menuBarItem, "off until turned on in Settings")
        m.open(id)
        // a second model on the same folder opens where the first left off
        let again = AppModel(home: m.home)
        XCTAssertEqual(again.openNoteID, id)
    }

    /// The grip on the folders' line: a click closes and opens them; pressing and dragging moves the line like the
    /// line itself (Matt, Dec 8 2026). Real mouse events, sent to the grip in a real window.
    func testTheGripClicksAndDragsLikeTheLine() throws {
        let (m, _) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        let c = FoldersController(model: m)
        var down = true
        c.mouseIsDown = { down }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 700), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        defer { w.close() }
        w.contentViewController = c
        w.setContentSize(NSSize(width: 1200, height: 700))
        func settle(_ seconds: Double = 0.1) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        for _ in 0..<50 where !c.isReady { c.view.layoutSubtreeIfNeeded(); settle(0.05) }
        XCTAssertTrue(c.isReady)
        XCTAssertEqual(c.treeWidth, 260, accuracy: 1, "opens at the width in the settings")

        // where the press began, in the window (a real mouse reports places in the window, which stay put while the
        // grip moves with the line)
        var pressed = NSPoint.zero
        func event(_ type: NSEvent.EventType, _ x: CGFloat) -> NSEvent {
            if type == .leftMouseDown { pressed = c.grip.convert(NSPoint(x: GripView.width / 2, y: GripView.height / 2), to: nil) }
            return NSEvent.mouseEvent(with: type, location: NSPoint(x: pressed.x + x, y: pressed.y), modifierFlags: [], timestamp: 0,
                                      windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func drag(_ dx: CGFloat) {
            down = true
            c.grip.mouseDown(with: event(.leftMouseDown, 0))
            for step in 1...5 { c.grip.mouseDragged(with: event(.leftMouseDragged, dx * CGFloat(step) / 5)) }
            c.grip.mouseUp(with: event(.leftMouseUp, dx))
            settle(0.6)   // the width is saved once the line stops
            down = false
        }

        drag(80)
        XCTAssertFalse(c.foldersClosed)
        XCTAssertEqual(c.treeWidth, 340, accuracy: 1, "dragging the grip right widens the folders")
        XCTAssertEqual(m.settings.foldersWidth, 340, accuracy: 1, "and the width is kept")
        drag(-60)
        XCTAssertEqual(c.treeWidth, 280, accuracy: 1, "dragging it left narrows them")
        drag(500)
        XCTAssertEqual(c.treeWidth, 420, accuracy: 1, "no wider than the line allows")
        drag(-300)
        XCTAssertEqual(c.treeWidth, 200, accuracy: 1, "no narrower than the line allows, short of closing")
        XCTAssertFalse(c.foldersClosed)
        drag(-150)
        XCTAssertTrue(c.foldersClosed, "dragged on past half the narrowest, they close")
        XCTAssertTrue(m.settings.foldersHidden)
        drag(310)
        XCTAssertFalse(c.foldersClosed, "dragging the grip out from the edge opens them")
        XCTAssertEqual(c.treeWidth, 310, accuracy: 2)
        XCTAssertFalse(m.settings.foldersHidden)

        // a press that hardly moves is a click: it closes them, and a second click opens them again
        c.grip.mouseDown(with: event(.leftMouseDown, 0)); c.grip.mouseDragged(with: event(.leftMouseDragged, 1)); c.grip.mouseUp(with: event(.leftMouseUp, 1))
        XCTAssertTrue(m.settings.foldersHidden)
        c.update(); settle(0.5)
        XCTAssertTrue(c.foldersClosed, "the click closed them")
        c.grip.mouseDown(with: event(.leftMouseDown, 0)); c.grip.mouseUp(with: event(.leftMouseUp, 0))
        c.update(); settle(0.5)
        XCTAssertFalse(c.foldersClosed, "a second click opened them")
        XCTAssertEqual(c.treeWidth, 310, accuracy: 2, "at the width they had")
    }

    func testTheFoldersCloseAndOpenAndStayThatWay() throws {
        let (m, _) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        XCTAssertFalse(m.settings.foldersHidden)
        m.toggleFolders()
        XCTAssertTrue(m.settings.foldersHidden, "the grip closes the folders")
        XCTAssertTrue(AppModel(home: m.home).settings.foldersHidden, "and the window opens that way next time")
        m.toggleFolders()
        XCTAssertFalse(m.settings.foldersHidden, "a second click opens them again")
        XCTAssertFalse(AppModel(home: m.home).settings.foldersHidden)
    }
}
