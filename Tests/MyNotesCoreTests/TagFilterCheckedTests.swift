// Tags and colour codes as a search option, checked (Dec 15 2026): cases found when the tags sheet was looked at.
import XCTest
@testable import MyNotesCore

final class TagFilterCheckedTests: XCTestCase {
    /// Several tags typed at once, the first nearly one there already: the box holds that tag and the ones after it.
    /// "Your tags" must show the tag it is like, not narrow to the last word in the box (which said "None of your
    /// tags is like that. Press Return to add it as a new tag." while Return meant Use “meetings”).
    func testWhileATagIsAskedAboutYourTagsShowTheOneItIsLike() {
        var p = TagPicker(tags: [], known: ["deploy", "meetings", "money"])
        let box = p.add("meeting, later")
        XCTAssertEqual(box, "meeting, later")
        XCTAssertEqual(p.question?.existing, "meetings")
        XCTAssertEqual(p.shown(for: box), ["meetings"], "the tag asked about narrows the list, so the one it is like shows")

        _ = p.useExisting(box)
        XCTAssertNil(p.question)
        XCTAssertEqual(p.tags, ["meetings", "later"])
        XCTAssertEqual(p.shown(for: "dep"), ["deploy"], "with no question, the last tag in the box narrows the list as before")
    }
}
