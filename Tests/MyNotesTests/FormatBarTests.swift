// The formatting bar's width. The guide says that with the folders hidden the whole bar shows when the window is
// at its narrowest (900 points). The bar scrolls sideways when it does not fit, so nothing breaks when a control
// is added, but its last buttons then go out of sight: this test keeps the promise.
import XCTest
import AppKit
import SwiftUI
@testable import MyNotes
@testable import MyNotesCore

@MainActor
final class FormatBarTests: XCTestCase {
    private var base: URL?

    override func tearDown() async throws {
        if let base { try? FileManager.default.removeItem(at: base) }
    }

    private func makeModel() throws -> AppModel {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-bar-\(UUID().uuidString)")
        self.base = base
        let home = base.appendingPathComponent("Home")
        var s = AppSettings(); s.notesFolder = base.appendingPathComponent("Notes").path
        try SettingsStore(home: home).save(s)
        return AppModel(home: home)
    }

    /// How wide the bar's row of controls wants to be.
    private func width(of model: AppModel) -> CGFloat {
        let view = NSHostingView(rootView: FormatBar(host: model, editor: model.editor).items)
        view.layoutSubtreeIfNeeded()
        return view.fittingSize.width
    }

    func testTheWholeBarFitsTheNarrowestWindow() throws {
        let model = try makeModel()
        // the narrowest the window goes (MyNotesApp: minWidth 900), all of it the note's when the folders are hidden
        let narrowest: CGFloat = 900

        model.editor.showPictures = false
        let without = width(of: model)
        // the widest the bar gets: pictures shown, so their size slider is out
        model.editor.showPictures = true
        let with = width(of: model)

        XCTAssertGreaterThan(without, 600, "the row was measured (a width near nothing means the test measures nothing)")
        XCTAssertGreaterThan(with, without, "the slider for the pictures' size takes room when pictures are shown")
        XCTAssertLessThanOrEqual(with, narrowest, "the whole formatting bar shows in the narrowest window with the folders hidden; it is \(with) points wide")
    }
}
