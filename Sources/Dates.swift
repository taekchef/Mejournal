import Foundation

/// A civil date. A diary entry is keyed by this and nothing else, so entries never depend on
/// time zones or on what the clock said while the app was open.
struct Day: Hashable, Comparable, CustomStringConvertible {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses `YYYY-MM-DD`. Returns nil for anything that is not a real date.
    init?(iso: String) {
        let parts = iso.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              Day.isValid(y, m, d) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    static func isValid(_ year: Int, _ month: Int, _ day: Int) -> Bool {
        guard (1...12).contains(month) else { return false }
        return (1...days(inMonthOf: year, month: month)).contains(day)
    }

    static func days(inMonthOf year: Int, month: Int) -> Int {
        let first = gregorian.date(from: DateComponents(year: year, month: month, day: 1, hour: 12))
        guard let first = first, let range = gregorian.range(of: .day, in: .month, for: first) else { return 30 }
        return range.count
    }

    /// UTC keeps weekday and day arithmetic free of daylight-saving edges.
    private static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    var noon: Date {
        Day.gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    /// 1 = Sunday … 7 = Saturday, the same numbering Calendar uses.
    var weekday: Int { Day.gregorian.component(.weekday, from: noon) }

    /// The same first weekday drives both the column labels and hit testing.
    var column: Int { (weekday + 7 - LocalizedDate.firstWeekday) % 7 }

    var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }

    var title: String { LocalizedDate.full.string(from: noon) }
    var weekdayName: String { LocalizedDate.weekday.string(from: noon) }
    var yearTitle: String { LocalizedDate.year.string(from: noon) }
    var previewTitle: String { LocalizedDate.preview.string(from: noon) }

    func shortTitle(relativeTo other: Day? = nil) -> String {
        let includeYear = other.map { $0.year != year } ?? false
        return (includeYear ? LocalizedDate.dated : LocalizedDate.brief).string(from: noon)
    }

    var description: String { iso }

    func adding(days count: Int) -> Day {
        let date = Day.gregorian.date(byAdding: .day, value: count, to: noon)!
        let parts = Day.gregorian.dateComponents([.year, .month, .day], from: date)
        return Day(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    func distance(to other: Day) -> Int {
        Day.gregorian.dateComponents([.day], from: noon, to: other.noon).day!
    }

    static func < (lhs: Day, rhs: Day) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

}

struct Month: Hashable, Comparable {
    let year: Int
    let ordinal: Int

    init(year: Int, ordinal: Int) {
        self.year = year
        self.ordinal = ordinal
    }

    init(_ day: Day) {
        year = day.year
        ordinal = day.month
    }

    var title: String { LocalizedDate.month.string(from: Day(year: year, month: ordinal, day: 1).noon) }

    var dayCount: Int { Day.days(inMonthOf: year, month: ordinal) }

    /// 0-based column of the first day in the local week.
    var leadingGaps: Int { Day(year: year, month: ordinal, day: 1).column }

    func adding(months count: Int) -> Month {
        let total = year * 12 + (ordinal - 1) + count
        let y = Int(floor(Double(total) / 12))
        return Month(year: y, ordinal: total - y * 12 + 1)
    }

    func contains(_ day: Day) -> Bool { day.year == year && day.month == ordinal }

    static func < (lhs: Month, rhs: Month) -> Bool {
        (lhs.year, lhs.ordinal) < (rhs.year, rhs.ordinal)
    }
}

enum Clock {
    /// A diary day starts at 4 a.m.: anything typed before that still belongs to the evening before.
    static func today(now: Date = Date(), calendar: Calendar = .current) -> Day {
        // Four hours of elapsed time can cross a daylight-saving transition.
        let day = localDate(now, calendar: calendar)
        return calendar.component(.hour, from: now) < 4 ? day.adding(days: -1) : day
    }

    static func nextRollover(after now: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: now,
                          matching: DateComponents(hour: 4, minute: 0, second: 0),
                          matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
    }

    static func localDate(_ date: Date, calendar: Calendar = .current) -> Day {
        // A different display calendar must never change the date used for entry filenames.
        var local = Calendar(identifier: .gregorian)
        local.timeZone = calendar.timeZone
        let parts = local.dateComponents([.year, .month, .day], from: date)
        return Day(year: parts.year!, month: parts.month!, day: parts.day!)
    }
}
