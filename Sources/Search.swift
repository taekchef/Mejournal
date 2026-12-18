import Foundation

/// A query can name a date as well as words, and it does so while it is being typed: "1" already
/// names a month and a day of the month, "12月4日" one day. Naming a date is the way to get to it.
enum DateQuery: Equatable {
    case day(Day)                   // "2026-12-04", "昨天"
    case date(month: Int, day: Int) // "12月4日": that day in whichever year is nearest
    case dayNumber(Int)             // "4", "12日": that day of the month, nearest first
    case month(Month)               // "12月", "上个月"
    case year(Int)                  // "2025年", "去年"
    case weekday(Int)               // "星期一"

    private static let weekdayPattern = #"^(?:星期|周|礼拜)([一二三四五六日天])$"#
    private static let fullPattern = #"^(\d{4})\s*[年\-/.]\s*(\d{1,2})\s*[月\-/.]\s*(\d{1,2})\s*日?$"#
    private static let compactPattern = #"^(\d{4})(\d{2})(\d{2})$"#
    private static let datePattern = #"^(\d{1,2})\s*[月\-/.]\s*(\d{1,2})\s*日?$"#
    private static let dayNumberPattern = #"^(\d{1,2})\s*日$"#
    private static let monthPattern = #"^(\d{4})\s*[年\-/.]\s*(\d{1,2})\s*月?$"#
    private static let bareMonthPattern = #"^(\d{1,2})\s*月$"#
    private static let numberPattern = #"^(\d{1,8})$"#

    // Always understand Chinese and English as well as the app's current language.
    private static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive], locale: LocalizedDate.locale)
            .replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    private static let relatives: [String: String] = {
        var result: [String: String] = [:]
        for language in Set(["en", "zh-Hans", "zh-Hant", LocalizedDate.language]) {
            guard let path = Bundle.main.path(forResource: language, ofType: "lproj"),
                  let bundle = Bundle(path: path) else { continue }
            for key in ["qToday", "qYesterday", "qTwoDays", "qMonth", "qLastMonth", "qYear", "qLastYear"] {
                result[normalize(bundle.localizedString(forKey: key, value: nil, table: nil))] = key
            }
        }
        return result
    }()

    private static let english: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.calendar = Calendar(identifier: .gregorian)
        return formatter
    }()

    private static let weekdays: [String: Int] = {
        var names: [String: Int] = [:]
        for f in [LocalizedDate.full, english] {
            for list in [f.weekdaySymbols!, f.shortWeekdaySymbols!] {
                for (index, name) in list.enumerated() { names[normalize(name)] = index + 1 }
            }
        }
        return names
    }()

    private static let months: [String: Int] = {
        var names: [String: Int] = [:]
        for f in [LocalizedDate.full, english] {
            for list in [f.monthSymbols!, f.shortMonthSymbols!, f.standaloneMonthSymbols!, f.shortStandaloneMonthSymbols!] {
                for (index, name) in list.enumerated() { names[normalize(name)] = index + 1 }
            }
        }
        return names
    }()

    /// `today` settles what "4", "12月" and "昨天" mean.
    static func parse(_ raw: String, today: Day) -> [DateQuery] {
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let folded = normalize(query)
        if let key = relatives[folded] {
            switch key {
            case "qToday": return [.day(today)]
            case "qYesterday": return [.day(today.adding(days: -1))]
            case "qTwoDays": return [.day(today.adding(days: -2))]
            case "qMonth": return [.month(Month(today))]
            case "qLastMonth": return [.month(Month(today).adding(months: -1))]
            case "qYear": return [.year(today.year)]
            case "qLastYear": return [.year(max(1, today.year - 1))]
            default: break
            }
        }
        if let weekday = weekdays[folded] { return [.weekday(weekday)] }
        if let groups = capture(weekdayPattern, query) {
            let weekdays: [Character: Int] = ["日": 1, "天": 1, "一": 2, "二": 3, "三": 4, "四": 5, "五": 6, "六": 7]
            guard let weekday = weekdays[Character(groups[0])] else { return [] }
            return [.weekday(weekday)]
        }
        func whole(_ groups: [String]) -> Day? {
            guard groups.count == 3, let year = Int(groups[0]), let month = Int(groups[1]), let day = Int(groups[2]),
                  Day.isValid(year, month, day) else { return nil }
            return Day(year: year, month: month, day: day)
        }
        if let groups = capture(fullPattern, query), let date = whole(groups) { return [.day(date)] }
        if let groups = capture(compactPattern, query), let date = whole(groups) { return [.day(date)] }
        func monthAndDay(_ month: Int, _ day: Int) -> DateQuery? {
            // 2000 is a leap year, so 2月29日 is a date and 2月30日 is not.
            (1...12).contains(month) && Day.isValid(2000, month, day) ? .date(month: month, day: day) : nil
        }
        if let month = months[folded] {
            return [.month(Month(year: month <= today.month ? today.year : today.year - 1, ordinal: month))]
        }
        // “Dec 4”, “4 décembre”, “4. Dezember”, “12월 4일”.
        let words = folded.replacingOccurrences(of: " de ", with: " ").split(whereSeparator: \.isWhitespace)
        if words.count >= 2 {
            // Month names may themselves contain spaces, as in “4 tháng 12”.
            for numberFirst in [true, false] {
                let number = numberFirst ? words[0] : words[words.count - 1]
                guard let n = Int(number.trimmingCharacters(in: CharacterSet(charactersIn: ".일"))) else { continue }
                let name = (numberFirst ? words.dropFirst() : words.dropLast()).joined(separator: " ")
                guard let m = months[normalize(name)] else { continue }
                if let value = monthAndDay(m, n) { return [value] }
                if (1000...9999).contains(n) { return [.month(Month(year: n, ordinal: m))] }
            }
        }
        if let groups = capture(datePattern, query), groups.count == 2, let month = Int(groups[0]), let day = Int(groups[1]),
           let named = monthAndDay(month, day) {
            return [named]
        }
        if let groups = capture(monthPattern, query), let year = Int(groups[0]), let month = Int(groups[1]), (1...12).contains(month) {
            return [.month(Month(year: year, ordinal: month))]
        }
        if let groups = capture(bareMonthPattern, query), let month = Int(groups[0]), (1...12).contains(month) {
            return [.month(Month(year: month <= today.month ? today.year : today.year - 1, ordinal: month))]
        }
        if let groups = capture(dayNumberPattern, query), let day = Int(groups[0]), (1...31).contains(day) {
            return [.dayNumber(day)]
        }
        if let groups = capture(numberPattern, query), let number = Int(groups[0]) {
            // A number on its own may be a month, a day of the month, or a date typed without its marks.
            var named: [DateQuery] = []
            switch groups[0].count {
            case 1, 2:
                if (1...12).contains(number) {
                    named.append(.month(Month(year: number <= today.month ? today.year : today.year - 1, ordinal: number)))
                }
                if (1...31).contains(number) { named.append(.dayNumber(number)) }
            case 3:
                // "124" reads as 12月4日 or 1月24日: both are shown.
                for split in [100, 10] {
                    if let date = monthAndDay(number / split, number % split) { named.append(date) }
                }
            case 4:
                if let date = monthAndDay(number / 100, number % 100) {
                    named.append(date)
                } else if number >= 1, number <= today.year {
                    named.append(.year(number))
                }
            default:
                break
            }
            return named
        }
        return []
    }

    /// The days the query names, nearest first. The nearest is named whether or not anything was
    /// written on it; the same day in earlier months and years only when something was.
    func days(today: Day, written: Set<Day>) -> [Day] {
        switch self {
        case .day(let day):
            return [day]
        case .date(let month, let dayOfMonth):
            guard let first = (1...today.year).reversed()
                .map({ Day(year: $0, month: month, day: dayOfMonth) })
                .first(where: { Day.isValid($0.year, $0.month, $0.day) && $0 <= today }) else { return [] }
            guard let oldest = written.map(\.year).min() else { return [first] }
            return [first] + (oldest..<first.year).reversed()
                .map { Day(year: $0, month: month, day: dayOfMonth) }
                .filter { written.contains($0) }
        case .dayNumber(let number):
            // This month's, or last month's once this month's has gone by without it.
            let thisMonth = Month(today)
            let first = Month(year: number <= today.day ? thisMonth.year : thisMonth.adding(months: -1).year,
                              ordinal: number <= today.day ? thisMonth.ordinal : thisMonth.adding(months: -1).ordinal)
            guard let oldest = written.map({ Month($0) }).min() else { return [Day(year: first.year, month: first.ordinal, day: number)] }
            var days = [Day(year: first.year, month: first.ordinal, day: number)]
            var month = first.adding(months: -1)
            while month >= oldest {
                if Day.isValid(month.year, month.ordinal, number), written.contains(Day(year: month.year, month: month.ordinal, day: number)) {
                    days.append(Day(year: month.year, month: month.ordinal, day: number))
                }
                month = month.adding(months: -1)
            }
            return days
        case .weekday(let weekday):
            return written.filter { $0.weekday == weekday }.sorted(by: >)
        case .month, .year:
            return []
        }
    }

    private static var expressions: [String: NSRegularExpression] = [:]

    private static func capture(_ pattern: String, _ text: String) -> [String]? {
        let expression: NSRegularExpression
        if let cached = expressions[pattern] {
            expression = cached
        } else {
            expression = try! NSRegularExpression(pattern: pattern)
            expressions[pattern] = expression
        }
        let ns = text as NSString
        guard let match = expression.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (1..<match.numberOfRanges).map { ns.substring(with: match.range(at: $0)) }
    }
}

/// One entry as searchable text. Offsets in `text` are the same offsets the page shows.
struct Document {
    let day: Day
    let entry: Entry
    let text: NSString
}

struct Match {
    let day: Day
    /// Offsets into the page's text where the words occur.
    let ranges: [NSRange]
}

/// The searchable text of every entry, read from disk once and kept in step with every save.
final class SearchIndex {
    private(set) var documents: [Document] = []
    private(set) var isLoaded = false
    private let store: Store

    init(store: Store) {
        self.store = store
    }

    func load() {
        isLoaded = true
        documents = store.days().reversed().compactMap { day in
            guard let entry = try? store.read(day), !RichText.isEmpty(entry.body) else { return nil }
            return Document(day: day, entry: entry, text: RichText.plainText(entry.body) as NSString)
        }
    }

    func update(_ entry: Entry?, for day: Day) {
        documents.removeAll { $0.day == day }
        guard let entry = entry, !RichText.isEmpty(entry.body) else { return }
        let document = Document(day: day, entry: entry, text: RichText.plainText(entry.body) as NSString)
        if let index = documents.firstIndex(where: { $0.day < day }) {
            documents.insert(document, at: index)
        } else {
            documents.append(document)
        }
    }
}

enum Search {
    /// Every entry with the words in it, newest first, and every place they occur. The words are
    /// matched as a case-insensitive substring of the entry.
    static func matches(for raw: String, in documents: [Document]) -> [Match] {
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return documents.compactMap { document in
            let ranges = occurrences(of: query, in: document.text)
            return ranges.isEmpty ? nil : Match(day: document.day, ranges: ranges)
        }
    }

    static func occurrences(of query: String, in text: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var start = 0
        while start < text.length {
            let found = text.range(of: query, options: [.caseInsensitive],
                                   range: NSRange(location: start, length: text.length - start))
            guard found.location != NSNotFound else { break }
            ranges.append(found)
            start = found.location + max(found.length, 1)
        }
        return ranges
    }

    /// A short window of text around a hit, with the hit's position inside that window. Line breaks
    /// and pictures each give way to one space, so every offset stays valid. Without a hit the
    /// window is the opening of the entry.
    static func excerpt(of document: Document, hit: NSRange?, window: Int = 56) -> (text: String, hit: NSRange?) {
        let text = document.text
        let start = max(0, (hit?.location ?? 0) - 12)
        let end = min(text.length, start + window)
        let flat = text.substring(with: NSRange(location: start, length: end - start))
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: RichText.objectReplacement, with: " ")
        var local: NSRange?
        if let hit = hit, hit.location >= start, NSMaxRange(hit) <= end {
            local = NSRange(location: hit.location - start, length: hit.length)
        }
        return (flat, local)
    }
}
