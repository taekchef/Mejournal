import Foundation
import Darwin

enum JournalWidget: String, CaseIterable {
    case today, month, entry

    var kind: String { "com.changfenhuang.mejournal." + rawValue }
    var title: String { tr("widget." + rawValue) }
}

struct WidgetColors: Codable, Equatable {
    static let defaultAccent = 0x39725E
    static let presets: [(name: String, rgb: Int)] = [
        ("pine", defaultAccent), ("red", 0xBA5947), ("amber", 0xBA823B),
        ("blue", 0x486996), ("purple", 0x865879)
    ]
    private var colors: [String: Int] = [:]

    subscript(_ widget: JournalWidget) -> Int { colors[widget.rawValue] ?? Self.defaultAccent }

    mutating func set(_ value: Int?, for target: JournalWidget?) {
        for widget in JournalWidget.allCases where target == nil || target == widget {
            colors[widget.rawValue] = value == Self.defaultAccent ? nil : value
        }
    }

    static func parse(_ hex: String) -> Int? {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : hex[...]
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit) else { return nil }
        return Int(digits, radix: 16)
    }

    func palette(for widget: JournalWidget, dark: Bool) -> WidgetPalette {
        WidgetPalette(tint: self[widget], dark: dark)
    }
}

/// Paper and type follow the system together. Only the accent belongs to an individual widget.
struct WidgetPalette: Equatable {
    let tint: Int
    let dark: Bool

    var paper: Int { dark ? 0x102B24 : 0xFCFAF5 }
    var ink: Int { dark ? 0xF5E5CB : 0x13221F }
    var secondary: Int { dark ? 0xBDC8B8 : 0x42544E }
    var muted: Int { dark ? 0x94AA9E : 0x586862 }

    private static func mix(_ base: Int, with tint: Int, amount: Double) -> Int {
        var result = 0
        for shift in [16, 8, 0] {
            let a = Double(base >> shift & 255)
            let b = Double(tint >> shift & 255)
            result |= Int((a + (b - a) * amount).rounded()) << shift
        }
        return result
    }

    static func luminance(_ rgb: Int) -> Double {
        func component(_ shift: Int) -> Double {
            let n = Double(rgb >> shift & 255) / 255
            return n <= 0.04045 ? n / 12.92 : pow((n + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * component(16) + 0.7152 * component(8) + 0.0722 * component(0)
    }

    // Keep the saved color intact, adjusting its lightness for small type on this paper.
    var accent: Int {
        let end = dark ? 0xD7F3E1 : 0x10221E
        for step in 0...20 {
            let candidate = Self.mix(tint, with: end, amount: Double(step) / 20)
            let luminance = Self.luminance(candidate)
            if dark ? luminance >= 0.36 : luminance <= 0.155 { return candidate }
        }
        return end
    }
    var circle: Int { dark ? accent : tint }
    var numeral: Int { Self.luminance(circle) > 0.179 ? 0x000000 : 0xFFFFFF }
}

enum WidgetEntryStyle: String, Codable, CaseIterable {
    case titlePage, letter, vertical, minimal

    var title: String { tr("widget.style." + rawValue) }
}

/// The only data read by the sandboxed extension. No notes, paths, markup or images.
struct WidgetSnapshot: Codable, Equatable {
    struct Excerpt: Codable, Equatable {
        let date: String
        let text: String
    }

    var colors = WidgetColors()
    var entryStyle = WidgetEntryStyle.titlePage
    var recorded: [String] = []
    var excerpt: Excerpt?
    var entryEnabled = false

    func writingStatus(on day: Day) -> String {
        tr(recorded.contains(day.iso) ? "widget.recorded" : "widget.unrecorded")
    }

    /// The app may be closed when the next timeline entry takes effect at 4 a.m.
    func forWidget(_ kind: JournalWidget, on day: Day) -> Self {
        var data = self
        if kind != .entry || excerpt?.date != day.iso { data.excerpt = nil }
        if kind == .entry { data.recorded = recorded.filter { $0 == day.iso } }
        return data
    }

    // The extension's NSHomeDirectory points inside its sandbox. Its only file grant is
    // for this exact cache file relative to the account home, even in local ad-hoc builds.
    static var location: URL? {
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        return URL(fileURLWithPath: String(cString: home), isDirectory: true)
            .appendingPathComponent("Library/Caches/com.changfenhuang.mejournal.widgets/timeline.json")
    }

    static func read(from url: URL?) -> Self? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

enum WidgetRoute: Equatable {
    case today, month, entry(Day?)

    var url: URL {
        switch self {
        case .today: return URL(string: "mejournal://today")!
        case .month: return URL(string: "mejournal://calendar")!
        case .entry(let day): return URL(string: "mejournal://entry" + (day.map { "/" + $0.iso } ?? ""))!
        }
    }

    init?(url: URL) {
        guard url.scheme == "mejournal", url.user == nil, url.password == nil,
              url.port == nil, url.query == nil, url.fragment == nil else { return nil }
        switch (url.host, url.path) {
        case ("today", ""): self = .today
        case ("calendar", ""): self = .month
        case ("entry", ""): self = .entry(nil)
        case ("entry", let path):
            guard path.hasPrefix("/"), let day = Day(iso: String(path.dropFirst())), day.year > 0 else { return nil }
            self = .entry(day)
        default: return nil
        }
    }
}
