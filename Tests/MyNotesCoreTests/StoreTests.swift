import XCTest
@testable import MyNotesCore

final class StoreTests: XCTestCase {
    /// Matt's example: a tab "My work" › "project 1" › "deployment information" › the note "how I do a deployment".
    func testTheFoldersOnDiskMirrorTheWindow() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "My work")
        let p1 = try s.store.createDirectory(title: "project 1", in: tab)
        let info = try s.store.createDirectory(title: "deployment information", in: p1)
        let note = try s.store.createNote(title: "how I do a deployment", in: info)
        XCTAssertTrue(s.exists("My_work_tab/project_1/deployment_information/how_I_do_a_deployment_note/note.yaml"))
        XCTAssertTrue(s.exists("My_work_tab/project_1/deployment_information/how_I_do_a_deployment_note/attachments"))
        XCTAssertTrue(s.exists("My_work_tab/_tab.yaml")); XCTAssertTrue(s.exists("My_work_tab/project_1/_directory.yaml"))

        try s.store.saveNote(note, body: "Every release\n- [ ] back up", showPictures: true, pictureWidth: 200, keepVersions: 5)
        let text = s.read("My_work_tab/project_1/deployment_information/how_I_do_a_deployment_note/note.yaml")
        XCTAssertTrue(text.contains("title: \"how I do a deployment\"\n"), text)
        XCTAssertTrue(text.contains("body: |2-\n  Every release\n  - [ ] back up\n"), text)

        let lib = s.store.load()
        XCTAssertEqual(s.titles(lib.tabs), ["My work"])
        let n = try XCTUnwrap(lib.all.first { $0.kind == .note })
        XCTAssertEqual(lib.trail(to: n.id).map(\.title), ["My work", "project 1", "deployment information", "how I do a deployment"])
        XCTAssertEqual(n.text, "Every release\nback up")
        XCTAssertEqual(lib.tabs[0].noteCount, 1); XCTAssertEqual(lib.tabs[0].directoryCount, 2)
        XCTAssertEqual(lib.parent(of: n.id)?.title, "deployment information")
    }

    /// Found on the first real run: the store was made before its folder existed, the Mac then spelled the folder's
    /// path another way, and a renamed tab lost its "_tab" ending.
    func testAStoreMadeBeforeItsFolderExistsStillKnowsItsTabs() throws {
        let base = URL(fileURLWithPath: "/private/tmp/mynotes-late-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let store = NotesStore(root: base.appendingPathComponent("Notes"))
        try store.prepare()
        let tab = try store.createTab(title: "Notes")
        let loaded = try XCTUnwrap(store.load().tabs.first)
        let renamed = try store.rename(loaded.url, to: "My work")
        XCTAssertEqual(renamed.lastPathComponent, "My_work_tab")
        XCTAssertFalse(FileManager.default.fileExists(atPath: tab.path))
        let names = try FileManager.default.contentsOfDirectory(atPath: store.root.path).sorted()
        XCTAssertEqual(names, ["My_work_tab", "_my_notes.yaml"])
        let dir = try store.createDirectory(title: "d", in: renamed)
        XCTAssertNoThrow(try store.createNote(title: "n", in: store.load().tabs[0].children[0].url))
        XCTAssertThrowsError(try store.move(store.load().tabs[0].url, into: dir))
        XCTAssertEqual(store.load().tabs.map(\.title), ["My work"])
    }

    func testTabsMustHaveNamesOfTheirOwn() throws {
        let s = try Scratch()
        let work = try s.store.createTab(title: "My work"), home = try s.store.createTab(title: "Home")
        for same in ["My work", "  my WORK ", "MY WORK"] {
            XCTAssertThrowsError(try s.store.createTab(title: same)) {
                XCTAssertEqual($0 as? StoreError, .tabNameTaken("My work"))
                XCTAssertEqual($0.localizedDescription, "There is already a tab called “My work”. Each tab needs a name of its own.")
            }
            XCTAssertThrowsError(try s.store.rename(home, to: same)) { XCTAssertEqual($0 as? StoreError, .tabNameTaken("My work")) }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: s.root.path).sorted(), ["Home_tab", "My_work_tab", "_my_notes.yaml"], "nothing was made or renamed")
        XCTAssertEqual(s.titles(s.store.load().tabs), ["My work", "Home"])
        // a tab may keep its own name, or change only its capitals
        XCTAssertEqual(try s.store.rename(work, to: "My work").lastPathComponent, "My_work_tab")
        XCTAssertEqual(try s.store.rename(work, to: "MY WORK").lastPathComponent, "MY_WORK_tab")
        XCTAssertEqual(s.store.tabNamed("my work"), "MY WORK"); XCTAssertNil(s.store.tabNamed("Ideas"))
        // names that only look alike on disk are different names: "My_work" is not "My work"
        XCTAssertNoThrow(try s.store.createTab(title: "MY_WORK"))
        // a directory or a note may be called like a tab
        let d = try s.store.createDirectory(title: "Home", in: home)
        XCTAssertNoThrow(try s.store.createNote(title: "Home", in: d))
        // a restore as a copy still works: its tabs come in under other names
        let zip = s.base.appendingPathComponent("all.zip")
        try Backup.make(of: s.root, root: s.root, to: zip)
        _ = try Backup.restore(zip, into: s.root, mode: .copy(ending: "restore", into: nil))
        _ = try Backup.restore(zip, into: s.root, mode: .copy(ending: "restore", into: nil))
        let titles = s.titles(s.store.load().tabs)
        XCTAssertTrue(titles.contains("Home restore") && titles.contains("Home restore 2"), "\(titles)")
        XCTAssertEqual(Set(titles.map { $0.lowercased() }).count, titles.count)
    }

    func testSameTitlesGetDifferentFoldersAndKeepTheirExactTitles() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "T")
        try s.store.createNote(title: "My notes", in: tab)
        try s.store.createNote(title: "My_notes", in: tab)
        try s.store.createNote(title: "a/b: c?", in: tab)
        XCTAssertTrue(s.exists("T_tab/My_notes_note")); XCTAssertTrue(s.exists("T_tab/My_notes_2_note")); XCTAssertTrue(s.exists("T_tab/a_b_c?_note"))
        XCTAssertEqual(s.titles(s.store.load().tabs[0].children), ["My notes", "My_notes", "a/b: c?"])
    }

    func testIdsStayThroughRenameAndMoveAndOrderIsKept() throws {
        let s = try Scratch()
        let a = try s.store.createTab(title: "A"), b = try s.store.createTab(title: "B")
        let d = try s.store.createDirectory(title: "dir", in: a)
        let n1 = try s.store.createNote(title: "one", in: a)
        let n2 = try s.store.createNote(title: "two", in: a)
        var lib = s.store.load()
        let id1 = lib.tabs[0].children[1].id, dirID = lib.tabs[0].children[0].id
        XCTAssertEqual(s.titles(lib.tabs[0].children), ["dir", "one", "two"])

        // reorder inside one place: "two" before "dir"
        try s.store.move(n2, into: a, before: d.lastPathComponent)
        XCTAssertEqual(s.titles(s.store.load().tabs[0].children), ["two", "dir", "one"])

        // rename: the folder follows, the place in the order and the id stay
        let renamed = try s.store.rename(n1, to: "The first one")
        XCTAssertEqual(renamed.lastPathComponent, "The_first_one_note")
        lib = s.store.load()
        XCTAssertEqual(s.titles(lib.tabs[0].children), ["two", "dir", "The first one"])
        XCTAssertEqual(lib.tabs[0].children[2].id, id1)

        // into a directory, then the directory into the other tab
        let inDir = try s.store.move(renamed, into: d)
        XCTAssertEqual(inDir.path, d.appendingPathComponent("The_first_one_note").path)
        let moved = try s.store.move(d, into: b)
        lib = s.store.load()
        XCTAssertEqual(s.titles(lib.tabs[0].children), ["two"])
        XCTAssertEqual(s.titles(lib.tabs[1].children), ["dir"])
        XCTAssertEqual(lib.tabs[1].children[0].id, dirID)
        XCTAssertEqual(lib.tabs[1].children[0].children[0].id, id1)
        XCTAssertTrue(s.read("A_tab/_tab.yaml").contains("- \"two_note\""))
        XCTAssertFalse(s.read("A_tab/_tab.yaml").contains("dir"))

        // only the case changes
        let cased = try s.store.rename(moved, to: "DIR")
        XCTAssertEqual(cased.lastPathComponent, "DIR")
        XCTAssertEqual(s.store.load().tabs[1].children[0].id, dirID)

        // tabs reorder
        try s.store.moveTab(b, before: a.lastPathComponent)
        XCTAssertEqual(s.titles(s.store.load().tabs), ["B", "A"])
    }

    /// Directories, and notes, in one place need names of their own (Matt, Dec 7 2026). The same name in another tab
    /// or directory is fine, and a note and a directory may share a name.
    func testNamesMustBeDifferentWithinOnePlace() throws {
        let s = try Scratch()
        let a = try s.store.createTab(title: "A"), b = try s.store.createTab(title: "B")
        let plans = try s.store.createDirectory(title: "Plans", in: a)
        let note = try s.store.createNote(title: "Budget", in: a)
        // making
        for same in ["Plans", " plans ", "PLANS"] {
            XCTAssertThrowsError(try s.store.createDirectory(title: same, in: a)) {
                XCTAssertEqual($0 as? StoreError, .nameTaken(kind: .directory, title: "Plans", place: "A"))
                XCTAssertEqual($0.localizedDescription, "“A” already has a directory called “Plans”. Two directories in the same place can't have the same name.")
            }
        }
        XCTAssertThrowsError(try s.store.createNote(title: "budget", in: a)) {
            XCTAssertEqual($0.localizedDescription, "“A” already has a note called “Budget”. Two notes in the same place can't have the same name.")
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: a.path).sorted(), ["Budget_note", "Plans", "_tab.yaml"], "nothing was made")
        // fine: a note called like a directory, the same names in another tab, and inside the directory
        XCTAssertNoThrow(try s.store.createNote(title: "Plans", in: a))
        let plansB = try s.store.createDirectory(title: "Plans", in: b)
        let budgetB = try s.store.createNote(title: "Budget", in: b)
        XCTAssertNoThrow(try s.store.createDirectory(title: "Plans", in: plans)); XCTAssertNoThrow(try s.store.createNote(title: "Budget", in: plans))
        // renaming
        let other = try s.store.createDirectory(title: "Other", in: a)
        XCTAssertThrowsError(try s.store.rename(other, to: "plans")) { XCTAssertEqual($0 as? StoreError, .nameTaken(kind: .directory, title: "Plans", place: "A")) }
        XCTAssertTrue(s.exists("A_tab/Other"), "not renamed")
        XCTAssertEqual(try s.store.rename(plans, to: "PLANS").lastPathComponent, "PLANS", "its own name in other capitals is fine")
        let renamedPlans = a.appendingPathComponent("PLANS")
        let n2 = try s.store.createNote(title: "Second", in: a)
        XCTAssertThrowsError(try s.store.rename(n2, to: "Budget"))
        // moving: checked first, and nothing moves when the place already has that name
        XCTAssertThrowsError(try s.store.move(note, into: b)) {
            XCTAssertEqual($0 as? StoreError, .cannotMoveNameTaken(kind: .note, title: "Budget", place: "B"))
            XCTAssertEqual($0.localizedDescription, "It can't be moved there: “B” already has a note called “Budget”. Rename one of them first.")
        }
        XCTAssertThrowsError(try s.store.move(renamedPlans, into: b)) { XCTAssertEqual($0 as? StoreError, .cannotMoveNameTaken(kind: .directory, title: "Plans", place: "B")) }
        XCTAssertTrue(s.exists("A_tab/Budget_note")); XCTAssertTrue(s.exists("A_tab/PLANS")); XCTAssertEqual(s.store.load().tabs[1].children.count, 2)
        // a note may go where only a DIRECTORY has its name; reordering inside its own place is never blocked
        XCTAssertNoThrow(try s.store.move(note, into: plansB))
        XCTAssertNoThrow(try s.store.move(n2, into: a, before: "Other"))
        // after renaming one of them the move goes through
        _ = try s.store.rename(budgetB, to: "Budget 2026")
        let back = try s.store.move(plansB.appendingPathComponent("Budget_note"), into: b)
        XCTAssertEqual(back.lastPathComponent, "Budget_note")
        XCTAssertEqual(s.store.sibling(named: "budget", kind: .note, in: b)?.title, "Budget"); XCTAssertNil(s.store.sibling(named: "budget", kind: .directory, in: b))
        // a restore as a copy next to an earlier copy gets a name of its own
        let zip = s.base.appendingPathComponent("d.zip")
        try Backup.make(of: renamedPlans, root: s.root, to: zip)
        _ = try Backup.restore(zip, into: s.root, mode: .copy(ending: "restore", into: nil))
        _ = try Backup.restore(zip, into: s.root, mode: .copy(ending: "restore", into: nil))
        let titles = s.store.load().tabs[0].children.filter { $0.kind == .directory }.map(\.title)
        XCTAssertTrue(titles.contains("PLANS restore") && titles.contains("PLANS restore 2"), "\(titles)")
    }

    func testMovingRefusesNonsense() throws {
        let s = try Scratch()
        let a = try s.store.createTab(title: "A"), b = try s.store.createTab(title: "B")
        let n = try s.store.createNote(title: "same", in: a)
        let moved = try s.store.move(n, into: b)
        XCTAssertEqual(moved.lastPathComponent, "same_note")
        let d = try s.store.createDirectory(title: "d", in: a)
        let inner = try s.store.createDirectory(title: "inner", in: d)
        XCTAssertThrowsError(try s.store.move(d, into: inner)) { XCTAssertEqual($0 as? StoreError, .intoItself) }
        XCTAssertThrowsError(try s.store.move(d, into: d))
        XCTAssertThrowsError(try s.store.move(a, into: b))
        XCTAssertThrowsError(try s.store.move(d, into: moved))
        XCTAssertThrowsError(try s.store.createNote(title: "x", in: s.root))
        XCTAssertThrowsError(try s.store.createNote(title: "x", in: moved))
        XCTAssertThrowsError(try s.store.rename(d, to: "   "))
    }

    func testDeletingNeedsEmptyUnlessTheSwitchIsOn() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "A")
        let d = try s.store.createDirectory(title: "d", in: tab)
        let n = try s.store.createNote(title: "n", in: d)
        XCTAssertThrowsError(try s.store.delete(d, allowNonEmpty: false)) {
            XCTAssertEqual($0 as? StoreError, .notEmpty(title: "d", kind: .directory, notes: 1, directories: 0))
            XCTAssertEqual($0.localizedDescription, "The directory “d” still holds 1 note. Move or delete what is in it first.")
        }
        XCTAssertThrowsError(try s.store.delete(tab, allowNonEmpty: false)) {
            XCTAssertEqual($0.localizedDescription, "The tab “A” still holds 1 note and 1 directory. Move or delete what is in it first.")
        }
        XCTAssertTrue(s.exists("A_tab/d/n_note"))
        // a note is always deletable; it goes to the trash, not away
        try s.store.delete(n, allowNonEmpty: false)
        XCTAssertFalse(s.exists("A_tab/d/n_note"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: s.trashed.path).count, 1)
        try s.store.delete(d, allowNonEmpty: false)
        XCTAssertEqual(s.store.load().tabs[0].children.count, 0)
        // the switch
        let d2 = try s.store.createDirectory(title: "d2", in: tab)
        try s.store.createNote(title: "n2", in: d2)
        try s.store.delete(tab, allowNonEmpty: true)
        XCTAssertEqual(s.store.load().tabs.count, 0)
        XCTAssertThrowsError(try s.store.delete(s.root, allowNonEmpty: true))
    }

    func testSortByNameAndTagsAndColour() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "A")
        try s.store.createNote(title: "b note", in: tab); try s.store.createNote(title: "a note 10", in: tab); try s.store.createNote(title: "a note 9", in: tab)
        let d = try s.store.createDirectory(title: "z dir", in: tab)
        try s.store.sortByName(tab)
        XCTAssertEqual(s.titles(s.store.load().tabs[0].children), ["z dir", "a note 9", "a note 10", "b note"])
        try s.store.setTags(["x", "#y", "X"], of: d); try s.store.setTags(["t"], of: tab); try s.store.setColor("pink", ofTab: tab)
        let lib = s.store.load()
        XCTAssertEqual(lib.tabs[0].tags, ["t"]); XCTAssertEqual(lib.tabs[0].color, "pink"); XCTAssertEqual(lib.tabs[0].children[0].tags, ["x", "y"])
        XCTAssertEqual(try s.store.createTab(title: "B").lastPathComponent, "B_tab")
        XCTAssertEqual(s.store.load().tabs[1].color, "pink", "the second tab made gets the second colour")
    }

    func testFoldersMadeByHandAreTakenInAndCopiesGetTheirOwnId() throws {
        let s = try Scratch()
        let fm = FileManager.default
        try fm.createDirectory(at: s.root.appendingPathComponent("By_hand_tab/some_dir/A_note_note"), withIntermediateDirectories: true)
        try "body: |\n  hello there\n".write(to: s.root.appendingPathComponent("By_hand_tab/some_dir/A_note_note/note.yaml"), atomically: true, encoding: .utf8)
        try fm.createDirectory(at: s.root.appendingPathComponent(".hidden"), withIntermediateDirectories: true)
        try "stray".write(to: s.root.appendingPathComponent("stray.txt"), atomically: true, encoding: .utf8)
        var lib = s.store.load()
        XCTAssertEqual(s.titles(lib.tabs), ["By hand"])
        XCTAssertEqual(lib.trail(to: lib.all.last!.id).map(\.title), ["By hand", "some dir", "A note"])
        XCTAssertEqual(lib.all.last?.text, "hello there")
        let ids = lib.all.map(\.id)
        XCTAssertEqual(s.store.load().all.map(\.id), ids, "the ids were written down")
        // a folder copied in Finder carries the same id: the copy gets a new one
        try fm.copyItem(at: s.root.appendingPathComponent("By_hand_tab/some_dir"), to: s.root.appendingPathComponent("By_hand_tab/some_dir_copy"))
        lib = s.store.load()
        XCTAssertEqual(Set(lib.all.map(\.id)).count, lib.all.count)
        XCTAssertEqual(lib.all.count, 5)
    }
}

final class NoteTests: XCTestCase {
    func testSavingKeepsEarlierVersionsUpToTheNumberAsked() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "A")
        let n = try s.store.createNote(title: "n", in: tab)
        XCTAssertTrue(try s.store.saveNote(n, body: "v1", showPictures: false, pictureWidth: 320, keepVersions: 3))
        XCTAssertFalse(try s.store.saveNote(n, body: "v1", showPictures: false, pictureWidth: 320, keepVersions: 3), "nothing changed")
        XCTAssertEqual(s.store.versions(of: n).count, 0, "an empty note is not worth keeping as a version")
        // typing on in one sitting: one version only
        for i in 2...4 { s.clock += 60; try s.store.saveNote(n, body: "v\(i)", showPictures: false, pictureWidth: 320, keepVersions: 3) }
        XCTAssertEqual(s.store.versions(of: n).map { s.store.readVersion($0).body }, ["v1"])
        // later sittings
        for i in 5...8 { s.clock += 3600; try s.store.saveNote(n, body: "v\(i)", showPictures: false, pictureWidth: 320, keepVersions: 3) }
        XCTAssertEqual(s.store.versions(of: n).map { s.store.readVersion($0).body }, ["v7", "v6", "v5"])
        XCTAssertEqual(try s.store.readNote(n).body, "v8")
        // only the picture setting changes: saved, no new version
        s.clock += 3600
        XCTAssertTrue(try s.store.saveNote(n, body: "v8", showPictures: true, pictureWidth: 100, keepVersions: 3))
        XCTAssertEqual(s.store.versions(of: n).count, 3)
        XCTAssertEqual(try s.store.readNote(n).pictureWidth, 100)

        // restore: what the note says now is kept first, whatever the clock says
        let v6 = s.store.versions(of: n)[1]
        try s.store.restoreVersion(v6, of: n, keepVersions: 3)
        XCTAssertEqual(try s.store.readNote(n).body, "v6")
        XCTAssertEqual(s.store.versions(of: n).map { s.store.readVersion($0).body }, ["v8", "v7", "v6"])
        // fewer kept from now on
        s.store.pruneVersions(of: n, keep: 1)
        XCTAssertEqual(s.store.versions(of: n).map { s.store.readVersion($0).body }, ["v8"])
        s.clock += 3600
        try s.store.saveNote(n, body: "v9", showPictures: true, pictureWidth: 100, keepVersions: 0)
        XCTAssertEqual(s.store.versions(of: n).count, 0, "0 = keep none")
    }

    func testAttachedFilesComeAndGoWithTheirLinks() throws {
        let s = try Scratch()
        let tab = try s.store.createTab(title: "A")
        let n = try s.store.createNote(title: "n", in: tab)
        let src = s.base.appendingPathComponent("my diagram.png"); try Data([1, 2, 3]).write(to: src)
        let a = try s.store.attach(src, to: n), b = try s.store.attach(src, to: n)
        let c = try s.store.attach(Data([9]), named: "Pasted picture.png", to: n)
        XCTAssertEqual([a, b, c], ["my_diagram.png", "my_diagram_2.png", "Pasted_picture.png"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path), "the original stays where it was")
        let doc = Doc(paras: [Para(runs: [Run("see "), Run("diagram", link: Doc.attachmentLink(a)), Run("pic", link: Doc.attachmentLink(c))])])
        try s.store.saveNote(n, body: doc.markup, showPictures: false, pictureWidth: 320, keepVersions: 3)
        XCTAssertEqual(s.store.removeUnusedAttachments(of: n), ["my_diagram_2.png"])
        XCTAssertEqual(s.store.attachments(of: n), ["Pasted_picture.png", "my_diagram.png"])
        try s.store.removeAttachment(c, of: n)
        XCTAssertEqual(s.store.attachments(of: n), ["my_diagram.png"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: s.trashed.path).count, 2)
    }
}

final class SearchTests: XCTestCase {
    func testSearchLooksAtTitlesTagsAndTextEverywhere() throws {
        let s = try Scratch()
        let work = try s.store.createTab(title: "My work"), home = try s.store.createTab(title: "Home")
        let dir = try s.store.createDirectory(title: "Deployment information", in: work)
        try s.store.setTags(["ops"], of: dir)
        let n1 = try s.store.createNote(title: "How I do a deployment", in: dir)
        try s.store.saveNote(n1, body: "Every release goes out the same way.\n- [ ] **Back up** the dátabase first", showPictures: false, pictureWidth: 320, keepVersions: 0)
        try s.store.setTags(["checklist", "deploy"], of: n1)
        let n2 = try s.store.createNote(title: "Garden", in: home)
        try s.store.saveNote(n2, body: "Deployment of the new shed", showPictures: false, pictureWidth: 320, keepVersions: 0)
        let lib = s.store.load()

        let hits = Search.run("deployment", in: lib)
        XCTAssertEqual(hits.map(\.title), ["Deployment information", "How I do a deployment", "Garden"], "titles before text")
        XCTAssertEqual(hits[1].place, "My work › Deployment information")
        XCTAssertEqual(hits[2].snippet, "Deployment of the new shed")
        XCTAssertEqual(Search.run("DATABASE back", in: lib).map(\.title), ["How I do a deployment"], "every word, any case, accents ignored, styling ignored")
        XCTAssertEqual(Search.run("database", in: lib)[0].snippet, "Back up the dátabase first")
        XCTAssertEqual(Search.run("#check", in: lib).map(\.title), ["How I do a deployment"])
        XCTAssertEqual(Search.run("#check", in: lib)[0].tags, ["checklist"])
        XCTAssertEqual(Search.run("ops", in: lib).map(\.title), ["Deployment information"])
        XCTAssertEqual(Search.run("#deployment", in: lib).count, 0, "# looks only at tags")
        XCTAssertEqual(Search.run("   ", in: lib).count, 0)
        XCTAssertEqual(Search.run("garden shed", in: lib).map(\.title), ["Garden"])
        XCTAssertEqual(Search.run("home", in: lib).map(\.kind), [.tab])
    }
}

final class SettingsTests: XCTestCase {
    func testSettingsRoundTripAndForgiveOddFiles() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-settings-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let store = SettingsStore(home: home)
        XCTAssertEqual(store.load(), AppSettings())
        var s = AppSettings(); s.notesFolder = "/tmp/x"; s.versionsToKeep = 400; s.autoBackup = true; s.expanded = ["a"]; s.look = .dark
        try store.save(s)
        XCTAssertEqual(store.load(), s)
        try #"{"versionsToKeep": 99999, "look": "purple", "backupsToKeep": "many", "paperView": true, "standardSize": 500}"#.write(to: store.file, atomically: true, encoding: .utf8)
        let odd = store.load()
        XCTAssertEqual(odd.versionsToKeep, 1000); XCTAssertEqual(odd.look, .system); XCTAssertEqual(odd.backupsToKeep, 10); XCTAssertTrue(odd.paperView); XCTAssertEqual(odd.standardSize, 48)
        XCTAssertEqual(s.notesURL().path, "/tmp/x")
        XCTAssertTrue(Home.isTesting)
        XCTAssertFalse(Home.folder(environment: [:]).path.contains("Application Support"), "a test never gets the real folder")
        XCTAssertEqual(Home.folder(environment: ["MYNOTES_HOME": "/tmp/h"]).path, "/tmp/h")
    }

    func testTheFolderTreeKeepsItsWidthAndWhetherItIsClosed() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-settings-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let store = SettingsStore(home: home)
        XCTAssertEqual(AppSettings().foldersWidth, 260); XCTAssertFalse(AppSettings().foldersHidden, "open to begin with")
        var s = AppSettings(); s.foldersWidth = 333; s.foldersHidden = true
        try store.save(s)
        XCTAssertEqual(store.load().foldersWidth, 333); XCTAssertTrue(store.load().foldersHidden)
        // a settings file from before the grip, or with a width out of range, still loads sensibly
        try #"{"versionsToKeep": 20}"#.write(to: store.file, atomically: true, encoding: .utf8)
        XCTAssertEqual(store.load().foldersWidth, 260); XCTAssertFalse(store.load().foldersHidden)
        try #"{"foldersWidth": 5, "foldersHidden": "yes"}"#.write(to: store.file, atomically: true, encoding: .utf8)
        XCTAssertEqual(store.load().foldersWidth, 200); XCTAssertFalse(store.load().foldersHidden)
        try #"{"foldersWidth": 9000}"#.write(to: store.file, atomically: true, encoding: .utf8)
        XCTAssertEqual(store.load().foldersWidth, 600)
    }
}
