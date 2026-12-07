// swift-tools-version:5.10
// My Notes — notes kept as plain folders and readable YAML files: tabs, directories, notes with attached files.
// `swift build` builds the core and the app; BUILD_APP.sh wraps the app into "My Notes.app".
import PackageDescription

let package = Package(
    name: "MyNotes",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MyNotesCore", targets: ["MyNotesCore"]),
        .executable(name: "MyNotes", targets: ["MyNotes"]),
    ],
    targets: [
        // The notes folder on disk (tabs, directories, notes, attached files), the note file format, versions,
        // search, backup and restore, settings. No UI — testable on its own.
        .target(name: "MyNotesCore", path: "Sources/MyNotesCore"),
        // The SwiftUI / AppKit app (the window, the editor, previews, Settings). It drives the core.
        .executableTarget(name: "MyNotes", dependencies: ["MyNotesCore"], path: "Sources/MyNotes"),
        .testTarget(name: "MyNotesCoreTests", dependencies: ["MyNotesCore"], path: "Tests/MyNotesCoreTests"),
        .testTarget(name: "MyNotesTests", dependencies: ["MyNotes", "MyNotesCore"], path: "Tests/MyNotesTests"),
    ],
    swiftLanguageVersions: [.v5]
)
