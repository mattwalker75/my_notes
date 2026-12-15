// Tags and colour codes as a search option (Dec 15 2026): every note with one colour code or one tag, from every tab;
// the tags in use and how many have each; and the tags sheet that offers the tags there are already, so the same
// thing isn't tagged two ways ("car" and "cars").
import XCTest
@testable import MyNotesCore

final class TagFilterTests: XCTestCase {
    // MARK: - nearly the same

    func testTagsThatAreTheSameOnceAFinalSOrEsIsLeftOffAreNearlyTheSame() {
        XCTAssertTrue(Tags.near("car", "cars"))
        XCTAssertTrue(Tags.near("cars", "car"), "either way round")
        XCTAssertTrue(Tags.near("Box", "boxes"))
        XCTAssertTrue(Tags.near("boxes", "box"))
        XCTAssertTrue(Tags.near("deploy", "deploys"))
    }

    func testTagsThatDifferOnlyInCapitalsAccentsSpacesOrHyphensAreNearlyTheSame() {
        XCTAssertTrue(Tags.near("to-do", "todo"))
        XCTAssertTrue(Tags.near("todo", "To Do"))
        XCTAssertTrue(Tags.near("To Do", "to-do"))
        XCTAssertTrue(Tags.near("café", "cafe"))
        XCTAssertTrue(Tags.near("Cafés", "cafe"), "accents, capitals and a final s together")
        XCTAssertTrue(Tags.near("deploy", "deploy"), "the same tag counts as near too")
        // capitals and accents alone make no other tag at all; spaces and hyphens do (they are only near)
        XCTAssertTrue(Tags.same("café", "Cafe"))
        XCTAssertTrue(Tags.same("Deploy", "deploy"))
        XCTAssertFalse(Tags.same("to-do", "todo"))
        XCTAssertFalse(Tags.same("car", "cars"))
    }

    func testTagsThatOnlyLookAlikeAreNotNearlyTheSame() {
        XCTAssertFalse(Tags.near("cat", "car"))
        XCTAssertFalse(Tags.near("notes", "note taking"))
        XCTAssertFalse(Tags.near("car", "cart"))
        XCTAssertFalse(Tags.near("is", "i"), "a word is never cut down to less than two letters")
        XCTAssertFalse(Tags.near("", "s"))
    }

    // MARK: - tags in use

    func testTheTagsInUseAreCountedAndListedAlphabeticallyWithCapitalsAndAccentsIgnored() throws {
        let s = try Scratch()
        let work = try s.store.createTab(title: "My work"), home = try s.store.createTab(title: "Home")
        let dir = try s.store.createDirectory(title: "Garage", in: home)
        try s.store.setTags(["deploy", "Servers"], of: try s.store.createNote(title: "Deploying", in: work))
        try s.store.setTags(["Deploy", "café"], of: try s.store.createNote(title: "Rollback", in: work))
        try s.store.setTags(["car", "cafe"], of: try s.store.createNote(title: "Service", in: dir))
        try s.store.setTags(["garage"], of: dir)
        let lib = s.store.load()

        XCTAssertEqual(Tags.inUse(lib), [TagUse(tag: "café", count: 2), TagUse(tag: "car", count: 1), TagUse(tag: "deploy", count: 2),
                                         TagUse(tag: "garage", count: 1), TagUse(tag: "Servers", count: 1)],
                       "one tag however its capitals and accents are written, as the first item that has it writes it; a directory's tags too")
        XCTAssertEqual(Tags.inUse(lib, notesOnly: true).map(\.tag), ["café", "car", "deploy", "Servers"], "the search option counts notes only")
        XCTAssertEqual(Tags.inUse(Library(root: s.root)), [])
    }

    // MARK: - notes with one colour code or one tag

    /// Two tabs; the notes saved one hour after another, so the newest is clear.
    private func library(_ s: Scratch) throws -> Library {
        let work = try s.store.createTab(title: "My work"), home = try s.store.createTab(title: "Home")
        let p1 = try s.store.createDirectory(title: "project 1", in: work)
        try s.store.addColorCode(ColorCode(name: "Current work", color: "blue"))
        try s.store.addColorCode(ColorCode(name: "Done", color: "green"))
        func note(_ title: String, in place: URL, tags: [String], code: String?, text: String) throws {
            let url = try s.store.createNote(title: title, in: place)
            s.clock = s.clock.addingTimeInterval(3600)
            _ = try s.store.saveNote(url, body: text, showPictures: false, pictureWidth: 320, keepVersions: 5)
            try s.store.setTags(tags, of: url)
            try s.store.setColorCode(code, of: url)
        }
        try note("How I do a deployment", in: p1, tags: ["deploy", "checklist"], code: "Current work", text: "Back up the database first.")
        try note("Shopping", in: home, tags: ["Deploy"], code: "Current work", text: "Milk and bread.")
        try note("Server list", in: p1, tags: ["servers"], code: "Done", text: "The backup disk is in the cupboard.")
        try note("Old plan", in: work, tags: [], code: nil, text: "deploy on Fridays")
        return s.store.load()
    }

    func testEveryNoteWithOneColourCodeIsFoundFromEveryTabTheNewestFirst() throws {
        let s = try Scratch(); let lib = try library(s)
        let hits = Search.run("", filter: .colorCode("current WORK"), in: lib)
        XCTAssertEqual(hits.map(\.title), ["Shopping", "How I do a deployment"], "from both tabs, the most recently changed first; capitals ignored")
        XCTAssertEqual(hits.map(\.place), ["Home", "My work › project 1"])
        XCTAssertEqual(hits.first?.tags, ["Deploy"], "each shows all its tags")
        XCTAssertEqual(Search.run("", filter: .colorCode("Done"), in: lib).map(\.title), ["Server list"])
        XCTAssertEqual(Search.run("", filter: .colorCode("No such code"), in: lib), [])
        XCTAssertEqual(Search.colorCodeCounts(lib), ["current work": 2, "done": 1])
    }

    func testEveryNoteWithOneTagIsFoundFromEveryTabWithCapitalsIgnored() throws {
        let s = try Scratch(); let lib = try library(s)
        XCTAssertEqual(Search.run("", filter: .tag("deploy"), in: lib).map(\.title), ["Shopping", "How I do a deployment"],
                       "a note whose text says deploy but has no such tag is not among them")
        XCTAssertEqual(Search.run("", filter: .tag("servers"), in: lib).map(\.title), ["Server list"])
        XCTAssertEqual(SearchFilter.tag("Deploy").key, SearchFilter.tag("deploy").key)
        XCTAssertNotEqual(SearchFilter.tag("Done").key, SearchFilter.colorCode("Done").key)
    }

    func testWordsTypedNarrowTheNotesWithAColourCodeOrTag() throws {
        let s = try Scratch(); let lib = try library(s)
        let byText = Search.run("database", filter: .colorCode("Current work"), in: lib)
        XCTAssertEqual(byText.map(\.title), ["How I do a deployment"], "only those that also have the words")
        XCTAssertEqual(byText.first?.snippet, "Back up the database first.", "found by its text: the line the words are in shows")
        XCTAssertEqual(byText.first?.tags, ["deploy", "checklist"], "and all its tags")
        XCTAssertEqual(Search.run("backup", filter: .colorCode("Current work"), in: lib), [], "the word is only in a note marked Done")
        XCTAssertEqual(Search.run("shop", filter: .tag("deploy"), in: lib).map(\.title), ["Shopping"])
        XCTAssertEqual(Search.run("cupboard", filter: .tag("deploy"), in: lib), [], "the words are in a note without the tag")
        XCTAssertEqual(Search.run("   ", filter: .tag("deploy"), in: lib).count, 2, "spaces are no words")
    }

    func testSearchingForAHashTagStillLooksOnlyAtTags() throws {
        let s = try Scratch(); let lib = try library(s)
        XCTAssertEqual(Set(Search.run("#deploy", in: lib).map(\.title)), ["How I do a deployment", "Shopping"])
        XCTAssertEqual(Set(Search.run("deploy", in: lib).map(\.title)), ["How I do a deployment", "Shopping", "Old plan"])
    }

    // MARK: - the tags sheet

    func testATagTypedThatIsThereAlreadyIsUsedAsItIsWritten() {
        var p = TagPicker(tags: ["checklist"], known: ["Café", "car", "checklist", "deploy"])
        XCTAssertEqual(p.add("DEPLOY"), "")
        XCTAssertEqual(p.add("cafe"), "")
        XCTAssertEqual(p.tags, ["checklist", "deploy", "Café"], "capitals and accents ignored, the tag as it is already written")
        XCTAssertNil(p.question)
        XCTAssertEqual(p.add("Checklist"), "", "one the note has already: nothing changes")
        XCTAssertEqual(p.tags, ["checklist", "deploy", "Café"])
    }

    func testATagTypedThatIsNearlyOneThereAlreadyIsAskedAboutFirst() {
        var p = TagPicker(tags: [], known: ["car", "deploy"])
        XCTAssertEqual(p.add("#urgent, cars, boat"), "cars, boat", "what came before is added; the near one and what follows stay in the box")
        XCTAssertEqual(p.tags, ["urgent"])
        XCTAssertEqual(p.question, TagPicker.Question(typed: "cars", existing: "car"))

        // Use "car": the tag there already, then the rest
        var use = p
        XCTAssertEqual(use.useExisting("cars, boat"), "")
        XCTAssertEqual(use.tags, ["urgent", "car", "boat"])
        XCTAssertNil(use.question)

        // Add "cars" Anyway: as typed, then the rest
        var anyway = p
        XCTAssertEqual(anyway.addAnyway("cars, boat"), "")
        XCTAssertEqual(anyway.tags, ["urgent", "cars", "boat"])

        // the box changed by hand: the question goes
        var typed = p
        typed.typing("cars, boat")
        XCTAssertNotNil(typed.question, "the same words: still asked")
        typed.typing("cart")
        XCTAssertNil(typed.question)

        // a tag the note itself has counts too, and so do the ones added a moment ago
        var own = TagPicker(tags: ["To Do"], known: [])
        _ = own.add("todo")
        XCTAssertEqual(own.question?.existing, "To Do")
        var fresh = TagPicker(tags: [], known: [])
        XCTAssertEqual(fresh.add("box, boxes"), "boxes")
        XCTAssertEqual(fresh.question, TagPicker.Question(typed: "boxes", existing: "box"))
    }

    func testANewTagIsAddedAndTheTagsInUseCanBeChosenAndNarrowed() {
        var p = TagPicker(tags: ["deploy"], known: ["car", "cat", "deploy", "notes", "servers"])
        XCTAssertEqual(p.add("note taking, holiday"), "", "nothing like them: both are new")
        XCTAssertEqual(p.tags, ["deploy", "note taking", "holiday"])
        p.toggle("servers")
        XCTAssertTrue(p.has("Servers"))
        p.toggle("deploy")
        XCTAssertFalse(p.has("deploy"), "a click on one the note has takes it off")
        p.remove("HOLIDAY")
        XCTAssertEqual(p.tags, ["note taking", "servers"])

        XCTAssertEqual(p.shown(for: ""), ["car", "cat", "deploy", "notes", "servers"])
        XCTAssertEqual(p.shown(for: "CA"), ["car", "cat"], "the letters typed, capitals ignored")
        XCTAssertEqual(p.shown(for: "cars"), ["car"], "the tag about to be typed again shows itself")
        XCTAssertEqual(p.shown(for: "deploy, ser"), ["servers"], "the last tag in the box narrows")
        XCTAssertEqual(p.shown(for: "zebra"), [])
    }
}
