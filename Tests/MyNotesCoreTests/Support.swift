import XCTest
@testable import MyNotesCore

/// A scratch notes folder that is removed after the test; "deleting" moves things into a trash folder beside it.
final class Scratch {
    let base: URL
    let root: URL
    let trashed: URL
    let store: NotesStore
    var clock = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("mynotes-test-\(UUID().uuidString)")
        root = base.appendingPathComponent("Notes"); trashed = base.appendingPathComponent("Trash")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trashed, withIntermediateDirectories: true)
        store = NotesStore(root: root)
        let t = trashed
        store.trash = { url in try FileManager.default.moveItem(at: url, to: t.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)) }
        store.now = { [unowned self] in self.clock }
    }
    deinit { try? FileManager.default.removeItem(at: base) }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) }
    func read(_ path: String) -> String { (try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)) ?? "" }
    func titles(_ nodes: [Node]) -> [String] { nodes.map(\.title) }
}
