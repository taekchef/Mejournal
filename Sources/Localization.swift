import Foundation

/// Bundle chooses the app's language, including a per-app override in System Settings.
/// Keep the region (date order, first weekday) independent of that language.
func tr(_ key: String, _ values: String...) -> String {
    let text = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
    return values.isEmpty ? text : String(format: text, arguments: values)
}

enum LocalizedDate {
    static let language = Bundle.main.preferredLocalizations.first ?? "en"
    static let chinese = language.hasPrefix("zh")
    static let locale: Locale = {
        let region = Locale.current.regionCode ?? ""
        return Locale(identifier: Locale(identifier: language).regionCode != nil || region.isEmpty
                      ? language : language + "_" + region)
    }()
    static let firstWeekday = Calendar.current.firstWeekday

    // Only presentation uses these formatters. Day.iso remains the on-disk key.
    private static func format(_ template: String, chinesePattern: String? = nil) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(secondsFromGMT: 0)
        if chinese, let chinesePattern {
            f.dateFormat = chinesePattern
        } else {
            f.setLocalizedDateFormatFromTemplate(template)
        }
        return f
    }

    static let full = format("yMMMdEEE", chinesePattern: "y年M月d日 EEEE")
    static let dated = format("yMMMd", chinesePattern: "y年M月d日")
    static let brief = format("MMMd", chinesePattern: "M月d日")
    static let preview = format("MMMEd", chinesePattern: "M月d日　EEEE")
    static let month = format("yMMMM", chinesePattern: "y年M月")
    static let year = format("y", chinesePattern: "y年")
    static let day = format("d", chinesePattern: "d日")
    static let weekday = format("EEEE")
    static let shortWeekdays = full.shortWeekdaySymbols!
    static let gridWeekdays = (0..<7).map { index in
        let i = (firstWeekday - 1 + index) % 7
        return chinese ? full.veryShortWeekdaySymbols[i] : shortWeekdays[i]
    }
    static let monthNames = full.standaloneMonthSymbols!
    // In Vietnamese the stand-alone form is “Tháng 12”. Use the compact “thg 12”
    // so the entry marker also fits in each of the six columns at minimum width.
    static let shortMonths = language == "vi" ? full.shortMonthSymbols! : full.shortStandaloneMonthSymbols!
}
