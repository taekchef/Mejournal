import AppKit

/// `Mejournal --selftest`: exercises the logic that has no screen, and exits.
enum SelfTest {
    private static var failures = 0
    private static var total = 0

    private static func check(_ condition: Bool, _ label: String) {
        total += 1
        if condition {
            print("  ok    \(label)")
        } else {
            failures += 1
            print("  FAIL  \(label)")
        }
    }

    static func run() -> Bool {
        _ = NSApplication.shared
        print("Mejournal self-test", LocalizedDate.language, LocalizedDate.locale.identifier)
        dates()
        richText()
        storage()
        search()
        calendarExcerpts()
        widgets()
        updates()
        feedback()
        page()
        if Bundle.main.bundleURL.pathExtension == "app" { appIcons() }
        print(failures == 0 ? "passed \(total) checks" : "FAILED \(failures) of \(total) checks")
        return failures == 0
    }

    private static func widgets() {
        print("widgets")
        let suite = "mejournal-widgets-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = WidgetPreferences(defaults: defaults)
        let original = prefs.colors
        check(prefs.entryStyle == .titlePage, "the diary opens on the title page layout")
        for style in WidgetEntryStyle.allCases {
            prefs.entryStyle = style
            let saved = WidgetPreferences(defaults: defaults)
            check(saved.entryStyle == style && saved.colors == original,
                  "\(style.rawValue) persists independently of widget colors")
        }
        for dark in [false, true] {
            let palette = original.palette(for: .today, dark: dark)
            check(palette.tint == 0x39725E && palette.circle == palette.accent &&
                  JournalWidget.allCases.allSatisfy { original.palette(for: $0, dark: dark) == palette },
                  "all three widgets share the same \(dark ? "dark" : "light") paper, ink and pine accent")
            let tints = WidgetColors.presets.map(\.rgb) + [0, 0xFFFFFF]
            check(tints.allSatisfy { tint in
                let style = WidgetPalette(tint: tint, dark: dark)
                let a = WidgetPalette.luminance(style.accent) + 0.05
                let b = WidgetPalette.luminance(style.paper) + 0.05
                return style.paper == palette.paper && max(a, b) / min(a, b) >= 4.5
            }, "accent changes preserve paper and text contrast")
        }
        prefs.set(0xBA5947, for: nil)
        prefs.set(WidgetColors.defaultAccent, for: nil)
        check(prefs.colors == original, "choosing pine for all matches the initial palette")
        prefs.set(0x486996, for: .today)
        prefs.set(WidgetColors.parse("#fEf4BB"), for: .month)
        prefs.set(0x865879, for: .entry)
        let saved = WidgetPreferences(defaults: defaults).colors
        check(saved[.today] == 0x486996 && saved[.month] == 0xFEF4BB && saved[.entry] == 0x865879,
              "three independent accents survive a relaunch")
        check(WidgetColors.parse("12xy00") == nil && WidgetColors.parse("#ABC") == nil &&
              saved.palette(for: .month, dark: false).numeral == 0, "reject invalid colors and use dark text on a pale circle")
        prefs.set(nil, for: .month)
        check(prefs.colors[.month] == WidgetColors.defaultAccent && prefs.colors[.today] == saved[.today] &&
              prefs.colors[.entry] == saved[.entry], "restoring one accent leaves both others intact")
        prefs.set(nil, for: nil)
        check(WidgetPreferences(defaults: defaults).colors == original, "reset all restores the shared palette on relaunch")

        let today = Day(year: 2026, month: 12, day: 21)
        let past = today.adding(days: -1)
        let anniversary = Day(year: 2025, month: 12, day: 21)
        let written: Set<Day> = [past, today, anniversary, today.adding(days: 1)]
        let metadata = WidgetSnapshot.make(today: today, written: written, colors: saved, entryEnabled: false) { _ in
            check(false, "no diary read without an installed entry widget")
            return nil
        }
        check(metadata.excerpt == nil && metadata.recorded == [past.iso, today.iso],
              "only recorded dates through today in this month go to the calendar")
        let quote = Note(paragraph: 1, text: "好安静。", date: today.iso, start: 2, end: 4)
        let entry = Entry(date: today.iso, body: "<p>第一段。</p><p>🌊<strong>海边</strong>。</p>", notes: [quote])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(root: root)
        try! store.write(entry)
        let snapshot = WidgetSnapshot.make(today: today, written: written, colors: saved,
                                           entryStyle: .vertical, entryEnabled: true, read: store.read)
        check(snapshot.excerpt == .init(date: today.iso, text: "第一段。") && snapshot.entryStyle == .vertical,
              "today's first paragraph takes precedence over past entries and anniversaries")
        let image = "<p><img src=\"2026-12-07/abc.jpg\"></p>"
        check(WidgetSnapshot.Excerpt(entry: Entry(date: today.iso, body: image, notes: [quote])) == nil &&
              WidgetSnapshot.Excerpt(entry: Entry(date: today.iso, body: image + "<p>🌊<b>海边</b>。</p>"))?.text == "🌊海边。",
              "notes and image paths never substitute for a paragraph of prose")
        let blank = WidgetSnapshot.make(today: today, written: written.subtracting([today]), colors: saved,
                                        entryEnabled: true) { _ in
            check(false, "an empty day never reads a different page")
            return nil
        }
        check(blank.entryEnabled && blank.excerpt == nil && blank.writingStatus(on: today) == tr("widget.unrecorded"),
              "an empty day shows the unwritten status even with yesterday and an anniversary")
        let tomorrow = today.adding(days: 1)
        let next = snapshot.forWidget(.entry, on: tomorrow)
        check(next.excerpt == nil && next.writingStatus(on: tomorrow) == tr("widget.unrecorded") &&
              snapshot.forWidget(.entry, on: today).excerpt == snapshot.excerpt &&
              snapshot.forWidget(.month, on: today).excerpt == nil,
              "the next timeline entry drops yesterday's prose even when the app is closed")
        let photo = WidgetSnapshot.make(today: today, written: written, colors: saved, entryEnabled: true) { _ in
            Entry(date: today.iso, body: image, notes: [quote])
        }
        check(photo.entryEnabled && photo.excerpt == nil && photo.writingStatus(on: today) == tr("widget.recorded"),
              "an image or note counts as recorded without exposing it")
        let file = root.appendingPathComponent("cache/timeline.json")
        try! snapshot.write(to: file)
        let cache = try! String(contentsOf: file, encoding: .utf8)
        check(!cache.contains(quote.text) && !cache.contains("note") && !cache.contains("海边"),
              "the cache contains no note data or annotated selection")
        check(WidgetSnapshot.read(from: file) == snapshot, "the sandbox snapshot round-trips")
        try! metadata.write(to: file)
        check(WidgetSnapshot.read(from: file) == metadata, "removing the diary widget clears the cached quote")
        let unreadable = WidgetSnapshot.make(today: today, written: written, colors: saved, entryEnabled: true) { _ in
            throw CocoaError(.fileReadCorruptFile)
        }
        check(unreadable.excerpt == nil && unreadable.recorded == metadata.recorded && unreadable.colors == saved,
              "an unreadable entry leaves date and color data available")
        let routes: [WidgetRoute] = [.today, .month, .entry(past), .entry(nil)]
        check(routes.allSatisfy { WidgetRoute(url: $0.url) == $0 } &&
              WidgetRoute(url: URL(string: "mejournal://entry/2026-02-30")!) == nil, "widget links preserve only valid dates")
    }

    private static func updates() {
        print("updates")
        let now = Date()
        func delay(_ seconds: TimeInterval?, failed: Bool = false, launch: Bool = false) -> TimeInterval {
            UpdateSchedule.delay(since: seconds.map { now.addingTimeInterval(-$0) },
                                 failed: failed, launching: launch, now: now)
        }
        check(delay(nil, launch: true) == 0 && delay(900, launch: true) == 0 && delay(300, launch: true) == 14100,
              "check on launch but coalesce successful checks less than 15 minutes apart")
        check(delay(3600) == 10800 && delay(14401) == 0 && delay(-60) == 0,
              "four-hour checks resume from the last attempt, including sleep and clock changes")
        check(delay(300, failed: true, launch: true) == 600 && delay(900, failed: true) == 0,
              "failed checks retry after 15 minutes, also across relaunches")
        let archive = Data("Mejournal".utf8)
        let next = UpdateManifest(version: "1.0.10", build: 14, size: archive.count,
                                  sha256: UpdateManifest.digest(archive))
        check(next.isNewer(than: "1.0.9", build: 13), "numeric release order crosses ten")
        check(!next.isNewer(than: "1.1.0", build: 13) && !next.isNewer(than: "1.0.10", build: 14)
              && !next.isNewer(than: "1.0.9", build: 15), "no rollback or reinstall of the current build")
        check((try? UpdateManifest.read(JSONEncoder().encode(next))) == nil, "unsigned updates are rejected")
        check((try? next.verify(archive)) != nil && (try? next.verify(Data("mejournal".utf8))) == nil
              && (try? next.verify(archive.dropLast())) == nil, "detect altered or truncated archives")

        var notice = next
        notice.notes = ["en": [ReleaseSection(title: "New features", items: ["Widgets"]),
                               ReleaseSection(title: "Improvements", items: []),
                               ReleaseSection(title: "Fixes", items: ["Calendar previews"])],
                        "zh-Hans": [ReleaseSection(title: "新功能", items: ["桌面小组件"])]]
        check(notice.sections(for: "zh-Hans").first?.text == "新功能\n• 桌面小组件" &&
              notice.sections(for: "fr").map(\.title) == ["New features", "Fixes"],
              "localized update sections keep their order, omit empty groups and fall back to English")
    }

    private static func feedback() {
        print("GitHub feedback")
        check(FeedbackIssue(subject: "标题", text: "  \n", topics: ["建议"]) == nil,
              "an empty feedback message cannot be sent")
        let automatic = FeedbackIssue(subject: "", text: "想改日历。\n从周日开始。", topics: [])
        check(automatic?.title == "想改日历。" && automatic?.body == "从周日开始。",
              "an optional title comes from the first sentence without duplicating it")
        let latin = FeedbackIssue(subject: "", text: "Issue in 1.0.9. More details.", topics: [])
        check(latin?.title == "Issue in 1.0.9." && latin?.body == "More details.",
              "a period followed by a space ends a title, version numbers stay intact")
        let issue = FeedbackIssue(subject: "  日历  ", text: "想改起始日。", topics: ["建议", "日历", "搜索"])!
        let payload = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(issue)) as? [String: String]
        check(payload == ["title": "日历", "body": "建议 · 日历 · 搜索\n\n想改起始日。"],
              "only title and body from the feedback form are posted")
        let response = Data(#"{"number":42}"#.utf8)
        let posted = try? GitHubIssues.receipt(status: 201, data: response)
        check(posted?.url.absoluteString == "https://github.com/taekchef/Mejournal/issues/42",
              "a created issue leads to the project issue page")
        check((try? GitHubIssues.receipt(status: 403, data: response)) == nil &&
              (try? GitHubIssues.receipt(status: 201, data: Data("{}".utf8))) == nil,
              "a rejected or incomplete response never confirms publication")
    }

    private static func appIcons() {
        print("app icons")
        let picker = IconPicker()
        var requests: [AppIcon] = []
        picker.request = { requests.append($0) }
        let pane = NSView(frame: NSRect(x: 0, y: 0, width: 442, height: 278))
        picker.populate(pane)
        let choices = pane.subviews.compactMap { $0 as? NSButton }
        func checked() -> [String] { choices.filter { $0.state == .on }.map(\.title) }
        check(Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") as? String == AppIcon.primary.rawValue
              && NSApp.dockTile.contentView == nil, "the Dock owns the primary icon at launch")
        check(choices.map(\.title) == AppIcon.allCases.map(\.title) && checked() == [AppIcon.primary.title],
              "the icon picker starts with just the default selected")
        let images = choices.compactMap { $0.image?.tiffRepresentation }
        check(Set(images).count == AppIcon.allCases.count, "all six system icons have distinct artwork")
        let alternate: AppIcon = AppIcon.primary == .me ? .mark : .me
        choices.first { $0.title == alternate.title }?.performClick(nil)
        check(requests == [alternate] && checked() == [AppIcon.primary.title],
              "choosing an alternate requests a restart without changing the current icon")
        choices.first { $0.title == AppIcon.primary.title }?.performClick(nil)
        check(requests == [alternate] && NSApp.dockTile.contentView == nil, "the current icon needs no restart or override")
        picker.preparing = true
        check(choices.allSatisfy { !$0.isEnabled }, "a second switch cannot start while preparing")
        picker.preparing = false
        check(choices.allSatisfy { $0.isEnabled }, "the picker is restored after a cancelled switch")

    }

    private static func dates() {
        print("dates")
        check(Day(iso: "2026-12-07") == Day(year: 2026, month: 12, day: 7), "parses a real date")
        check(Day(iso: "2026-02-30") == nil, "rejects 2月30日")
        check(Day(iso: "2026-13-01") == nil, "rejects month 13")
        check(Day(iso: "2026-1-7") == nil, "rejects an unpadded date")
        check(Day(year: 2026, month: 12, day: 7).weekday == 2, "2026-12-07 is a Monday")
        check(Day(year: 2026, month: 12, day: 6).column == (8 - Calendar.current.firstWeekday) % 7,
              "Sunday follows the local start of the week")
        let monday = Day(year: 2026, month: 12, day: 7)
        check(monday.title.contains("2026") && monday.iso == "2026-12-07", "date presentation keeps the file key intact")
        if LocalizedDate.language == "zh-Hans" {
            check(monday.title == "2026年12月7日 星期一", "Chinese heading keeps its familiar wording")
        }
        check(Day.days(inMonthOf: 2028, month: 2) == 29, "2028 has a leap February")
        check(Day(year: 2026, month: 12, day: 31).adding(days: 1) == Day(year: 2027, month: 1, day: 1), "rolls over the year")
        check(Day(year: 2026, month: 3, day: 1).adding(days: -1) == Day(year: 2026, month: 2, day: 28), "rolls back the month")
        check(Day(year: 2026, month: 12, day: 31).distance(to: Day(year: 2027, month: 1, day: 2)) == 2, "counts days apart")
        check(Month(year: 2026, ordinal: 12).leadingGaps == (10 - Calendar.current.firstWeekday) % 7, "December 2026 starts on Tuesday")
        check(Month(year: 2026, ordinal: 11).adding(months: 1) == Month(year: 2026, ordinal: 12), "adds a month")
        check(Month(year: 2026, ordinal: 12).adding(months: 1) == Month(year: 2027, ordinal: 1), "adds a month into a new year")
        check(Month(year: 2026, ordinal: 1).adding(months: -1) == Month(year: 2025, ordinal: 12), "subtracts a month into the old year")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        func at(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: hour, minute: minute))!
        }
        check(Clock.today(now: at(3, 59), calendar: calendar) == Day(year: 2026, month: 12, day: 6), "3:59 still belongs to the day before")
        check(Clock.today(now: at(4, 0), calendar: calendar) == Day(year: 2026, month: 12, day: 7), "4:00 turns the page")
        check(Clock.today(now: at(23, 59), calendar: calendar) == Day(year: 2026, month: 12, day: 7), "23:59 is the same day")
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = calendar.timeZone
        check(Clock.today(now: at(4, 0), calendar: buddhist).iso == "2026-12-07" &&
              Clock.localDate(at(0, 30), calendar: buddhist).iso == "2026-12-07",
              "entry keys stay Gregorian in the local time zone, including when the system uses the Buddhist calendar")
        let next = Clock.nextRollover(after: at(15, 0), calendar: calendar)
        check(calendar.dateComponents([.hour, .minute, .day], from: next) == DateComponents(day: 8, hour: 4, minute: 0), "next rollover is tomorrow at 4:00")
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        for day in [Day(year: 2026, month: 3, day: 8), Day(year: 2026, month: 11, day: 1)] {
            let four = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 4))!
            check(Clock.today(now: four.addingTimeInterval(-1), calendar: calendar) == day.adding(days: -1) &&
                  Clock.today(now: four, calendar: calendar) == day,
                  "the diary and widgets turn at local 4:00 on \(day) despite the clock change")
        }
    }

    private static func richText() {
        print("rich text")
        let image = { (src: String) -> ImageCell? in
            let cell = ImageCell(imageCell: NSImage(size: NSSize(width: 10, height: 10)))
            cell.displaySize = NSSize(width: 10, height: 10)
            cell.imagePath = src
            return cell
        }
        let picture = image("landscape.png")!
        picture.displaySize = NSSize(width: 540, height: 360)
        let column = NSTextContainer(size: NSSize(width: 240, height: 600))
        picture.column = column
        let reduced = picture.cellSize()
        column.size.width = 572
        check(reduced == NSSize(width: 240, height: 160) && picture.cellSize() == picture.displaySize,
              "photos fit the current line proportionally and recover their size when the margin closes")
        let cases = [
            "",
            "<p><br></p>",
            "<p>今天去了海边。</p>",
            "<p>第一段</p><p><br></p><p>第三段</p>",
            "<p><strong>加粗</strong>、<em>斜体</em>、<u>下划线</u>、<s>删除线</s>、<span data-ink=\"red\">丹红</span></p>",
            "<p><strong><span data-ink=\"red\">红且粗</span></strong>后续</p>",
            "<p>一行<br>另一行</p><p>新段</p>",
            "<p>a &amp; b &lt; c</p>",
            "<p><img src=\"2026-12-07/abc.jpg\"></p>",
            "<p>上图</p><p><img src=\"2026-12-07/abc.jpg\"></p><p>下图</p>",
            "<p>a<br><br>b</p>",
            "<p><br></p><p><br></p>",
            "<p>a<br><br><img src=\"x/y.png\"><br>b</p>",
        ]
        // Shapes from elsewhere that must settle into a stable canonical form on the first pass.
        let settled = [
            "<p></p>": "<p><br></p>",
            "<p>a<br></p>": "<p>a</p>",
            "<p>一行尾<br></p><p>两行</p>": "<p>一行尾</p><p>两行</p>",
            "<p>a<br><br></p>": "<p>a<br><br></p>",
            "<p><br><br></p>": "<p><br><br></p>",
            "<br>a": "<p><br>a</p>",
            "裸文字": "<p>裸文字</p>",
            "<p><span data-ink=\"red\"><span>里</span>外</span>后</p>": "<p><span data-ink=\"red\">里外</span>后</p>",
            "<p><span data-ink=\"red\"><strong>红且粗</strong></span>恢复</p>": "<p><strong><span data-ink=\"red\">红且粗</span></strong>恢复</p>",
            "<p>a<img src=\"x/y.png\">b</p>": "<p>a<br><img src=\"x/y.png\"><br>b</p>",
            "<p>a<br><br></p><p><br></p>": "<p>a<br><br></p><p><br></p>",
        ]
        for html in cases {
            let attributed = RichText.attributed(html, image: image)
            let back = RichText.html(of: attributed).html
            let expected = html.isEmpty ? "<p><br></p>" : html
            check(back == expected, "round trip \(html)" + (back == expected ? "" : "  got \(back)"))
            check(RichText.plainText(html) == attributed.string, "plain text keeps the page's offsets \(html)")
            let again = RichText.html(of: RichText.attributed(back, image: image)).html
            check(again == back, "reading the file it wrote changes nothing \(html)")
        }
        for (foreign, canonical) in settled {
            let back = RichText.html(of: RichText.attributed(foreign, image: image)).html
            check(back == canonical, "\(foreign) settles to \(canonical)" + (back == canonical ? "" : "  got \(back)"))
        }
        check(RichText.isEmpty(""), "empty html is empty")
        check(RichText.isEmpty("<p><br></p>"), "a blank paragraph is empty")
        check(RichText.isEmpty("<p>  \n </p>"), "whitespace is empty")
        check(!RichText.isEmpty("<p>字</p>"), "text is not empty")
        check(!RichText.isEmpty("<p><img src=\"a/b.png\"></p>"), "an image is not empty")

        let messy = RichText.attributed("<div>甲<script>alert(1)</script>乙</div>\n<P>丙 &lt; 丁&gt;</P><!-- 注释 --><p>戊<span style=\"color:red\" data-ink=\"red\">己</span></p>", image: image)
        check(messy.string == "甲乙\n丙 < 丁>\n戊己", "ignores noise, keeps words, decodes entities: \(Array(messy.string.unicodeScalars))")
        let canonical = RichText.html(of: messy).html
        check(canonical == "<p>甲乙</p><p>丙 &lt; 丁&gt;</p><p>戊<span data-ink=\"red\">己</span></p>", "rewrites messy html in canonical form  got \(canonical)")

        let styled = RichText.attributed("<p><strong><em><u><s><span data-ink=\"red\">全</span></s></u></em></strong>半</p>", image: image)
        let run = styled.attributes(at: 0, effectiveRange: nil)
        check(InlineStyle(run) == InlineStyle(bold: true, italic: true, underline: true, strike: true, red: true), "reads every inline style back from attributes")
        check(InlineStyle(styled.attributes(at: 1, effectiveRange: nil)) == InlineStyle(), "the run after it is plain  got \(InlineStyle(styled.attributes(at: 1, effectiveRange: nil)))")
        check(((run[.font] as? NSFont).map { $0.matrix[2] } ?? 0) > 0.1, "italic is slanted")
    }

    private static func storage() {
        print("storage")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mejournal-selftest-\(UUID().uuidString)")
        let store = Store(root: root)
        let today = Day(year: 2026, month: 12, day: 7)
        let other = Day(year: 2026, month: 12, day: 5)

        check((try? store.read(today)) == nil, "a day that was never written reads as empty")
        check(store.days().isEmpty, "nothing on disk yet")

        let path = try! store.addImage(Data([1, 2, 3]), extension: "png", for: today)
        check(path.hasPrefix("2026-12-07/") && path.hasSuffix(".png"), "images live under their day")
        check(FileManager.default.fileExists(atPath: store.imageURL(for: path).path), "image file exists")
        check(!FileManager.default.fileExists(atPath: store.imageURL(for: "../../etc/passwd").path), "image paths cannot escape the folder")

        let entry = Entry(date: today.iso,
                          body: "<p>写了</p><p><img src=\"\(path)\"></p>",
                          notes: [Note(paragraph: 0, text: "回头看", date: other.iso, start: 0, end: 2)])
        try! store.write(entry)
        let read = try! store.read(today)
        check(read == entry, "entry survives the file")
        check(read?.written == nil, "a normal entry records no 补记 date")
        let text = try! String(contentsOf: root.appendingPathComponent("entries/2026-12-07.json"), encoding: .utf8)
        check(text.hasPrefix("{\n  \"date\": \"2026-12-07\""), "file is readable, one field per line")

        var late = Entry(date: other.iso, body: "<p>补的</p>")
        late.written = today.iso
        try! store.write(late)
        check(try! store.read(other) == late, "补记 keeps the day it was written")
        late.written = other.iso
        try! store.write(late)
        check(try! store.read(other)?.written == nil, "written == date is not a 补记")
        check(store.days() == [other, today], "days come back oldest first")

        try! store.remove(today)
        check((try? store.read(today)) == nil, "removed day reads as empty")
        check(!FileManager.default.fileExists(atPath: store.imageFolder(for: today).path), "removing a day removes its images")
        check(store.days() == [other], "only the remaining day is listed")

        try! FileManager.default.removeItem(at: root)
    }

    private static func search() {
        print("search")
        let today = Day(year: 2026, month: 12, day: 7)
        func named(_ words: String) -> [DateQuery] { DateQuery.parse(words, today: today) }
        func days(_ words: String, written: Set<Day> = []) -> [Day] {
            named(words).flatMap { $0.days(today: today, written: written) }
        }

        check(named("YESTERDAY") == [.day(today.adding(days: -1))] && named(tr("qYesterday")) == named("昨天"),
              "relative dates in the active language, English and Chinese agree")
        check(named("Monday") == [.weekday(2)] && named(today.weekdayName) == [.weekday(2)], "localized weekdays")
        check(named("Dec 7") == [.date(month: 12, day: 7)] && named("30 February").isEmpty, "named months validate days")
        check(named(LocalizedDate.shortMonths[11]) == [.month(Month(year: 2026, ordinal: 12))],
              "the month displayed in the grid is searchable")
        let monthName = LocalizedDate.full.monthSymbols[11]
        check(named("7 " + monthName) == [.date(month: 12, day: 7)], "the full localized month name accepts a day")
        check(named(tr("qLastMonth")) == [.month(Month(year: 2026, ordinal: 11))], "local relative month")
        check(named("12月7日") == [.date(month: 12, day: 7)], "12月7日")
        check(named("12-7") == [.date(month: 12, day: 7)], "12-7")
        check(named("12/07") == [.date(month: 12, day: 7)], "12/07")
        check(named(" 12.7 ") == [.date(month: 12, day: 7)], "12.7, with room around it")
        check(named("2026-12-07") == [.day(today)], "2026-12-07")
        check(named("2026年12月7日") == [.day(today)], "2026年12月7日")
        check(named("20261207") == [.day(today)], "20261207")
        check(named("2月30日") == [], "an impossible date is only words")
        check(named("星期一") == [.weekday(2)], "星期一")
        check(named("礼拜天") == [.weekday(1)], "礼拜天")
        check(named("昨天") == [.day(today.adding(days: -1))], "昨天")
        check(named("上个月") == [.month(Month(year: 2026, ordinal: 11))], "上个月")

        // A date is named while it is being typed.
        check(named("1") == [.month(Month(year: 2026, ordinal: 1)), .dayNumber(1)], "“1” already names January and the 1st")
        check(named("12") == [.month(Month(year: 2026, ordinal: 12)), .dayNumber(12)], "“12” names December and the 12th")
        check(named("124") == [.date(month: 1, day: 24), .date(month: 12, day: 4)], "“124” reads as 12月4日 or 1月24日")
        check(named("2025") == [.year(2025)], "“2025” names a year")
        check(named("2026年11") == [.month(Month(year: 2026, ordinal: 11))], "“2026年11” names November 2026")
        check(named("0") == [] && named("13") == [.dayNumber(13)], "“0” names nothing; “13” is only a day of the month")
        check(named("橘子") == [] && named("12月橘子") == [], "words name no date")

        func day(_ month: Int, _ number: Int, year: Int = 2026) -> Day { Day(year: year, month: month, day: number) }
        check(days("1") == [day(12, 1)], "the 1st means the nearest one")
        check(days("12") == [day(11, 12)], "a day that has gone by this month means last month's")
        check(days("12月25日") == [day(12, 25, year: 2025)], "a day still to come means the last one that went by")
        check(days("2026-12-08") == [day(12, 8)], "a full date is that day, come or not")
        let written: Set<Day> = [day(11, 1), day(6, 1), day(12, 1, year: 2025), day(11, 28)]
        check(days("1", written: written) == [day(12, 1), day(11, 1), day(6, 1), day(12, 1, year: 2025)],
              "earlier 1sts come only when something was written on them  got \(days("1", written: written))")
        check(days("12月1日", written: written) == [day(12, 1), day(12, 1, year: 2025)], "the same date in an earlier year comes when it was written")
        check(days("星期六", written: written) == [day(11, 28)], "a weekday means the days written on it")

        let older = Document(day: day(12, 5), entry: Entry(date: "2026-12-05", body: "<p>去了海边，Wind 很大。</p>"), text: "去了海边，Wind 很大。" as NSString)
        let newer = Document(day: today, entry: Entry(date: "2026-12-07", body: "<p>今天很累。</p><p>还是很累。</p>"), text: "今天很累。\n还是很累。" as NSString)
        let documents = [newer, older]

        check(Search.matches(for: "累", in: documents).map(\.day) == [newer.day], "words match the entry that has them")
        check(Search.matches(for: "累", in: documents).first?.ranges.map(\.location) == [3, 9], "every hit is found at its offset")
        check(Search.matches(for: "wind", in: documents).count == 1, "latin words ignore case")
        check(Search.matches(for: "   ", in: documents).isEmpty, "a blank query matches nothing")
        check(Search.matches(for: "没有的话", in: documents).isEmpty, "unknown words match nothing")

        let (excerpt, place) = Search.excerpt(of: newer, hit: NSRange(location: 9, length: 1))
        check(excerpt == "今天很累。 还是很累。" && place == NSRange(location: 9, length: 1), "an excerpt flattens the entry and keeps the hit's place")
        let (opening, none) = Search.excerpt(of: older, hit: nil)
        check(opening == "去了海边，Wind 很大。" && none == nil, "with no hit the excerpt is the opening of the entry")
    }

    private static func calendarExcerpts() {
        print("calendar excerpts")
        let book = Almanac()
        func day(_ month: Int, _ date: Int) -> Day { Day(year: 2026, month: month, day: date) }
        book.today = day(12, 17)
        book.open(on: book.today, level: .months)
        book.written = Set([4, 8, 11, 14, 15, 16, 17, 18].map { day(12, $0) })
        let december = book.selection(at: 11)
        check(december?.count == 7 && december?.days == [day(12, 4), day(12, 11), day(12, 17)],
              "monthly samples use calendar distance, keep the first and last entry and exclude the future")
        check(book.selection(at: 0) == nil, "an empty month has no excerpt")
        book.written.formUnion([day(2, 14), day(2, 16), day(5, 12), day(8, 16), day(11, 14)])
        check(book.selection(at: 1)?.days == [day(2, 14), day(2, 16)], "a quiet month uses each entry only once")
        book.stepDown()
        let year = book.selection(at: 6)
        check(year?.count == 12 && year?.days == [day(2, 14), day(5, 12), day(8, 16), day(11, 14)],
              "one entry per quarter nearest its midpoint, breaking ties in chronological order")
        check(book.selection(at: 5) == nil && book.selection(at: 7) == nil, "empty and future years stay quiet")
        book.written = [day(8, 16)]
        check(book.selection(at: 6)?.days == [day(8, 16)], "empty quarters leave no placeholder")

        let sentence = "她说：“风小了！”"
        let entry = Entry(date: book.today.iso, body: "<p>  </p><p><strong>\(sentence)</strong>沿河走。</p><p>第二段</p>")
        check(CalendarPreview.excerpt(entry) == sentence + "沿河走。\n第二段" &&
              CalendarPreview.excerpt(entry, singleDay: false) == sentence,
              "days keep subsequent paragraphs, month and year samples still stop after the first sentence")
        let diary = ["动物井感觉不错", "沿着墙往下走，", "又回到最初的水潭。", "今天就玩到这儿。"]
        let body = diary.map { "<p>\($0)</p>" }.joined(separator: "<p>  </p>")
        let excerpt = CalendarPreview.excerpt(Entry(date: book.today.iso, body: body)) ?? ""
        check(CalendarPreview.wrap(excerpt, width: 348, limit: 7) == diary &&
              CalendarPreview.wrap(excerpt, width: 348, limit: 2) == [diary[0], diary[1] + "…"],
              "preserve short paragraphs and mark an omitted ending even at a paragraph boundary")
        let many = CalendarPreview.wrap("开头。\n" + String(repeating: "还有很多字", count: 50), width: 348, limit: 6)
        check(many.count == 6 && many.first == "开头。" && many.last?.hasSuffix("…") == true,
              "a short first sentence leaves room for the rest of a long day")
        check(CalendarPreview.firstSentence("We walked 3.5 km. It rained.") == "We walked 3.5 km.",
              "a decimal point is not a sentence ending")
        check(CalendarPreview.excerpt(Entry(date: book.today.iso, body: "<p><img src=\"a.png\"></p>")) == tr("picture") &&
              CalendarPreview.excerpt(Entry(date: book.today.iso, notes: [Note(paragraph: 0, text: "待看", date: book.today.iso)])) == tr("note") + " · 待看",
              "image-only and note-only days have a readable excerpt")
        let short = "下了整天的雨。"
        check(CalendarPreview.wrap(short, width: 358, limit: 2) == [short], "a short sentence stays intact")
        let clause = "早上被楼上的电钻吵醒，"
        let rest = "索性起来把攒了一周的碗洗了。"
        check(CalendarPreview.wrap(clause + rest, width: 348, limit: 2) == [clause, rest],
              "a two-line sentence breaks at a clause instead of leaving a single word on its own")
        let long = String(repeating: "🚶🏽‍♀️走过一座桥，沿着河岸继续走", count: 15)
        let lines = CalendarPreview.wrap(long, width: 358, limit: 2)
        check(lines.count == 2 && lines.last?.last == "…" && long.hasPrefix(lines.joined().dropLast()) &&
              lines.allSatisfy { Draw.text($0, size: 14, color: Theme.ink, kern: 0.25).size().width <= 358 },
              "long mixed text keeps whole characters and fits two measured lines including the ellipsis")
    }

    /// Drives the page itself, without a screen: what opens, what gets saved, what is said.
    private static func page() {
        print("page")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mejournal-selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(root: root)
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let now = clock.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 15))!
        let today = Day(year: 2026, month: 12, day: 7)
        let yesterday = today.adding(days: -1)
        let missed = today.adding(days: -3)
        let december1st = today.adding(days: -6)
        try! store.write(Entry(date: yesterday.iso, body: "<p>下班路上去了海边。</p>"))
        try! store.write(Entry(date: december1st.iso, body: "<p>跑步五公里。</p>", written: yesterday.iso))

        let journal = Journal(store: store, now: { now })
        let editor = journal.editor
        let sheet = journal.sheet
        let almanac = journal.almanac
        let list = sheet.resultsList
        let window = journal.window
        check(!window.isReleasedWhenClosed, "closing the page keeps its window alive for Dock and widget opens")
        /// The box as it stands after words were typed into it.
        func query(_ words: String) {
            journal.search.field.stringValue = words
            journal.refreshSearch()
        }
        func type(_ words: String) {
            editor.insertText(words, replacementRange: editor.selectedRange())
            journal.flush()
        }
        /// Anything laid over anything else, or pushed past an edge of the text column, once the
        /// page has laid itself out as it would on screen.
        func overlaps() -> [String] {
            journal.page.layoutNow()
            return sheet.overlaps() + sheet.strays().map { "past an edge: \($0)" }
        }

        // Today, with nothing on it yet.
        journal.show(today)
        journal.flush()
        check(store.days() == [december1st, yesterday], "a page nothing was written on leaves no file")
        check(editor.isEditable, "today is open for writing")
        _ = overlaps()
        let initialHeader = sheet.dayHeader.frame
        let initialPage = editor.frame
        let initialSteps = sheet.previousDay.frame
        check(sheet.todayButton.isHidden && sheet.dateButton.toolTip == nil, "today's page carries no way back, and nothing to tell")
        check(!sheet.placeholder.isHidden && sheet.placeholder.text.string == tr("quietToday"), "a day with nothing on it says so")
        check(sheet.placeholder.text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor === Theme.faint,
              "and says it in a grey that is plainly not ink")
        check(sheet.previousDay.isEnabled && !sheet.nextDay.isEnabled, "the page can step a day back, and there is no day after today")
        check(!sheet.dayHeader.isResting && sheet.previousDay.alphaValue == 0 && sheet.nextDay.alphaValue == 0, "the steps wait out of sight for the pointer")
        sheet.dayHeader.isResting = true
        check(sheet.previousDay.alphaValue == 1 && sheet.nextDay.alphaValue == 1, "resting on the line shows them")
        sheet.dayHeader.isResting = false
        check(sheet.dayHeader.convert(sheet.dateButton.frame, to: sheet).minX == sheet.editor.frame.minX, "the date stands where the words begin, steps or no steps")
        check(overlaps().isEmpty, "nothing on a blank page lies over anything else  \(overlaps())")

        // Writing, then emptying.
        var updates: [WidgetSnapshot.Excerpt?] = []
        journal.onWidgetChange = { [weak journal] in
            guard let journal else { return }
            updates.append(WidgetSnapshot.make(today: journal.today, written: journal.written,
                                               colors: WidgetColors(), entryEnabled: true, read: store.read).excerpt)
        }
        type("写了一点")
        check((try? store.read(today))?.body == "<p>写了一点</p>", "words on the page reach the day's file")
        journal.page.layoutNow()
        check(sheet.placeholder.isHidden, "the idle words step aside once something is written")
        type("，又写了一点")
        editor.selectAll(nil)
        editor.delete(nil)
        journal.flush()
        check(store.days() == [december1st, yesterday], "a page emptied again takes its file with it")
        journal.onWidgetChange = nil
        check(updates == [.init(date: today.iso, text: "写了一点"),
                          .init(date: today.iso, text: "写了一点，又写了一点"),
                          nil], "the widget follows autosaves and drops the excerpt when the page is emptied")
        check(journal.openWidget(.entry(yesterday)) && journal.day == yesterday &&
              !journal.openWidget(.entry(missed)) && !journal.openWidget(.entry(today.adding(days: 1))) &&
              journal.day == yesterday, "a diary link opens the shown page and ignores stale or future dates")
        check(journal.openWidget(.entry(nil)) && journal.day == today && editor.isEditable,
              "an unwritten widget opens today's blank page for writing")
        check(journal.openWidget(.month) && journal.isCalendarOpen && almanac.month == Month(today) &&
              journal.openWidget(.today) && !journal.isCalendarOpen && journal.day == today, "month and today links open their destinations")

        // A past day with words on it is only for reading.
        journal.show(yesterday)
        check(!editor.isEditable && window.firstResponder === editor,
              "a past day can receive pointer movement and selection without accepting edits")
        check(journal.page.notes.isHidden && editor.noteHighlights.isEmpty, "a past day without notes reserves no margin")
        check(sheet.dayHeader.frame == initialHeader && editor.frame.origin == initialPage.origin &&
              editor.frame.width == initialPage.width, "reading an old page keeps the same origin and line width as today")
        check(sheet.todayButton.text == tr("today") && sheet.todayButton.accessibilityLabel() == tr("today") &&
              sheet.todayButton.frame.minX == sheet.dayHeader.frame.maxX + 12,
              "the return action is named beside the date controls")
        check(sheet.dateButton.toolTip == nil, "a page written on its own day has nothing to tell")
        _ = overlaps()
        check(!sheet.todayButton.isHidden && sheet.nextDay.isEnabled && sheet.placeholder.isHidden, "another day's page offers the way back to today and the step to it")
        check(overlaps().isEmpty, "nothing on a page being read lies over anything else  \(overlaps())")

        // A day that went by unwritten says so, and is open for writing then and there.
        journal.show(missed)
        _ = overlaps()
        check(sheet.dayHeader.frame == initialHeader && sheet.placeholder.frame.origin == initialPage.origin,
              "a backfill opens on the same first line")
        check(editor.isEditable && !sheet.placeholder.isHidden, "a day that went by unwritten is open for writing straight away")
        check(sheet.placeholder.text.string == tr("quietPast"), "and speaks of the day, not of today")
        check((try? store.read(missed)) == nil, "and leaves no file until something is said")
        type("补上的")
        check((try? store.read(missed))?.written == today.iso, "a late page records the day it was really written")
        editor.selectAll(nil)
        editor.delete(nil)
        journal.flush()
        check((try? store.read(missed)) == nil, "emptied again, it leaves no file behind")

        // A page written late today stays open for the rest of the day.
        type("再写一次")
        journal.show(missed)
        check(editor.isEditable && sheet.dateButton.toolTip == nil, "a page written late today stays open for the rest of the day")
        journal.show(december1st)
        check(!editor.isEditable && sheet.dateButton.toolTip == tr("writtenOn", yesterday.shortTitle()), "a page written late before tells the pointer when")

        // The calendar takes the page's place, with its search box. Opening it from the date line
        // takes the steps with it: nothing says the pointer left, and they must not stay out.
        sheet.dayHeader.isResting = true
        journal.openCalendar()
        check(!sheet.dayHeader.isResting && sheet.previousDay.alphaValue == 0, "opened from the date line, the calendar takes the steps with it")
        check(sheet.mode == .calendar && editor.isHidden, "the calendar takes the page's place")
        check(journal.page.notes.isHidden, "the margin steps aside for the calendar")
        check(!sheet.search.isHidden && journal.search.query.isEmpty && journal.search.field.placeholderString == nil, "the search box is there, empty and unlabelled")
        check(sheet.todayButton.isHidden, "no way back is offered while today is in view")
        check(almanac.title.text == Month(today).title, "the date line became the calendar's title")
        check(overlaps().isEmpty, "nothing in the calendar lies over anything else  \(overlaps())")
        let preview = almanac.grid.preview
        func pointAtCell(_ index: Int, height: CGFloat = 0.5) {
            journal.page.layoutNow()
            let grid = almanac.grid
            let cell = almanac.rect(index, width: grid.bounds.width)
            let point = NSPoint(x: cell.midX, y: cell.minY + height * cell.height)
            let event = NSEvent.mouseEvent(with: .mouseMoved, location: grid.convert(point, to: nil), modifierFlags: [],
                                           timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                           eventNumber: 0, clickCount: 0, pressure: 0)!
            grid.mouseMoved(with: event)
        }
        func awaitPreview() {
            let deadline = Date().addingTimeInterval(2)
            while preview.isPending && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        }
        pointAtCell(almanac.index(of: december1st))
        check(preview.isPending && preview.isHidden, "a written day starts loading off the main thread")
        pointAtCell(almanac.index(of: december1st.adding(days: 1)))
        check(!preview.isPending && preview.isHidden, "an unwritten day cancels the pending preview")
        pointAtCell(almanac.index(of: today.adding(days: 1)))
        check(!preview.isPending, "future days stay quiet")
        pointAtCell(almanac.index(of: december1st))
        pointAtCell(almanac.index(of: yesterday))
        awaitPreview()
        check(!preview.isHidden && preview.rows.first?.lines == ["下班路上去了海边。"] && preview.activeDay == yesterday &&
              journal.day == december1st && sheet.mode == .calendar && journal.page.bounds.contains(preview.frame),
              "only the last hovered day's words appear, without opening it")
        let firstFrame = preview.frame
        pointAtCell(almanac.index(of: december1st))
        awaitPreview()
        check(preview.activeDay == december1st && preview.frame.origin == firstFrame.origin &&
              preview.frame.midX == almanac.grid.frame.midX && preview.frame.minY > almanac.grid.frame.maxY,
              "the day excerpt stays centered below the grid across columns and rows")
        almanac.step(-1)
        check(preview.isHidden && preview.activeDay == nil, "moving to another month clears the preview")
        _ = overlaps()
        check(!sheet.todayButton.isHidden && sheet.todayButton.text == tr("thisMonth") &&
              sheet.todayButton.accessibilityLabel() == tr("thisMonth") && sheet.todayButton.frame.minX == almanac.next.frame.maxX + 12,
              "the calendar offers a return to the current month beside its steps")
        almanac.stepDown()
        check(almanac.level == .months, "the title steps down to the months")
        almanac.choose(10)
        check(almanac.level == .days && almanac.month == Month(year: 2026, ordinal: 11), "choosing a month opens its days")
        almanac.choose(almanac.month.leadingGaps + 30 - 1)
        let late = Day(year: 2026, month: 11, day: 30)
        check(journal.day == late && sheet.mode == .page && !editor.isHidden, "choosing a day brings its page back")
        _ = overlaps()
        check(editor.isEditable && !sheet.placeholder.isHidden && sheet.placeholder.text.string == tr("quietPast"), "a day that was never written opens for writing, saying so in its own words")

        // The return command acts on the current view.
        journal.openCalendar()
        almanac.step(-1)
        journal.goToday()
        check(almanac.month == Month(today) && !sheet.search.isHidden, "“回到本月” brings the calendar back to today's month")
        journal.show(late)
        journal.goToday()
        check(journal.day == today && sheet.mode == .page, "and a page back to today")

        // Tomorrow cannot be picked.
        journal.openCalendar()
        check(!almanac.canStepForward, "the calendar stops at the month it is")
        almanac.choose(almanac.month.leadingGaps + 8 - 1)
        check(journal.day == today, "a day that has not come cannot be chosen")
        check(journal.cancel() && sheet.mode == .page, "Escape puts the calendar away")
        check(sheet.search.isHidden, "the search box leaves with the calendar when nothing was typed")

        // ⌘F: the search box takes the keyboard, and words find the days that have them.
        journal.openSearch()
        check(sheet.mode == .calendar && window.firstResponder === journal.search.field.currentEditor(), "⌘F opens the calendar with the keyboard in its search box")
        check(!sheet.showsResults, "nothing is listed until something is typed")
        query("海边")
        check(journal.matches.map(\.day) == [yesterday] && journal.hits.count == 1, "the words find the day that has them")
        check(list.rows.map(\.target) == [.day(yesterday)] && sheet.showsResults, "and it is listed where the grid was")
        check(list.rows.first?.detail.string == "下班路上去了海边。", "with its words on it")
        check(overlaps().isEmpty, "nothing over the results lies over anything else  \(overlaps())")
        guard let field = journal.search.field.currentEditor() as? NSTextView else {
            check(false, "the search box takes the keyboard when it opens")
            return
        }
        func command(_ selector: Selector) {
            _ = journal.control(journal.search.field, textView: field, doCommandBy: selector)
        }
        command(#selector(NSResponder.moveDown(_:)))
        check(list.selected == 0 && sheet.showsResults, "the down arrow chooses the first row")
        command(#selector(NSResponder.insertNewline(_:)))
        check(journal.day == yesterday && sheet.mode == .page && journal.currentHit == 0, "Return opens the chosen row")
        check(journal.isSearching && !sheet.search.isHidden, "the box stays on the page it led to")
        check(journal.search.position?.current == 1 && journal.search.position?.total == 1, "the box says where the reader is among the hits")
        check(journal.page.notes.isHidden && editor.frame.origin == initialPage.origin && editor.frame.width == initialPage.width,
              "search hits also keep the page in place")

        // Typing while the box is on the page brings the calendar and its list back up.
        journal.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: journal.search.field))
        check(sheet.mode == .calendar && sheet.showsResults && window.firstResponder === field,
              "typing on the page brings the list back at once, keyboard still in the box")
        check(journal.cancel() && sheet.mode == .calendar && journal.search.query.isEmpty, "Escape takes the words first and leaves the calendar")
        check(journal.cancel() && sheet.mode == .page && !journal.isSearching && journal.day == yesterday, "then puts it away, and the search is over")
        check(window.firstResponder === editor && !editor.isEditable, "closing search restores the read-only page as responder")

        // A date is found as it is typed, from the first digit on, written or not.
        journal.openSearch()
        query("1")
        check(list.rows.map(\.target) == [.month(Month(year: 2026, ordinal: 1)), .day(Day(year: 2026, month: 12, day: 1))],
              "“1” lists January and the 1st  got \(list.rows.map(\.target))")
        check(list.rows.last?.detail.string == "跑步五公里。", "a day that was written comes with its words")
        query("2")
        check(list.rows.map(\.target) == [.month(Month(year: 2026, ordinal: 2)), .day(Day(year: 2026, month: 12, day: 2))]
              && list.rows.last?.detail.string == tr("quietPast"),
              "“2” lists February and the 2nd, written or not  got \(list.rows.map(\.target))")
        query("12")
        check(list.rows.map(\.target) == [.month(Month(year: 2026, ordinal: 12)), .day(Day(year: 2026, month: 11, day: 12))], "“12” lists December and the 12th")
        query("124")
        check(list.rows.map(\.target) == [.day(Day(year: 2026, month: 12, day: 4)), .day(Day(year: 2026, month: 1, day: 24))], "“124” lists 12月4日, then 1月24日")
        query("12月4日")
        check(list.rows.map(\.target) == [.day(Day(year: 2026, month: 12, day: 4))], "“12月4日” lists that day")
        query("11月30日")
        check(list.rows.map(\.target) == [.day(late)], "a date in the box finds that day")
        command(#selector(NSResponder.insertNewline(_:)))
        check(journal.day == late && sheet.mode == .page && journal.search.isHidden, "and goes to it; with no hits to step through, the box is gone")

        // Nothing found says so. Escape takes the words back first.
        journal.openSearch()
        query("橘子")
        check(list.rows.isEmpty && list.message == tr("noResults", "橘子") && sheet.showsResults, "words that are nowhere say so")
        check(journal.cancel() && sheet.mode == .calendar && journal.search.query.isEmpty && !sheet.showsResults, "Escape takes the words first and leaves the calendar")
        check(journal.cancel() && sheet.mode == .page && !journal.isSearching, "and again puts the calendar away")

        // A month is a row too: it opens that month.
        journal.openSearch()
        query("11月")
        check(list.rows.map(\.target) == [.month(Month(year: 2026, ordinal: 11))], "“11月” lists November")
        command(#selector(NSResponder.moveDown(_:)))
        command(#selector(NSResponder.insertNewline(_:)))
        check(sheet.mode == .calendar && !sheet.showsResults && almanac.month == Month(year: 2026, ordinal: 11) && journal.search.query.isEmpty,
              "opening it shows that month, with the words cleared")
        journal.closeCalendar()

        // The same things again as clicks and keys, finding what the page would hand each one to.
        journal.show(today)
        func mouseDown(at location: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        /// What a click at this point of the page would reach, from the top down.
        func target(_ point: NSPoint) -> NSView { sheet.hitTest(point) ?? sheet }
        func key(_ code: UInt16) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                             context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        }
        /// A click reaches whatever is under it, after anything watching clicks has seen it.
        /// The release is queued ahead of it, as a real click always has one.
        func click(_ point: NSPoint) {
            let location = sheet.convert(point, to: nil)
            let event = mouseDown(at: location)
            let under = target(point)
            NSApp.postEvent(NSEvent.mouseEvent(with: .leftMouseUp, location: location, modifierFlags: [], timestamp: 0,
                                               windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 0)!, atStart: false)
            NSApp.sendEvent(event)
            // A window that is not on screen keeps a first click to itself unless the text view
            // is under it, so the click is handed on the way the window would have.
            if !(under is NSTextView) { under.mouseDown(with: event) }
        }
        func click(_ control: NSView) {
            click(control.convert(NSPoint(x: control.bounds.midX, y: control.bounds.midY), to: sheet))
        }

        click(sheet.dateButton)
        check(sheet.mode == .calendar, "clicking the date opens the calendar")
        pointAtCell(almanac.index(of: yesterday))
        awaitPreview()
        // Cross a second date and then leave the grid towards the excerpt without pausing.
        pointAtCell(almanac.index(of: missed))
        almanac.grid.mouseExited(with: mouseDown(at: .zero))
        check(!preview.isPending && preview.activeDay == yesterday, "the excerpt survives the trip from grid to text")
        if let row = preview.rows.first { click(row) }
        check(sheet.mode == .page && journal.day == yesterday && !sheet.returnButton.isHidden &&
              overlaps().isEmpty, "a day excerpt is clickable and offers a way back")
        click(sheet.returnButton)
        awaitPreview()
        check(sheet.mode == .calendar && almanac.level == .days && preview.activeDay == yesterday,
              "the return button restores the original day and its preview")
        click(almanac.title)
        pointAtCell(11)
        awaitPreview()
        check(preview.rows.map(\.day) == [december1st, missed, yesterday] &&
              preview.frame.minY > almanac.grid.frame.maxY && overlaps().isEmpty,
              "the month lists its three dates under the grid")
        if let row = preview.rows[safe: 1] { click(row) }
        check(sheet.mode == .page && journal.day == missed && editor.isEditable,
              "clicking the middle excerpt opens that entry and preserves editability")
        editor.cancelOperation(nil)
        awaitPreview()
        check(journal.isCalendarOpen && almanac.level == .months && preview.rows.count == 3,
              "Escape from an entry returns to its month preview")
        click(almanac.title)
        pointAtCell(6)
        awaitPreview()
        check(almanac.level == .years && preview.rows.map(\.day) == [december1st],
              "the year lists only the quarters that were written")
        if let row = preview.rows.first { click(row) }
        check(journal.day == december1st && !journal.isCalendarOpen, "an annual excerpt links to the exact day")
        journal.cancel()
        awaitPreview()
        check(journal.isCalendarOpen && almanac.level == .years && preview.activeDay == december1st,
              "Escape restores the same year preview")
        journal.openSearch()
        query("海边")
        check(preview.isHidden && !preview.isPending && sheet.showsResults, "search results replace the excerpt too")
        journal.cancel()
        journal.cancel()
        journal.show(today)
        click(sheet.dateButton)
        let grid = almanac.grid.frame
        let cell = almanac.rect(almanac.month.leadingGaps + 2, width: grid.width)
        click(NSPoint(x: grid.minX + cell.midX, y: grid.minY + cell.midY))
        check(journal.day == Day(year: 2026, month: 12, day: 3) && sheet.mode == .page, "clicking a day opens it")

        click(sheet.dateButton)
        almanac.grid.keyDown(with: key(123))
        check(almanac.month == Month(year: 2026, ordinal: 11), "the left arrow steps back a month")
        click(sheet.todayButton)
        check(almanac.month == Month(today), "clicking the Today button brings today's month back")
        almanac.grid.keyDown(with: key(53))
        check(sheet.mode == .page, "Escape, pressed on the calendar, puts it away")

        journal.show(today)
        click(sheet.dateButton)
        check(sheet.mode == .calendar, "the date opens the calendar again")
        // Below the words, the page is still the page: this click puts the calendar away.
        window.makeFirstResponder(nil)
        click(NSPoint(x: sheet.bounds.midX, y: sheet.bounds.maxY - 40))
        check(sheet.mode == .page, "clicking the paper outside the calendar puts it away")
        check(window.firstResponder === editor, "and that click on the paper goes on writing")

        // A row in the list is one click away from its day.
        journal.openSearch()
        query("海边")
        journal.page.layoutNow()
        check(target(NSPoint(x: sheet.results.frame.minX + 20, y: sheet.results.frame.minY + 20)) === list, "the list is where it was laid out")
        click(NSPoint(x: sheet.results.frame.minX + 20, y: sheet.results.frame.minY + 20))
        check(journal.day == yesterday && journal.currentHit == 0, "clicking a row opens its day")
        journal.closeSearch()

        // On the page too, the Today button brings today back.
        journal.show(missed)
        _ = overlaps()
        click(sheet.todayButton)
        check(journal.day == today && sheet.mode == .page, "on the page too, the Today button brings today back")

        // The steps by the date go a day at a time. They are out of sight, but where they show
        // is where they are clicked.
        journal.show(today)
        click(sheet.previousDay)
        check(journal.day == yesterday && sheet.mode == .page, "‹ on the page goes to the day before")
        click(sheet.nextDay)
        check(journal.day == today, "› goes on to the next day")
        click(sheet.nextDay)
        check(journal.day == today, "but not past today")

        // Narrow, the header still keeps its two ends apart.
        window.setContentSize(window.minSize)
        journal.show(today)
        check(overlaps().isEmpty, "a narrow page lies nothing over anything  \(overlaps())")
        journal.openSearch()
        almanac.step(-1)
        let narrowSearch = sheet.search.frame
        check(!sheet.todayButton.isHidden && overlaps().isEmpty, "a narrow calendar with every control out lies nothing over anything  \(overlaps())")
        query("海边")
        check(overlaps().isEmpty, "a narrow list lies nothing over anything  \(overlaps())")
        command(#selector(NSResponder.insertNewline(_:)))
        check(sheet.mode == .page && journal.isSearching, "the box is on the narrow page")
        check(sheet.search.frame == narrowSearch && sheet.todayButton.text == tr("today") &&
              sheet.dayHeader.frame.maxX + 12 <= sheet.todayButton.frame.minX &&
              sheet.todayButton.frame.maxX + 12 <= sheet.search.frame.minX,
              "the full return label fits beside the date without moving search on a narrow window")
        check(sheet.search.field.frame.width > 0 && sheet.search.subviews.filter { !$0.isHidden }.allSatisfy {
            sheet.search.bounds.contains($0.frame)
        }, "the query and search buttons stay inside the resized field")
        check(overlaps().isEmpty, "a narrow page with the search box lies nothing over anything  \(overlaps())")
        click(sheet.todayButton)
        check(journal.day == today && sheet.todayButton.isHidden && sheet.search.frame == narrowSearch,
              "returning to today keeps the search field in place")
        journal.closeSearch()

        journal.show(yesterday)
        _ = overlaps()
        check(journal.page.notes.isHidden && journal.page.notes.frame.width == 0,
              "reading an unannotated day on a narrow screen needs no margin")
        check(overlaps().isEmpty, "a narrow page being read lies nothing over anything  \(overlaps())")
        window.setContentSize(NSSize(width: 920, height: 680))
        _ = overlaps()
        check(journal.page.notes.isHidden && editor.frame.width == initialPage.width, "widening the window keeps empty margins closed")

        // The hover target spans the text, empty paper and button. A long first paragraph
        // lets the same passage reflow when the margin is squeezed.
        let annotated = today.adding(days: -8)
        let clause = "早上被楼上的电钻吵醒，"
        let rest = "索性起来把攒了一周的碗洗了。"
        check(CalendarPreview.wrap(clause + rest, width: 348, limit: 2) == [clause, rest],
              "a two-line sentence breaks at a clause instead of leaving a single word on its own")
        let long = String(repeating: "海边的风吹过长堤。", count: 8)
        let paragraphs = [long, "走到码头，看见一艘船。", "下一段有一个🪁，风筝飞起来了。"] +
            (1...16).map { "沿着海边走了第\($0)段路。" }
        let body = paragraphs.map { "<p>\($0)</p>" }.joined()
        let later = Note(paragraph: 2, text: "后面的字先批", date: today.iso, start: 6, end: 8)
        try! store.write(Entry(date: annotated.iso, body: body, notes: [later]))
        journal.show(annotated)
        check(!journal.page.notes.isHidden && sheet.dayHeader.frame == initialHeader &&
              sheet.previousDay.frame == initialSteps && editor.frame.origin == initialPage.origin &&
              editor.frame.maxX < journal.page.notes.frame.minX, "a two-digit day with notes keeps both navigation and text anchored")
        journal.openCalendar()
        journal.page.layoutNow()
        check(almanac.title.frame.origin == initialHeader.origin && almanac.grid.frame.origin == initialPage.origin,
              "opening the calendar on a marked page keeps the same left edge")
        journal.closeCalendar()
        journal.page.layoutNow()
        check(editor.frame.origin == initialPage.origin && !journal.page.notes.isHidden && window.firstResponder === editor,
              "closing the calendar restores the notes and mouse handling in the same place")
        let doc = journal.page.document, trigger = journal.noteTrigger
        let tail = editor.lineRect(forCharacterAt: (long as NSString).length - 1)!
        let row = editor.convert(tail, to: doc)
        func hover(_ x: CGFloat, _ y: CGFloat) {
            let event = NSEvent.mouseEvent(with: .mouseMoved, location: doc.convert(NSPoint(x: x, y: y), to: nil),
                                            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                            context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
            window.sendEvent(event)
        }
        hover(row.midX, row.midY)
        let button = trigger.frame
        check(!trigger.isHidden && button.midY == row.midY && editor.selectedRange().length == 0,
              "hovering a wrapped row offers a note beside that row without selecting")
        let gap = NSPoint(x: (row.maxX + button.minX) / 2, y: row.midY + 2)
        hover(gap.x, gap.y)
        check(button.minX - row.maxX >= Face.bodySize && !trigger.isHidden && trigger.frame == button &&
              doc.hitTest(doc.convert(gap, to: doc.superview)) !== trigger,
              "the gap keeps the action visible without making the end of the row clickable as a note")
        let centre = NSPoint(x: button.midX, y: button.midY)
        hover(centre.x, centre.y)
        let control = doc.hitTest(doc.convert(centre, to: doc.superview))
        check(control === trigger, "the button receives the click across the gutter")
        control?.mouseDown(with: mouseDown(at: doc.convert(centre, to: nil)))
        guard let composer = journal.page.notes.cards.last as? NoteComposer else {
            check(false, "the hover click opens the composer")
            return
        }
        check(journal.notes.last?.paragraph == 0 && journal.notes.last?.start == nil &&
              window.firstResponder === composer.text, "a hover click annotates the paragraph and focuses the input")
        let oldHeight = composer.frame.height
        composer.text.insertText(String(repeating: "海边。", count: 32), replacementRange: NSRange(location: 0, length: 0))
        check(composer.frame.height > oldHeight, "the note input grows without covering the next card")
        composer.value = "补在前面的一条"
        composer.onConfirm?()
        journal.show(annotated)
        let panel = journal.page.notes
        check(journal.notes.count == 2 && panel.cards[1].frame.maxY < panel.cards[0].frame.minY,
              "notes keep their identities and appear in reading order after reopening")
        let firstCard = panel.cards[1]
        check(editor.noteHighlights.isEmpty && abs(firstCard.frame.minY + firstCard.dateCenterY - row.midY) < 0.1,
              "the note date follows the last wrapped line, leaving the text unmarked")
        let originalSelection = editor.selectedRange()
        firstCard.isHovering = true
        check(editor.noteHighlights.count > 1 && editor.noteHighlights == editor.noteRects(for: journal.noteRanges[1]!) &&
              editor.selectedRange() == originalSelection, "hover marks only the linked paragraph without selecting it")
        firstCard.isHovering = false
        check(editor.noteHighlights.isEmpty, "leaving the note clears the passage immediately")
        let noteRange = editor.noteRange(later)!
        panel.cards[0].isHovering = true
        check((editor.string as NSString).substring(with: noteRange) == "🪁" &&
              editor.noteHighlights == editor.noteRects(for: noteRange), "a partial note highlights just the quoted emoji")
        panel.cards[0].isHovering = false
        let firstLine = editor.lineRect(forCharacterAt: 0)!
        let gapY = row.maxY + Face.paragraphGap / 2
        hover(row.midX, gapY)
        check(trigger.isHidden, "paragraph spacing has no phantom note")
        hover(row.midX, row.midY)
        let fullRow = editor.convert(firstLine, to: doc)
        hover(row.midX, fullRow.midY)
        let edgeButton = trigger.frame
        hover((fullRow.maxX + edgeButton.minX) / 2, fullRow.midY)
        check(!trigger.isHidden && trigger.frame == edgeButton && edgeButton.midY == fullRow.midY &&
              edgeButton.minX - fullRow.maxX >= Face.bodySize && edgeButton.maxX < panel.frame.minX + NotesPanel.inset &&
              editor.noteHighlights.isEmpty, "a full row keeps a safe gap to the button even beyond the editor")
        hover(panel.frame.maxX - 10, row.midY)
        check(trigger.isHidden, "leaving the passage and button dismisses the action")
        let selection = (editor.string as NSString).range(of: "看见一艘船。\n下一段有一个🪁")
        editor.setSelectedRange(selection)
        journal.selectionChanged()
        journal.startNote()
        (panel.cards.last as? NoteComposer)?.value = "跨两段的原句"
        (panel.cards.last as? NoteComposer)?.onConfirm?()
        journal.show(annotated)
        check(journal.notes.last.flatMap(editor.noteRange) == selection, "a selected range spanning paragraphs survives saving")
        panel.cards[2].isHovering = true
        check(editor.noteHighlights == editor.noteRects(for: selection), "a cross-paragraph note marks only its selection")
        window.setContentSize(NSSize(width: 720, height: 430))
        journal.page.layoutNow()
        let newRow = editor.convert(editor.lineRect(forCharacterAt: long.utf16.count - 1)!, to: doc)
        check(newRow.midY > row.midY && editor.noteHighlights == editor.noteRects(for: selection),
              "resizing updates a hovered passage after the text wraps")
        panel.cards[2].isHovering = false
        let ordered = panel.cards.map(\.frame).sorted { $0.minY < $1.minY }
        check(zip(ordered, ordered.dropFirst()).allSatisfy { $0.maxY <= $1.minY }, "dense notes never overlap")
        let clip = journal.page.scroll.contentView
        let noteY = panel.cards[1].frame.minY + panel.cards[1].dateCenterY
        clip.setBoundsOrigin(NSPoint(x: 0, y: 120))
        journal.page.scroll.reflectScrolledClipView(clip)
        let moved = doc.convert(newRow, to: journal.page)
        let date = panel.cards[1].convert(NSPoint(x: 0, y: panel.cards[1].dateCenterY), to: journal.page)
        check(clip.bounds.minY > 0 && abs(moved.midY + clip.bounds.minY - newRow.midY) < 0.1 &&
              abs(date.y + clip.bounds.minY - noteY) < 0.1, "scrolling keeps the passage and card together")
        journal.editNote(1)
        (panel.cards[1] as? NoteComposer)?.value = "更新前一段"
        (panel.cards[1] as? NoteComposer)?.onConfirm?()
        journal.deleteNote(0)
        journal.show(annotated)
        check(journal.notes.first?.text == "更新前一段" && journal.notes.count == 2,
              "editing and deleting still act on the correct notes after sorting")
        panel.cards[0].isHovering = true
        journal.openCalendar()
        journal.closeCalendar()
        journal.page.layoutNow()
        check(editor.noteHighlights.isEmpty, "returning from the calendar leaves no old hover")
        panel.cards[0].isHovering = true
        journal.show(today)
        check(trigger.isHidden && editor.noteHighlights.isEmpty, "changing days clears the button and any hovered passage")

        // On today's blank page an edit can be followed immediately by a note, before autosave.
        window.setContentSize(NSSize(width: 920, height: 520))
        journal.page.layoutNow()
        check(editor.isEditable && trigger.isHidden && panel.isHidden && journal.entry == nil,
              "a blank writing page has no annotation chrome or entry")
        let centered = editor.frame.minX
        let words = "听见海浪。\n沿着沙滩散步，带了🪁。"
        editor.insertText(words, replacementRange: editor.selectedRange())
        journal.page.layoutNow()
        let writingRow = editor.convert(editor.lineRect(forCharacterAt: words.utf16.count - 1)!, to: doc)
        hover(writingRow.midX, writingRow.midY)
        let at = NSPoint(x: trigger.frame.midX, y: trigger.frame.midY)
        let nearEnd = NSPoint(x: writingRow.maxX + 6, y: writingRow.midY)
        check(trigger.frame.minX - writingRow.maxX == NoteTrigger.gap &&
              doc.hitTest(doc.convert(nearEnd, to: doc.superview)) === editor,
              "clicking just past a short sentence still reaches the editor")
        hover((trigger.frame.minX + writingRow.maxX) / 2, writingRow.midY)
        hover(at.x, at.y)
        check(!trigger.isHidden && editor.frame.minX == centered && editor.selectedRange().length == 0 &&
              doc.hitTest(doc.convert(at, to: doc.superview)) === trigger, "today's hover and gutter keep the text centered until the click")
        trigger.mouseDown(with: mouseDown(at: doc.convert(at, to: nil)))
        guard let first = panel.cards.first as? NoteComposer else {
            check(false, "today's unsaved paragraph opens for a note"); return
        }
        check(editor.isEditable && journal.entry == nil && window.firstResponder === first.text &&
              journal.notes.first?.paragraph == 1, "the unsaved paragraph gets a focused composer without locking today's text")
        check(editor.frame.minX == centered && sheet.dayHeader.frame == initialHeader,
              "the first draft leaves the date and first character in place")
        let hintSize = first.frame.size
        check(!first.text.hint.isHidden && first.value.isEmpty && !first.text.drawsBackground &&
              first.text.textContainerInset == .zero, "an empty draft shows a hint directly on the paper")
        let atCaret = NSRange(location: NSNotFound, length: 0)
        first.text.setMarkedText("dang", selectedRange: NSRange(location: 4, length: 0), replacementRange: atCaret)
        check(first.text.hint.isHidden && first.frame.size == hintSize, "pinyin replaces the hint without shifting the first line")
        first.text.insertText("当天留给自己的话", replacementRange: atCaret)
        check(!journal.openWidget(.entry(yesterday)) && journal.composing != nil && journal.day == today,
              "a widget cannot interrupt an unfinished note")
        journal.page.layoutNow()
        let draftFrame = first.frame, draftBody = first.text.frame
        let commandReturn = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                             timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                             characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        check(window.performKeyEquivalent(with: commandReturn) && journal.composing == nil, "Command-Return saves a focused note")
        journal.page.layoutNow()
        check(panel.cards.first?.frame == draftFrame && panel.cards.first?.body.frame == draftBody &&
              editor.noteHighlights.isEmpty, "saving keeps the note in place without a persistent highlight")
        let saved = try? store.read(today)
        check(saved?.notes.first?.text == "当天留给自己的话" && saved.map { RichText.plainText($0.body) } == words &&
              window.firstResponder === editor, "confirm writes the pending body and its note and restores typing focus")
        journal.editNote(0)
        if let editing = panel.cards.first as? NoteComposer {
            check(editing.text.frame == draftBody && editing.frame == draftFrame, "editing reuses the saved note's position")
            editing.value = ""
            editing.text.insertNewlineIgnoringFieldEditor(nil)
            check(journal.composing == 0 && !editing.text.hint.isHidden, "a blank draft cannot erase an existing note")
            editing.text.cancelOperation(nil)
            check(journal.composing == nil && journal.notes.first?.text == "当天留给自己的话", "cancelling restores the original note")
        } else { check(false, "a saved note opens in place") }
        let quote = (editor.string as NSString).range(of: "沙滩散步")
        editor.setSelectedRange(quote)
        journal.selectionChanged()
        let selectedRow = editor.convert(editor.lineRect(forCharacterAt: NSMaxRange(quote) - 1)!, to: doc)
        let formatFrame = journal.formatBar.convert(journal.formatBar.bounds, to: doc)
        check(!journal.formatBar.isHidden && !trigger.isHidden && !trigger.frame.intersects(formatFrame) &&
              trigger.frame.minX - selectedRow.maxX == NoteTrigger.gap,
              "a selection offers formatting and a note with the same gap after the row")
        journal.bold()
        journal.startNote()
        guard let second = panel.cards.last as? NoteComposer else {
            check(false, "today's selection opens for a note"); return
        }
        second.value = "这句不错"
        journal.flush()
        check(journal.formatBar.isHidden && (try? store.read(today))?.notes.count == 1,
              "autosave never persists a draft or empty annotation")
        second.onConfirm?()
        journal.show(today)
        func quoted(_ i: Int) -> String? {
            guard let note = journal.notes[safe:i], let r = editor.noteRange(note) else { return nil }
            return (editor.string as NSString).substring(with: r)
        }
        check(quoted(1) == "沙滩散步" && editor.noteHighlights.isEmpty && panel.cards.allSatisfy({ !$0.detached }) &&
              journal.entry?.body.contains("<strong>沙滩散步</strong>") == true,
              "today's styled quote and both notes reopen without marking the text")
        editor.insertText("海边🪁。\n", replacementRange: NSRange(location: 0, length: 0))
        editor.insertText("慢慢", replacementRange: NSRange(location: (editor.string as NSString).range(of: "散步").location, length: 0))
        journal.flush()
        journal.show(today)
        check(journal.notes.first?.paragraph == 2 && quoted(1) == "沙滩慢慢散步" &&
              quoted(0) == "沿着沙滩慢慢散步，带了🪁。", "new paragraphs, emoji and insertions inside a quote move both anchors")
        editor.setSelectedRange((editor.string as NSString).range(of: "沙滩慢慢散步"))
        let marked = NSRange(location: NSNotFound, length: 0)
        editor.setMarkedText("man", selectedRange: NSRange(location: 3, length: 0), replacementRange: marked)
        editor.setMarkedText("manpao", selectedRange: NSRange(location: 6, length: 0), replacementRange: marked)
        editor.insertText("慢跑", replacementRange: marked)
        check(quoted(1) == "慢跑" && !editor.hasMarkedText(), "replacing a quote through Chinese input keeps the note on the committed characters")
        journal.show(today)
        check(quoted(1) == "慢跑", "the committed Chinese replacement remains linked on disk")
        editor.insertText("", replacementRange: (editor.string as NSString).range(of: "慢跑"))
        editor.undoManager?.undo()
        journal.page.layoutNow()
        panel.cards[1].isHovering = true
        check(quoted(1) == "慢跑" && editor.noteHighlights == editor.noteRects(for: (editor.string as NSString).range(of: "慢跑")),
              "undo restores the link to the quoted words")
        editor.undoManager?.redo()
        journal.flush()
        journal.show(today)
        panel.cards[1].isHovering = true
        check(quoted(1) == nil && journal.notes.last?.text == "这句不错" && editor.noteHighlights.isEmpty &&
              (panel.cards.last as? NoteCard)?.detached == true, "deleting a quote keeps its note without attaching it to unrelated words")
        editor.selectAll(nil)
        editor.delete(nil)
        journal.flush()
        journal.show(today)
        check(editor.string.isEmpty && journal.notes.count == 2 && panel.cards.count == 2 &&
              panel.cards.allSatisfy(\.detached), "emptying the page preserves confirmed notes")
        journal.deleteNote(1)
        journal.deleteNote(0)
        check((try? store.read(today)) == nil, "removing the final note from empty paper removes the file")
        journal.show(missed)
        window.setContentSize(window.minSize)
        journal.page.layoutNow()
        editor.setSelectedRange(NSRange(location: 0, length: 2))
        journal.selectionChanged()
        check(editor.isEditable && !trigger.isHidden && trigger.frame.maxX <= doc.bounds.maxX,
              "a backfilled page in the narrowest window offers the action")
        journal.startNote()
        check(journal.composing == 0 && editor.noteHighlights.isEmpty && !panel.isHidden &&
              sheet.editor.frame.maxX < panel.frame.minX && sheet.overlaps().isEmpty && sheet.strays().isEmpty,
              "the minimum window fits the composer, text and full header")
        journal.cancelComposition()
        check(panel.isHidden && window.firstResponder === editor && journal.notes.isEmpty,
              "cancel removes only the preview and returns to writing")
        editor.setSelectedRange(NSRange(location: 0, length: 2))
        journal.startNote()
        (panel.cards.first as? NoteComposer)?.value = "补写也能批"
        (panel.cards.first as? NoteComposer)?.onConfirm?()
        journal.show(missed)
        check(journal.notes.first?.text == "补写也能批" && journal.entry?.written == today.iso &&
              editor.isEditable, "a note on a backfill keeps its original writing date and editability")

        // Four long quarterly excerpts need a little more room than the smallest window has.
        let quarters = [2, 5, 8, 11].map { Day(year: today.year, month: $0, day: 15) }
        let longOpening = String(repeating: "从家出发经过图书馆沿河一直走到旧码头，", count: 5)
        for date in quarters {
            try! store.write(Entry(date: date.iso, body: "<p>\(longOpening)</p>"))
        }
        journal.written = Set(store.days())
        journal.openCalendar()
        almanac.stepDown()
        // Take longer than a normal hover to cross August on the way to February’s excerpt.
        pointAtCell(1)
        awaitPreview()
        for height: CGFloat in [0.1, 0.35, 0.6, 0.85] {
            pointAtCell(7, height: height)
            RunLoop.main.run(until: Date().addingTimeInterval(0.04))
        }
        almanac.grid.mouseExited(with: mouseDown(at: .zero))
        check(preview.activeDay == quarters[0] && !preview.isPending,
              "crossing a written month to reach the excerpt keeps the original link")
        pointAtCell(1)
        pointAtCell(7)
        awaitPreview()
        check(preview.activeDay == quarters[2], "resting on the lower month shows its own excerpt")
        almanac.stepDown()
        pointAtCell(almanac.index(of: today))
        awaitPreview()
        check(preview.rows.map(\.day) == quarters && preview.rows.allSatisfy { $0.lines.count == 2 } &&
              sheet.bounds.contains(preview.frame) && overlaps().isEmpty, "all four long excerpts fit on the scrollable sheet")
        if let last = preview.rows.last {
            let moved = last.scrollToVisible(last.bounds)
            let offset = journal.page.scroll.contentView.bounds.minY
            check(moved && offset > 0 && !preview.isHidden &&
                  journal.page.bounds.contains(last.convert(last.bounds, to: journal.page)),
                  "scrolling reveals the last excerpt without dismissing it")
            click(last)
            check(journal.day == quarters.last && !sheet.returnButton.isHidden && overlaps().isEmpty,
                  "the last excerpt opens its own page in the minimum window")
            click(sheet.returnButton)
            awaitPreview()
            check(almanac.level == .years && preview.rows.map(\.day) == quarters &&
                  abs(journal.page.scroll.contentView.bounds.minY - offset) < 1,
                  "return restores the scrolled position as well as the year")
        }
        journal.closeCalendar()
    }
}
