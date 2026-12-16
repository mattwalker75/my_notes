// An example library for development runs and screenshots (MYNOTES_SAMPLE=1 on a scratch MYNOTES_HOME).
import Foundation
import MyNotesCore

@MainActor
enum Sample {
    static func addIfEmpty(_ model: AppModel) {
        // (never into a notes folder that is not where it was)
        guard model.missingFolder == nil, model.library.all.filter({ $0.kind != .tab }).isEmpty else { return }
        let store = model.store
        do {
            let work = try model.library.tabs.first?.url ?? store.createTab(title: "My work")
            let workURL = try store.rename(work, to: "My work")
            let home = try store.createTab(title: "Home"); _ = try store.createTab(title: "Ideas"); _ = try store.createTab(title: "Bolt LLM")
            let p1 = try store.createDirectory(title: "project 1", in: workURL)
            let info = try store.createDirectory(title: "deployment information", in: p1)
            let note = try store.createNote(title: "How I do a deployment", in: info)
            let rollback = try store.readNote(try store.createNote(title: "Rollback steps", in: info)).id
            _ = try store.createNote(title: "Server list", in: p1)
            let p2 = try store.createDirectory(title: "project 2", in: workURL)
            for t in ["Kickoff", "Budget", "Risks"] { _ = try store.createNote(title: t, in: p2) }
            _ = try store.createDirectory(title: "Meeting notes", in: workURL)
            _ = try store.createNote(title: "Quick thoughts", in: workURL)
            let body = Doc(paras: [
                Para(runs: [Run("Every release goes out the same way. "), Run("Never skip the backup step", bold: true), Run(", even for a "), Run("small", italic: true),
                            Run(" change. The live status is on the "), Run("Deployment dashboard", link: "https://example.com/dashboard"), Run(".")]),
                Para(),
                Para(runs: [Run("Before you start", bold: true, size: 18)]),
                Para(kind: .check(true), runs: [Run("Tell the team in the release channel")]),
                Para(kind: .check(true), runs: [Run("Back up the database")]),
                Para(kind: .check(false), runs: [Run("Run the full test suite")]),
                Para(kind: .check(false), runs: [Run("Tag the release")]),
                Para(),
                Para(runs: [Run("Steps", bold: true, size: 18)]),
                Para(kind: .number, runs: [Run("Copy the build to the server")]),
                Para(kind: .number, indent: 1, runs: [Run("Check the free disk space first")]),
                Para(kind: .number, indent: 1, runs: [Run("Check that last night's backup is there")]),
                Para(kind: .number, runs: [Run("Restart the service and "), Run("watch the log", underline: true), Run(" for two minutes")]),
                Para(kind: .bullet, indent: 1, runs: [Run("the log is the first place a problem shows")]),
                Para(kind: .number, runs: [Run("Tell the team it is done")]),
                Para(runs: [Run("If something goes wrong, follow the "), Run("Rollback steps", link: Doc.noteLink(rollback)), Run(".")]),
                Para(),
                Para(indent: 1, runs: [Run("A paragraph that is tabbed over, in Georgia.", face: "Georgia")]),
                Para(kind: .rule),
                Para(kind: .table(NoteTable(widths: [170, 110, 220], heights: [], rows: [
                    [TableCell(paras: [Para(runs: [Run("Server", bold: true)])], background: "#E5E7EB"), TableCell(paras: [Para(runs: [Run("Status", bold: true)])], background: "#E5E7EB"),
                     TableCell(paras: [Para(runs: [Run("Notes", bold: true)])], background: "#E5E7EB")],
                    [TableCell(paras: [Para(runs: [Run("mac-mini")])]), TableCell(paras: [Para(runs: [Run("Running")])], background: "#D3F5DC"),
                     TableCell(paras: [Para(runs: [Run("Text in a cell wraps onto the next line when it is longer than the column is wide.")])])],
                    [TableCell(paras: [Para(runs: [Run("backup-disk")])]), TableCell(paras: [Para(runs: [Run("Check")])], background: "#FFF3B0"),
                     TableCell(paras: [Para(kind: .check(true), runs: [Run("Tested")]), Para(kind: .check(false), runs: [Run("Rotated")])])],
                ]))),
                Para(runs: [Run("Side by side", bold: true, size: 18)]),
                Para(kind: .columns(SideBySide(widths: [150, 210, 230], columns: [
                    [Para(runs: [Run("Left column: plain text, or a picture.")]), Para(kind: .check(true), runs: [Run("Done")]), Para(kind: .check(false), runs: [Run("To do")])],
                    [Para(kind: .table(NoteTable(widths: [95, 85], heights: [], rows: [
                        [TableCell(paras: [Para(runs: [Run("Server", bold: true)])], background: "#E5E7EB"), TableCell(paras: [Para(runs: [Run("Status", bold: true)])], background: "#E5E7EB")],
                        [TableCell(paras: [Para(runs: [Run("mac-mini")])]), TableCell(paras: [Para(runs: [Run("Running")])], background: "#D3F5DC")],
                    ])))],
                    [Para(runs: [Run("Right column: both servers are in the hall cupboard. The backup disk is swapped every Friday.")])],
                ]))),
                Para(align: .center, runs: [Run("A centred line", italic: true)]),
                Para(align: .right, runs: [Run("and one on the right")]),
            ])
            try store.saveNote(note, body: body.markup, showPictures: true, pictureWidth: 320, keepVersions: 5)
            try store.setTags(["deploy", "checklist"], of: note)
            try store.setTags(["deploy", "servers"], of: info.appendingPathComponent("Rollback_steps_note"))
            try store.setTags(["servers"], of: p1.appendingPathComponent("Server_list_note"))
            try store.setTags(["meetings", "money"], of: p2.appendingPathComponent("Budget_note"))
            try store.setTags(["meetings"], of: p2.appendingPathComponent("Kickoff_note"))
            // colour codes, and a few notes marked with them
            for (name, color) in [("Current work", "blue"), ("Waiting on someone", "orange"), ("Done", "green"), ("Urgent", "red")] {
                try store.addColorCode(ColorCode(name: name, color: color))
            }
            try store.setColorCode("Current work", of: note)
            try store.setColorCode("Waiting on someone", of: p1.appendingPathComponent("Server_list_note"))
            try store.setColorCode("Current work", of: p2.appendingPathComponent("Kickoff_note"))
            try store.setColorCode("Done", of: p2.appendingPathComponent("Budget_note"))
            try store.setColorCode("Urgent", of: workURL.appendingPathComponent("Quick_thoughts_note"))
            // headings, the highlighter and strikethrough (the list of headings is worth opening here), last in Home
            let garden = Doc(paras: [
                Para(runs: [Run("What to do in the garden this year. The "), Run("last frost", highlight: true), Run(" is usually in the middle of April, so nothing goes out before then.")]),
                Para(kind: .heading(1), runs: [Run("Spring")]),
                Para(runs: [Run("Start the seeds indoors in March, on the kitchen windowsill, and turn the trays every day.")]),
                Para(kind: .heading(2), runs: [Run("Seeds to buy")]),
                Para(kind: .bullet, runs: [Run("Tomatoes, two kinds")]),
                Para(kind: .bullet, runs: [Run("Basil and parsley")]),
                Para(kind: .bullet, runs: [Run("Courgettes", strike: true), Run(" (plenty left from last year)")]),
                Para(kind: .bullet, runs: [Run("Sweet peas for the fence")]),
                Para(kind: .heading(2), runs: [Run("Jobs")]),
                Para(kind: .check(true), runs: [Run("Clean the greenhouse glass")]),
                Para(kind: .check(false), runs: [Run("Mend the fence by the shed")]),
                Para(kind: .check(false), runs: [Run("Buy a new hose", strike: true), Run(" the old one only needed a new washer")]),
                Para(runs: [Run("Water in the "), Run("early morning", highlight: true), Run(", never in full sun.")]),
            ])
            try store.saveNote(try store.createNote(title: "Garden plans", in: home), body: garden.markup, showPictures: true, pictureWidth: 320, keepVersions: 5)
            model.reload()
            if let n = model.library.all.first(where: { $0.title == "How I do a deployment" }) { model.reveal(n.id) }
        } catch { model.problem = error.localizedDescription }
    }
}
