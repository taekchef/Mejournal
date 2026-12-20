import AppKit

/// `Mejournal --snapshot --state <name> --out <file>`: draws the page offscreen over a few sample
/// days and exits, so the interface can be checked without ever opening a window.
enum Snapshot {
    private struct Options {
        var state = "today"
        var out = "snapshot.png"
        var width: CGFloat = 920
        var height: CGFloat = 680
        var scale: CGFloat = 2
        var dark = false
        var now = Date()
    }

    static func run(_ arguments: [String]) -> Int32 {
        _ = NSApplication.shared
        var options = Options()
        func value(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        options.state = value("--state") ?? options.state
        options.out = value("--out") ?? options.out
        options.width = CGFloat(Double(value("--width") ?? "") ?? 920)
        options.height = CGFloat(Double(value("--height") ?? "") ?? 680)
        options.scale = CGFloat(Double(value("--scale") ?? "") ?? 2)
        options.dark = arguments.contains("--dark")
        options.now = value("--now").flatMap { ISO8601DateFormatter().date(from: $0) } ?? Date()

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mejournal-snapshot-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(root: root)
        let today = Clock.today(now: options.now)
        // A diary with nothing in it is the first thing anyone sees, so it has its own states.
        if !options.state.hasPrefix("first") { seed(store, today: today) }
        if options.state == "months-preview" || options.state == "years-preview" {
            let samples = [(2, 15, "门口那副春联，爸还是贴歪了。"), (5, 12, "妈妈寄来的枇杷，刚好装满一只碗。"),
                           (8, 16, "夜里停了电，整栋楼的人都在阳台上。"), (11, 14, "大衣口袋里摸到一张去年的电影票。")]
            for (month, number, line) in samples {
                let day = Day(year: today.year, month: month, day: number)
                if day < today && !store.days().contains(day) {
                    do { try write(store, day, "<p>" + line + "</p>") }
                    catch { print("seed failed: \(error)"); return 3 }
                }
            }
        }
        if arguments.contains("--debug") {
            print("today", today, "days on disk", store.days().count, "read", String(describing: try? store.read(today)).prefix(160))
        }

        let journal = Journal(store: store, now: { options.now })
        journal.onError = { print("error: \($0.localizedDescription)") }
        // Offscreen windows follow the system appearance; pictures should not depend on it.
        NSApp.appearance = NSAppearance(named: options.dark ? .darkAqua : .aqua)
        journal.window.appearance = NSApp.appearance
        journal.window.setContentSize(NSSize(width: options.width, height: options.height))
        enter(options.state, journal: journal, today: today)

        let view = journal.page
        view.layoutSubtreeIfNeeded()
        if arguments.contains("--onscreen") { return onscreen(journal, options: options) }
        journal.window.contentView?.layoutSubtreeIfNeeded()
        view.layoutNow()
        view.window?.displayIfNeeded()
        if arguments.contains("--debug") {
            print("mode", journal.sheet.mode, "page", view.frame, "sheet", journal.sheet.frame,
                  "date", journal.sheet.dayHeader.frame, "today", journal.sheet.todayButton.frame, "heading", journal.almanac.title.frame,
                  "editor", journal.editor.frame, "grid", journal.almanac.grid.frame, "search", journal.search.frame,
                  "preview", journal.almanac.grid.preview.frame, "excerpts", journal.almanac.grid.preview.rows.map(\.day),
                  "chars", journal.editor.string.count,
                  "rows", journal.sheet.resultsList.rows.count,
                  "notes", journal.page.notes.cards.map(\.frame), "highlights", journal.editor.noteHighlights)
            // Nothing may be laid over anything else, or pushed past an edge of the column. A list
            // of names here is a bug.
            print("overlaps", journal.sheet.overlaps(), "past an edge", journal.sheet.strays())
        }
        let width = view.bounds.width, height = view.bounds.height
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * options.scale), pixelsHigh: Int(height * options.scale),
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = NSSize(width: width, height: height)
        // Paint the window background first so the picture reads like the real window.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        Theme.paper.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return 3 }
        do {
            try png.write(to: URL(fileURLWithPath: options.out))
        } catch {
            print("could not write \(options.out): \(error)")
            return 3
        }
        return 0
    }

    /// `--onscreen`: the window as the system really composes it, title bar and all. It shows for a
    /// moment in a corner, never takes the keyboard, and captures itself (which needs no permission
    /// to record the screen).
    private static func onscreen(_ journal: Journal, options: Options) -> Int32 {
        NSApp.setActivationPolicy(.accessory)
        if let screen = NSScreen.main {
            journal.window.setFrameOrigin(NSPoint(x: screen.frame.maxX - options.width - 24, y: screen.frame.minY + 24))
        }
        journal.window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(journal.window.windowNumber),
                                                  [.boundsIgnoreFraming, .bestResolution]) else {
            print("could not capture the window")
            journal.window.orderOut(nil)
            return 3
        }
        journal.window.orderOut(nil)
        do {
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: options.out))
        } catch {
            print("could not write \(options.out): \(error)")
            return 3
        }
        return 0
    }

    // MARK: - Sample days

    private static func write(_ store: Store, _ day: Day, _ body: String, written: Day? = nil, notes: [Note] = []) throws {
        try store.write(Entry(date: day.iso, body: body, written: written?.iso, notes: notes))
    }

    private static func seed(_ store: Store, today: Day) {
        do {
            try write(store, today, "<p>早上被楼上的电钻吵醒，索性起来把攒了一周的碗洗了。阳光很好，晒到地板上的时候猫会跟着那块光斑挪位置，像在追一个很慢的球。</p><p><strong>下午</strong>去了一趟菜市场，买了<span data-ink=\"red\">三斤橘子</span>。老板说今年的橘子甜，确实甜。</p><p>晚上想写点东西，坐下来又不知道写什么。就这样吧。</p>")
            try write(store, today.adding(days: -1),
                      "<p>下班路上去了海边。风比想象里大，外套被吹得啪啪响，海边只有我一个傻子站了半个小时。</p><p>回来的地铁上想明白一件事：不是工作太多，是我一直把不重要的事排在前面。</p><p>睡前把明天的三件事写下来，只写三件。</p>",
                      notes: [
                        Note(paragraph: 0, text: "现在回头看，那半个小时是这一周里最安静的时候。", date: today.iso),
                        Note(paragraph: 1, text: "这句话后来贴在了工位上。", date: today.iso, start: 3, end: 23),
                      ])
            try write(store, today.adding(days: -2), "<p>没什么特别的一天。加班到九点，楼下的面馆还开着，要了一碗牛肉面，多放了醋。</p>")
            try write(store, today.adding(days: -3), "<p>补记：这天其实去了医院陪妈妈复查，结果都好。 forgot to write that night.</p>", written: today)
            try write(store, today.adding(days: -6), "<p>下了整天的雨。在家把《海边的房间》看完了，结局比预想的温柔。</p>")
            try write(store, today.adding(days: -9), "<p>跑步五公里，最后一公里差点放弃，靠一首很吵的歌撑过去。</p>")
            try write(store, today.adding(days: -13), "<p>和老板谈了调岗的事，比想象中顺利。晚上请自己吃了一顿烤肉。</p>")
            try write(store, today.adding(days: -17), "<p>给阳台的薄荷换了盆，根已经长满了旧盆。原来它一直在将就。</p>")
            try write(store, today.adding(days: -45), "<p>月初立的三个 flag，倒了两个。剩下一个是每天写日记。</p>")
            try write(store, today.adding(days: -46), "<p>去海边看日出，四点半起床，值得。</p>")
            try write(store, today.adding(days: -371), "<p>去年今天在搬家，纸箱堆到天花板。那时觉得永远不会再搬了。</p>")
            if let data = picture() {
                let path = try store.addImage(data, extension: "png", for: today.adding(days: -2))
                try write(store, today.adding(days: -2), "<p>没什么特别的一天。加班到九点，楼下的面馆还开着，要了一碗牛肉面，多放了醋。</p><p><img src=\"\(path)\"></p><p>面馆老板说，醋放多了会记不住味道。我不信。</p>")
            }
        } catch {
            print("seed failed: \(error)")
        }
    }

    /// A small picture so the page has something to show for pasted images.
    private static func picture() -> Data? {
        let size = NSSize(width: 360, height: 240)
        let image = NSImage(size: size)
        image.lockFocus()
        Theme.accent.setFill()
        NSRect(origin: .zero, size: size).fill()
        Theme.paper.setFill()
        NSBezierPath(ovalIn: NSRect(x: 110, y: 40, width: 140, height: 140)).fill()
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: - States

    static func enter(_ state: String, journal: Journal, today: Day, searchTerm: String = "海边") {
        let editor = journal.editor
        let selfShown = ["late", "notes", "note-hover", "card-hover", "compose", "image", "first-late"].contains(state)
        if !selfShown { journal.show(today) }
        /// The search box as it stands after words were typed into it.
        func look(for words: String) {
            journal.openSearch()
            journal.search.field.stringValue = words
            journal.refreshSearch()
            // Offscreen, focusing a field selects everything in it.
            (journal.search.field.currentEditor() as? NSTextView)?.setSelectedRange(NSRange(location: words.utf16.count, length: 0))
        }
        switch state {
        case "today", "first":
            break
        // The pointer resting on the date line, the only time the steps beside the date are seen.
        case "hover":
            journal.sheet.dayHeader.isResting = true
        case "today-note", "today-hover", "today-compose":
            let ns = editor.string as NSString
            if state == "today-hover" {
                if let row = editor.lineRect(forCharacterAt: ns.length - 1) {
                    journal.hovered(at: editor.convert(NSPoint(x: row.midX, y: row.midY), to: journal.page.document))
                }
            } else {
                editor.setSelectedRange(ns.range(of: "三斤橘子"))
                journal.selectionChanged()
                journal.startNote()
                if let composer = journal.page.notes.cards.last as? NoteComposer {
                    composer.value = "下次再去，记得问问是什么品种。"
                    if state == "today-note" { composer.onConfirm?() }
                }
            }
        case "format":
            editor.setSelectedRange(NSRange(location: 3, length: 9))
            journal.selectionChanged()
        case "late", "first-late":
            journal.show(today.adding(days: -5))
        case "notes", "note-hover", "card-hover", "compose":
            journal.show(today.adding(days: -1))
            if state == "card-hover" { journal.page.notes.cards.first?.isHovering = true }
            if state == "note-hover", let last = editor.lineRect(forCharacterAt: editor.string.utf16.count - 1) {
                let point = NSPoint(x: last.midX, y: last.midY)
                journal.hovered(at: editor.convert(point, to: journal.page.document))
            }
            if state == "compose" {
                editor.setSelectedRange(NSRange(location: (editor.string as NSString).range(of: "风比想象里大").location, length: 6))
                journal.selectionChanged()
                journal.startNote()
            }
        case "image":
            journal.show(today.adding(days: -2))
        case "calendar", "calendar-back", "calendar-preview", "months", "months-preview", "years", "years-preview", "first-calendar":
            if state == "calendar-back" { journal.show(today.adding(days: -46)) }
            journal.openCalendar()
            if state.hasPrefix("months") || state.hasPrefix("years") { journal.almanac.stepDown() }
            if state.hasPrefix("years") { journal.almanac.stepDown() }
            if state.hasSuffix("-preview") {
                journal.page.layoutNow()
                let grid = journal.almanac.grid
                let cell = journal.almanac.rect(journal.almanac.index(of: today), width: grid.bounds.width)
                let point = NSPoint(x: cell.midX, y: cell.midY)
                let event = NSEvent.mouseEvent(with: .mouseMoved, location: grid.convert(point, to: nil),
                                               modifierFlags: [], timestamp: 0, windowNumber: journal.window.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
                grid.mouseMoved(with: event)
                let deadline = Date().addingTimeInterval(2)
                while grid.preview.isPending && Date() < deadline {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                }
            }
        case "search", "hit":
            look(for: searchTerm)
            if state == "hit" { journal.step(1) }
            journal.scroll(toTop: true)
        // A date as it is typed, in a diary that has something and in one that has nothing.
        case "date1", "first-1":
            look(for: "1")
        case "date12":
            look(for: "12")
        case "date124", "first-124":
            look(for: "12月4日")
        case "none":
            look(for: "没写过的字")
        case "first-none":
            look(for: "橘子")
        default:
            print("unknown state \(state)")
        }
    }
}
