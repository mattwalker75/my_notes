// Help › My Notes Help: the help pages in a window of their own (HelpWindow.swift). The window is kept off the
// screen (Windows.orderFront); moving around is driven through HelpState with no window at all.
import XCTest
import AppKit
import SwiftUI
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class HelpWindowAppTests: XCTestCase {
    /// The repo's own Help folder, found from this file.
    static let helpFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Help", isDirectory: true)

    private var base: URL!
    private var fronted: [NSWindow] = []
    private var keptState: HelpState!

    /// A Help folder of the tests' own (the real pages will change; these stay).
    private var pages: URL!

    override func setUp() async throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-help-\(UUID().uuidString)")
        pages = base.appendingPathComponent("Help", isDirectory: true)
        try FileManager.default.createDirectory(at: pages.appendingPathComponent("pictures"), withIntermediateDirectories: true)
        let files = [
            "index.md": "# My Notes Help\n\n## Getting started\n\n- [The window](the-window.md)\n- [Where your notes are kept](your-notes-folder.md)\n\n## Reference\n\n- [Keys](keys.md)\n",
            "the-window.md": "# The window\n\nThe tabs and the tree. See [Keys](keys.md).\n\n![The main window](pictures/the-window.png)\n",
            "your-notes-folder.md": "# Where your notes are kept\n\n1. Open Settings.\n2. Click **Show in Finder**.\n",
            "keys.md": "# Keys\n\n| Key | Does |\n|---|---|\n| ⌘B | Bold |\n",
        ]
        for (name, text) in files { try text.write(to: pages.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: pages.appendingPathComponent("pictures/the-window.png"))
        XCTAssertEqual(try HelpBook.load(pages).problems(), [])
        fronted = []
        Windows.orderFront = { [weak self] in self?.fronted.append($0) }
        keptState = HelpState.shared
        HelpState.shared = HelpState(library: HelpLibrary(places: [pages]))
    }

    override func tearDown() async throws {
        Windows.close(key: Windows.helpKey)
        Windows.orderFront = { $0.makeKeyAndOrderFront(nil) }
        HelpState.shared = keptState
        if let base { try? FileManager.default.removeItem(at: base) }
    }

    private func makeModel() throws -> AppModel {
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        return AppModel(home: home)
    }

    private var state: HelpState { HelpState.shared }

    // MARK: - the window

    func testShowHelpOpensOneWindowAndASecondCallBringsTheSameOneForward() throws {
        let m = try makeModel()
        m.showHelp()
        let w = try XCTUnwrap(Windows.window(key: "help"))
        XCTAssertEqual(w.title, "My Notes Help")
        XCTAssertEqual(state.selection, "the-window", "the first page")
        XCTAssertEqual(w.contentLayoutRect.size, NSSize(width: 1040, height: 720))
        XCTAssertGreaterThanOrEqual(w.contentMinSize.width, 680); XCTAssertGreaterThanOrEqual(w.contentMinSize.height, 420)
        XCTAssertTrue(w.styleMask.contains(.resizable))
        m.showHelp()
        XCTAssertTrue(Windows.window(key: "help") === w)
        XCTAssertEqual(fronted.count, 2)
        XCTAssertTrue(fronted.allSatisfy { $0 === w }, "brought forward, not made again")
    }

    func testShowHelpAtAPageAlsoWhenTheWindowIsOpen() throws {
        let m = try makeModel()
        m.showHelp("keys")
        XCTAssertEqual(state.selection, "keys")
        let w = Windows.window(key: "help")
        m.showHelp("the-window")
        XCTAssertEqual(state.selection, "the-window")
        m.showHelp()
        XCTAssertEqual(state.selection, "the-window", "with no page named it stays where it was")
        XCTAssertTrue(Windows.window(key: "help") === w)
    }

    func testClosingAndOpeningAgain() throws {
        let m = try makeModel()
        m.showHelp("keys")
        let first = try XCTUnwrap(Windows.window(key: "help"))
        Windows.close(key: "help")
        XCTAssertNil(Windows.window(key: "help"))
        m.showHelp()
        let second = try XCTUnwrap(Windows.window(key: "help"))
        XCTAssertFalse(first === second)
        XCTAssertEqual(state.selection, "keys", "where it was")
    }

    /// A window closed and opened again shows the page it showed, but not the last time's search words or its Back.
    func testAWindowOpenedAgainKeepsItsPageButNotItsSearchOrBack() throws {
        let m = try makeModel()
        m.showHelp()
        XCTAssertEqual(state.follow(try XCTUnwrap(URL(string: "keys.md"))), .page("keys"))
        state.query = "bold"
        XCTAssertTrue(state.canGoBack)
        Windows.close(key: Windows.helpKey)
        m.showHelp()
        XCTAssertEqual(state.selection, "keys", "where it was")
        XCTAssertEqual(state.query, "", "no search words from last time")
        XCTAssertEqual(state.shown.count, 3, "every page listed")
        XCTAssertFalse(state.canGoBack, "no Back to a page of last time")
        // brought forward (not closed): everything stays
        state.query = "bold"
        _ = state.follow(try XCTUnwrap(URL(string: "the-window.md")))
        m.showHelp()
        XCTAssertEqual(state.query, "bold")
        XCTAssertTrue(state.canGoBack)
    }

    /// Opened at a page the search words hide (Help › Keyboard Shortcuts): the search goes, so the page is listed.
    func testOpeningAtAPageTheSearchHidesClearsTheSearch() throws {
        let m = try makeModel()
        m.showHelp()
        state.query = "finder"
        XCTAssertEqual(state.shown.map(\.id), ["your-notes-folder"])
        m.showHelp("keys")
        XCTAssertEqual(state.selection, "keys")
        XCTAssertEqual(state.query, "")
        XCTAssertTrue(state.shown.contains { $0.id == "keys" })
        // a page the search does list: the words stay
        state.query = "finder"
        m.showHelp("your-notes-folder")
        XCTAssertEqual(state.query, "finder")
    }

    /// The Format menu and Add a Link… never change the note behind the Help window (its search box looks like a
    /// place to write, and ⌘B there would bold words in a note out of sight).
    func testTheNoteCommandsDoNotReachTheNoteBehindTheHelpWindow() throws {
        let m = try makeModel()
        m.showHelp()
        let help = try XCTUnwrap(Windows.window(key: Windows.helpKey))
        let kept = Windows.front
        defer { Windows.front = kept }
        Windows.front = { help }
        XCTAssertNil(m.frontHost, "the Help window in front: nothing to write in")
        Windows.front = { nil }
        XCTAssertTrue(m.frontHost === m, "no window in front: the main window's note, as before")
    }

    func testEscClosesTheWindow() throws {
        let m = try makeModel()
        m.showHelp()
        let w = try XCTUnwrap(Windows.window(key: "help"))
        let esc = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                 context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        w.sendEvent(esc)
        XCTAssertNil(Windows.window(key: "help"))
    }

    /// Esc with words in the search box takes the words away, as it does in the main window's search; only an
    /// Esc with nothing typed closes the window.
    func testEscClearsASearchFirstAndClosesTheWindowOnlyWhenTheBoxIsEmpty() throws {
        let m = try makeModel()
        m.showHelp()
        let w = try XCTUnwrap(Windows.window(key: "help"))
        func esc() throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                           context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        }
        state.query = "Finder"
        XCTAssertEqual(state.shown.count, 1)
        w.sendEvent(try esc())
        XCTAssertNotNil(Windows.window(key: "help"), "the first Esc only clears the search")
        XCTAssertEqual(state.query, "")
        XCTAssertEqual(state.shown.count, 3)
        w.sendEvent(try esc())
        XCTAssertNil(Windows.window(key: "help"), "with nothing typed, Esc closes the window")
    }

    /// ⌘F while the Help window is in front puts the insertion point in its search box, and the window takes the
    /// key itself (before the menus, whose Find in This Note… would open the find bar of a note behind it).
    func testCommandFPutsTheInsertionPointInTheSearchBox() throws {
        let m = try makeModel()
        m.showHelp()
        let w = try XCTUnwrap(Windows.window(key: "help") as? HelpNSWindow)
        w.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        w.makeFirstResponder(nil)
        let cg = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 3, keyDown: true))   // F
        cg.flags = .maskCommand
        let press = try XCTUnwrap(NSEvent(cgEvent: cg))
        XCTAssertTrue(w.performKeyEquivalent(with: press))
        let editor = try XCTUnwrap(w.firstResponder as? NSTextView, "the search box has the keys")
        let field = try XCTUnwrap(editor.delegate as? NSTextField)
        XCTAssertEqual(field.placeholderString, "Search the help")
        // other keys are left to the window and the menus
        cg.flags = [.maskCommand, .maskShift]
        XCTAssertFalse(HelpNSWindow.isFind(try XCTUnwrap(NSEvent(cgEvent: cg))))
    }

    /// SwiftUI drops "?" as a menu key (found Dec 15 2026): ⌘? is put on Help › My Notes Help by hand, and the press
    /// itself is known whatever the menu holds.
    func testCommandQuestionMarkIsOnTheHelpItemAndIsKnownAsThePress() throws {
        let kept = NSApp.helpMenu
        defer { NSApp.helpMenu = kept }
        let menu = NSMenu(title: "Help")
        let item = menu.addItem(withTitle: HelpMenuKey.title, action: nil, keyEquivalent: "")
        menu.addItem(withTitle: "Keyboard Shortcuts", action: nil, keyEquivalent: "")
        NSApp.helpMenu = menu
        HelpMenuKey.mark()
        XCTAssertEqual(item.keyEquivalent, "?")
        XCTAssertEqual(item.keyEquivalentModifierMask, .command)
        XCTAssertEqual(menu.items[1].keyEquivalent, "", "only that item")
        // the press: ⌘? (Shift is how ? is typed), and nothing else
        func press(_ chars: String, _ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                             characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: 44)!
        }
        XCTAssertTrue(HelpMenuKey.isHelpKey(press("?", [.command, .shift])))
        XCTAssertTrue(HelpMenuKey.isHelpKey(press("?", [.command])))
        XCTAssertFalse(HelpMenuKey.isHelpKey(press("?", [.shift])), "typing a question mark")
        XCTAssertFalse(HelpMenuKey.isHelpKey(press("/", [.command])))
        XCTAssertFalse(HelpMenuKey.isHelpKey(press("?", [.command, .option, .shift])))
    }

    /// Edit › Find in This Note… chosen from the menu while the Help window is in front: its search box, not a note.
    func testFindFromTheMenuWithTheHelpWindowInFrontGoesToItsSearchBox() throws {
        let m = try makeModel()
        m.showHelp()
        let w = try XCTUnwrap(Windows.window(key: "help") as? HelpNSWindow)
        w.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        w.makeFirstResponder(nil)
        XCTAssertTrue(FindInNote.runInHelp(.showFindInterface, front: w))
        XCTAssertEqual(((w.firstResponder as? NSTextView)?.delegate as? NSTextField)?.placeholderString, "Search the help")
        XCTAssertFalse(FindInNote.runInHelp(.showFindInterface, front: NSWindow()), "another window: the note's find, as before")
    }

    func testThePagesMissingIsAPlainSentence() throws {
        HelpState.shared = HelpState(library: HelpLibrary(places: [base.appendingPathComponent("nowhere")]))
        let m = try makeModel()
        m.showHelp("keys")
        XCTAssertNotNil(Windows.window(key: "help"))
        let problem = try XCTUnwrap(state.library.problem)
        XCTAssertTrue(problem.contains("missing"), problem)
        XCTAssertTrue(problem.lowercased().contains("installing the app again"), problem)
        XCTAssertEqual(state.shown, [])
    }

    // MARK: - moving around (no window)

    private func loadedState() -> HelpState {
        let s = HelpState(library: HelpLibrary(places: [pages]))
        s.library.load(); s.refresh()
        return s
    }

    func testGoBackAndFollow() throws {
        let s = loadedState()
        s.open(at: nil)
        XCTAssertEqual(s.selection, "the-window")
        XCTAssertFalse(s.canGoBack)

        // a link to another page: that page, and Back
        XCTAssertEqual(s.follow(try XCTUnwrap(URL(string: "keys.md"))), .page("keys"))
        XCTAssertEqual(s.selection, "keys")
        XCTAssertTrue(s.canGoBack)
        s.back()
        XCTAssertEqual(s.selection, "the-window")
        XCTAssertFalse(s.canGoBack)
        XCTAssertEqual(s.follow(try XCTUnwrap(URL(string: "help:keys#top"))), .page("keys"))
        XCTAssertEqual(s.follow(try XCTUnwrap(URL(string: "./your-notes-folder.md"))), .page("your-notes-folder"))
        XCTAssertEqual(s.history, ["the-window", "keys"])

        // a web address: the Mac opens it; the page stays
        let web = try XCTUnwrap(URL(string: "https://example.org/page"))
        XCTAssertEqual(s.follow(web), .browser(web))
        XCTAssertEqual(s.follow(try XCTUnwrap(URL(string: "HTTP://example.org"))), .browser(try XCTUnwrap(URL(string: "HTTP://example.org"))))
        // anything else: nothing
        for refused in ["mailto:someone@example.org", "file:///etc/hosts", "nowhere.md", "javascript:alert(1)", "ftp://example.org/x"] {
            XCTAssertEqual(s.follow(try XCTUnwrap(URL(string: refused))), .nothing, refused)
        }
        XCTAssertEqual(s.selection, "your-notes-folder")

        // choosing a page on the left starts afresh: no Back
        s.go("keys", remember: false)
        XCTAssertFalse(s.canGoBack)
        // the page already shown: nothing changes
        s.go("keys", remember: true)
        XCTAssertFalse(s.canGoBack)
    }

    /// The links the page's words really carry (as the system's Markdown reader makes them) are followed.
    func testTheLinksAPageCarriesAreFollowed() throws {
        let s = loadedState()
        s.open(at: nil)
        let words = HelpPage.inline("See [the keys](keys.md), [the folder](help:your-notes-folder) and [a site](https://example.org).")
        let links = words.runs.compactMap(\.link)
        XCTAssertEqual(links.count, 3)
        XCTAssertEqual(s.follow(links[0]), .page("keys"))
        XCTAssertEqual(s.follow(links[1]), .page("your-notes-folder"))
        XCTAssertEqual(s.follow(links[2]), .browser(links[2]))
        XCTAssertEqual(s.history, ["the-window", "keys"])
    }

    func testTheSearchNarrowsTheTopics() {
        let s = loadedState()
        XCTAssertEqual(s.shown.map(\.id), ["the-window", "your-notes-folder", "keys"])
        s.query = "show in FINDER"
        XCTAssertEqual(s.shown.map(\.id), ["your-notes-folder"])
        XCTAssertNil(s.noMatch)
        s.query = "bold"
        XCTAssertEqual(s.shown.map(\.id), ["keys"], "a table's words")
        s.query = "  zzz nothing  "
        XCTAssertEqual(s.shown, [])
        XCTAssertEqual(s.noMatch, "No page mentions “zzz nothing”.")
        s.query = ""
        XCTAssertEqual(s.shown.count, 3)
    }

    func testThePagesAreNotReadAgainForASearch() throws {
        // the pages are taken away from the disk once they are read
        let lib = HelpLibrary(places: [pages])
        let s = HelpState(library: lib)
        lib.load(); s.refresh()
        XCTAssertNotNil(lib.image("the-window.png"))
        try FileManager.default.removeItem(at: pages)
        s.query = "finder"
        XCTAssertEqual(s.shown.map(\.id), ["your-notes-folder"])
        s.query = "keys"
        XCTAssertFalse(s.shown.isEmpty)
        XCTAssertEqual(lib.loads, 1)
        XCTAssertNotNil(lib.blocks["keys"])
        XCTAssertNotNil(lib.image("the-window.png"), "a picture is kept once read")
        XCTAssertEqual(lib.picturesRead, 1)
    }

    func testEveryPageTheAppOpensByNameIsThere() throws {
        let book = try HelpBook.load(Self.helpFolder)
        XCTAssertFalse(HelpPages.openedByName.isEmpty)
        for id in HelpPages.openedByName { XCTAssertNotNil(book.topic(id), "the app opens “\(id)”, which Help/index.md does not list") }
    }

    // MARK: - drawing

    /// How many of the page's points (right of the topics) are mostly red (or mostly blue), as drawn now.
    private func points(mostly blue: Bool, in view: NSView) throws -> Int {
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        var n = 0
        let scale = CGFloat(rep.pixelsWide) / view.bounds.width
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: Int(300 * scale), to: rep.pixelsWide, by: 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let (main, others) = blue ? (c.blueComponent, max(c.redComponent, c.greenComponent))
                                          : (c.redComponent, max(c.blueComponent, c.greenComponent))
                if main > 0.6, others < 0.4 { n += 1 }
            }
        }
        return n
    }

    /// A new accent or colour theme chosen while the window is open reaches the page itself (the note's box, a
    /// link, a code block), not only the list of topics.
    func testThePageTakesANewAccentWhileTheWindowIsOpen() throws {
        try "# Keys\n\n> A note, drawn in the accent.\n\nSee [the window](the-window.md).\n"
            .write(to: pages.appendingPathComponent("keys.md"), atomically: true, encoding: .utf8)
        let keptAccent = Theme.accentNS
        defer { Theme.accentNS = keptAccent }
        let s = loadedState()
        s.go("keys", remember: false)
        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), blue = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
        Theme.accentNS = red
        let host = NSHostingView(rootView: HelpView(state: s, library: s.library, look: "red"))
        host.frame = NSRect(x: 0, y: 0, width: 940, height: 680)
        let w = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        defer { w.close() }
        w.contentView = host
        XCTAssertGreaterThan(try points(mostly: false, in: host), 0, "the note's symbol and the link in the accent")
        Theme.accentNS = blue
        host.rootView = HelpView(state: s, library: s.library, look: "blue")
        XCTAssertEqual(try points(mostly: false, in: host), 0, "nothing left in the old accent")
        XCTAssertGreaterThan(try points(mostly: true, in: host), 0)
    }

    func testAPictureIsDrawnAtHalfItsPixelsAndOnlyEverScaledDown() {
        // taken at 2x: half its pixels
        XCTAssertEqual(HelpPicture.size(pixels: CGSize(width: 800, height: 600), column: 720), CGSize(width: 400, height: 300))
        // wider than the column: scaled down to it, keeping its shape
        XCTAssertEqual(HelpPicture.size(pixels: CGSize(width: 2000, height: 1000), column: 720), CGSize(width: 720, height: 360))
        // never scaled up
        XCTAssertEqual(HelpPicture.size(pixels: CGSize(width: 100, height: 50), column: 720), CGSize(width: 50, height: 25))
        XCTAssertEqual(HelpPicture.size(pixels: CGSize(width: 1440, height: 900), column: 720), CGSize(width: 720, height: 450))
        // no column given: its own size
        XCTAssertEqual(HelpPicture.size(pixels: CGSize(width: 3000, height: 2000), column: .infinity), CGSize(width: 1500, height: 1000))
        XCTAssertEqual(HelpPicture.size(pixels: CGSize(width: 3000, height: 2000), column: 0), .zero)
    }

    func testAPicturesPixelsAreItsPixelsWhateverItsDpi() throws {
        // a bitmap of 200 × 100 pixels that says it is 72 dpi (so it calls itself 200 × 100 points)
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = NSSize(width: 200, height: 100)
        let image = NSImage(size: rep.size); image.addRepresentation(rep)
        XCTAssertEqual(HelpPicture.pixels(of: image), CGSize(width: 200, height: 100))
        rep.size = NSSize(width: 50, height: 25)   // 288 dpi
        XCTAssertEqual(HelpPicture.pixels(of: image), CGSize(width: 200, height: 100))
    }
}
