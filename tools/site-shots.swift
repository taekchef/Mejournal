import AppKit

/// Render the website with the real windows and fictional entries, entirely offscreen.
/// Compiled separately so the example data never needs to ship in the app.
@main
enum SiteShots {
    struct Sample: Decodable {
        let today, yesterday, notes, quarters: [String]
        let first, fourth, fifth, query: String
    }

    static func save(_ view: NSView, to url: URL, scale: CGFloat = 1.5) throws {
        view.layoutSubtreeIfNeeded()
        let size = view.bounds.size
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
            pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        Theme.paper.setFill()
        view.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: rep)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try rep.representation(using: .png, properties: [:])!.write(to: url)
    }

    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let language = CommandLine.arguments[1]
        precondition(LocalizedDate.language == language, "Wrong app language: " + LocalizedDate.language)
        let data = try Data(contentsOf: URL(fileURLWithPath: "tools/samples.json"))
        let sample = try JSONDecoder().decode([String: Sample].self, from: data)[language]!
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(root: root)
        let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 12))!
        let today = Clock.today(now: now)
        func write(_ date: Day, _ paragraphs: [String], notes: [Note] = []) throws {
            let body = paragraphs.map { "<p>" + $0 + "</p>" }.joined()
            try store.write(Entry(date: date.iso, body: body, notes: notes))
        }
        try write(today, sample.today)
        try write(today.adding(days: -1), sample.yesterday, notes: sample.notes.enumerated().map {
            Note(paragraph: $0.offset, text: $0.element, date: today.iso)
        })
        try write(today.adding(days: -2), [sample.fifth])
        try write(today.adding(days: -3), [sample.fourth])
        try write(today.adding(days: -6), [sample.first])
        for (i, text) in sample.quarters.enumerated() {
            try write(Day(year: 2026, month: i * 3 + 2, day: 15), [text])
        }

        let base = URL(fileURLWithPath: "docs/shots", isDirectory: true)
        let dir = language == "zh-Hans" ? base : base.appendingPathComponent(language)
        for dark in [false, true] {
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
            NSApp.appearance = appearance
            let sub = dark ? "dark/" : ""
            let letter = LetterWindow()
            letter.window.appearance = appearance
            try save(letter.window.contentView!, to: dir.appendingPathComponent(sub + "letter.png"), scale: 2)
            let prefs = SettingsWindow(picker: IconPicker(), publish: { _, _ in throw CancellationError() }, useToken: true)
            prefs.window.appearance = appearance
            prefs.select(.feedback)
            try save(prefs.window.contentView!, to: dir.appendingPathComponent(sub + "feedback.png"), scale: 2)

            let states = [("page", "today"), ("days", "hover"), ("notes", "card-hover"), ("format", "format"),
                          ("search", "search"), ("calendar", "calendar-preview"),
                          ("months", "months-preview"), ("years", "years-preview")]
            for narrow in [false, true] {
                for (name, state) in states where !narrow || state.hasSuffix("-preview") {
                    let journal = Journal(store: store, now: { now })
                    journal.window.appearance = appearance
                    journal.window.setContentSize(narrow ? NSSize(width: 520, height: 520) : NSSize(width: 920, height: 540))
                    Snapshot.enter(state, journal: journal, today: today, searchTerm: sample.query)
                    journal.window.contentView?.layoutSubtreeIfNeeded()
                    journal.page.layoutNow()
                    precondition(journal.sheet.overlaps().isEmpty && journal.sheet.strays().isEmpty, state)
                    if state.hasSuffix("-preview") { precondition(!journal.almanac.grid.preview.rows.isEmpty) }
                    if state == "search" { precondition(!journal.sheet.resultsList.rows.isEmpty) }
                    let path = (narrow ? "narrow/" : "") + sub + name + ".png"
                    try save(journal.page, to: dir.appendingPathComponent(path))
                }
            }
        }
        print("Rendered", language)
    }
}
