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
        print("Mejournal self-test")
        dates()
        richText()
        storage()
        search()
        page()
        print(failures == 0 ? "passed \(total) checks" : "FAILED \(failures) of \(total) checks")
        return failures == 0
    }

    private static func dates() {
        print("dates")
        check(Day(iso: "2026-12-07") == Day(year: 2026, month: 12, day: 7), "parses a real date")
        check(Day(iso: "2026-02-30") == nil, "rejects 2月30日")
        check(Day(iso: "2026-13-01") == nil, "rejects month 13")
        check(Day(iso: "2026-1-7") == nil, "rejects an unpadded date")
        check(Day(year: 2026, month: 12, day: 7).weekday == 2, "2026-12-07 is a Monday")
        check(Day(year: 2026, month: 12, day: 6).column == 6, "Sunday lands in the last column")
        check(Day(year: 2026, month: 12, day: 7).title == "2026年12月7日 星期一", "title reads naturally")
        check(Day.days(inMonthOf: 2028, month: 2) == 29, "2028 has a leap February")
        check(Day(year: 2026, month: 12, day: 31).adding(days: 1) == Day(year: 2027, month: 1, day: 1), "rolls over the year")
        check(Day(year: 2026, month: 3, day: 1).adding(days: -1) == Day(year: 2026, month: 2, day: 28), "rolls back the month")
        check(Day(year: 2026, month: 12, day: 31).distance(to: Day(year: 2027, month: 1, day: 2)) == 2, "counts days apart")
        check(Month(year: 2026, ordinal: 12).leadingGaps == 1, "December 2026 starts on Tuesday")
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
        let next = Clock.nextRollover(after: at(15, 0), calendar: calendar)
        check(calendar.dateComponents([.hour, .minute, .day], from: next) == DateComponents(day: 8, hour: 4, minute: 0), "next rollover is tomorrow at 4:00")
    }

    private static func richText() {
        print("rich text")
        let image = { (src: String) -> ImageCell? in
            let cell = ImageCell(imageCell: NSImage(size: NSSize(width: 10, height: 10)))
            cell.displaySize = NSSize(width: 10, height: 10)
            cell.imagePath = src
            return cell
        }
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
        check(sheet.returnButton.isHidden && sheet.dateButton.toolTip == nil, "today's page carries no way back, and nothing to tell")
        check(!sheet.placeholder.isHidden && sheet.placeholder.text.string == "今日无事。", "a day with nothing on it says so")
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
        type("写了一点")
        check((try? store.read(today))?.body == "<p>写了一点</p>", "words on the page reach the day's file")
        journal.page.layoutNow()
        check(sheet.placeholder.isHidden, "the idle words step aside once something is written")
        editor.selectAll(nil)
        editor.delete(nil)
        journal.flush()
        check(store.days() == [december1st, yesterday], "a page emptied again takes its file with it")

        // A past day with words on it is only for reading.
        journal.show(yesterday)
        check(!editor.isEditable, "a past day that was written is read-only")
        check(!journal.page.notes.isHidden, "a page being read has a margin for notes")
        check(journal.page.notes.scroll.documentView?.subviews.contains { $0 is TextBlock } == true, "the margin carries its title")
        check(sheet.dateButton.toolTip == nil, "a page written on its own day has nothing to tell")
        _ = overlaps()
        check(!sheet.returnButton.isHidden && sheet.nextDay.isEnabled && sheet.placeholder.isHidden, "another day's page offers the way back to today and the step to it")
        check(overlaps().isEmpty, "nothing on a page being read lies over anything else  \(overlaps())")

        // A day that went by unwritten says so, and is open for writing then and there.
        journal.show(missed)
        _ = overlaps()
        check(editor.isEditable && !sheet.placeholder.isHidden, "a day that went by unwritten is open for writing straight away")
        check(sheet.placeholder.text.string == "这一天无事。", "and speaks of the day, not of today")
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
        check(!editor.isEditable && sheet.dateButton.toolTip == "写于12月6日", "a page written late before tells the pointer when")

        // The calendar takes the page's place, with its search box. Opening it from the date line
        // takes the steps with it: nothing says the pointer left, and they must not stay out.
        sheet.dayHeader.isResting = true
        journal.openCalendar()
        check(!sheet.dayHeader.isResting && sheet.previousDay.alphaValue == 0, "opened from the date line, the calendar takes the steps with it")
        check(sheet.mode == .calendar && editor.isHidden, "the calendar takes the page's place")
        check(journal.page.notes.isHidden, "the margin steps aside for the calendar")
        check(!sheet.search.isHidden && journal.search.query.isEmpty && journal.search.field.placeholderString == nil, "the search box is there, empty and unlabelled")
        check(sheet.returnButton.isHidden, "no way back is offered while today is in view")
        check(almanac.title.text == "2026年12月", "the date line became the calendar's title")
        check(overlaps().isEmpty, "nothing in the calendar lies over anything else  \(overlaps())")
        almanac.step(-1)
        check(!sheet.returnButton.isHidden, "a month without today in it offers the way back")
        almanac.stepDown()
        check(almanac.level == .months, "the title steps down to the months")
        almanac.choose(10)
        check(almanac.level == .days && almanac.month == Month(year: 2026, ordinal: 11), "choosing a month opens its days")
        almanac.choose(almanac.month.leadingGaps + 30 - 1)
        let late = Day(year: 2026, month: 11, day: 30)
        check(journal.day == late && sheet.mode == .page && !editor.isHidden, "choosing a day brings its page back")
        _ = overlaps()
        check(editor.isEditable && !sheet.placeholder.isHidden && sheet.placeholder.text.string == "这一天无事。", "a day that was never written opens for writing, saying so in its own words")

        // "今天" comes back from wherever the calendar has wandered.
        journal.openCalendar()
        almanac.step(-1)
        journal.goToday()
        check(almanac.month == Month(today) && !sheet.search.isHidden, "“今天” brings the calendar back to today's month")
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
        check(!journal.page.notes.isHidden, "the margin for notes is there while searching too")

        // Typing while the box is on the page brings the calendar and its list back up.
        journal.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: journal.search.field))
        check(sheet.mode == .calendar && sheet.showsResults && window.firstResponder === field,
              "typing on the page brings the list back at once, keyboard still in the box")
        check(journal.cancel() && sheet.mode == .calendar && journal.search.query.isEmpty, "Escape takes the words first and leaves the calendar")
        check(journal.cancel() && sheet.mode == .page && !journal.isSearching && journal.day == yesterday, "then puts it away, and the search is over")

        // A date is found as it is typed, from the first digit on, written or not.
        journal.openSearch()
        query("1")
        check(list.rows.map(\.target) == [.month(Month(year: 2026, ordinal: 1)), .day(Day(year: 2026, month: 12, day: 1))],
              "“1” lists January and the 1st  got \(list.rows.map(\.target))")
        check(list.rows.last?.detail.string == "跑步五公里。", "a day that was written comes with its words")
        query("2")
        check(list.rows.map(\.target) == [.month(Month(year: 2026, ordinal: 2)), .day(Day(year: 2026, month: 12, day: 2))]
              && list.rows.last?.detail.string == "这一天无事。",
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
        check(list.rows.isEmpty && list.message == "没有找到「橘子」" && sheet.showsResults, "words that are nowhere say so")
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
        // 3 December 2026 is a Thursday: fourth column, first row of days.
        let grid = almanac.grid.frame
        click(NSPoint(x: grid.minX + 3.5 * grid.width / 7, y: grid.minY + Almanac.weekdayRow + 22))
        check(journal.day == Day(year: 2026, month: 12, day: 3) && sheet.mode == .page, "clicking a day opens it")

        click(sheet.dateButton)
        almanac.grid.keyDown(with: key(123))
        check(almanac.month == Month(year: 2026, ordinal: 11), "the left arrow steps back a month")
        click(sheet.returnButton)
        check(almanac.month == Month(today), "clicking the return arrow brings today's month back")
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

        // On the page too, the return arrow brings today back.
        journal.show(missed)
        _ = overlaps()
        click(sheet.returnButton)
        check(journal.day == today && sheet.mode == .page, "on the page too, the return arrow brings today back")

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
        check(!sheet.returnButton.isHidden && overlaps().isEmpty, "a narrow calendar with every control out lies nothing over anything  \(overlaps())")
        query("海边")
        check(overlaps().isEmpty, "a narrow list lies nothing over anything  \(overlaps())")
        command(#selector(NSResponder.insertNewline(_:)))
        check(sheet.mode == .page && journal.isSearching, "the box is on the narrow page")
        check(sheet.search.frame.width == SearchControl.size.width && sheet.dayHeader.frame.maxX + 12 <= sheet.returnButton.frame.minX,
              "at the narrowest window allowed, both ends of the first line keep a gap between them")
        check(overlaps().isEmpty, "a narrow page with the search box lies nothing over anything  \(overlaps())")
        journal.closeSearch()

        // Too narrow for the margin as well: the page takes the whole width, and the margin waits.
        journal.show(yesterday)
        _ = overlaps()
        check(!journal.page.notes.isHidden && journal.page.notes.frame.width == 0 && journal.page.lines.isHidden,
              "a window too narrow for the margin leaves it out")
        check(overlaps().isEmpty, "a narrow page being read lies nothing over anything  \(overlaps())")
        window.setContentSize(NSSize(width: 920, height: 680))
        _ = overlaps()
        check(journal.page.notes.frame.width == NotesPanel.width && !journal.page.lines.isHidden, "and a wide one brings the margin back")
    }
}
