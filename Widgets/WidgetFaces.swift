import SwiftUI
import WidgetKit

private extension Color {
    init(ink: Int) {
        self.init(.sRGB, red: Double(ink >> 16 & 255) / 255,
                  green: Double(ink >> 8 & 255) / 255, blue: Double(ink & 255) / 255)
    }
}

struct WidgetFace: View {
    let kind: JournalWidget
    let today: Day
    let snapshot: WidgetSnapshot
    let dark: Bool
    private var colors: WidgetPalette { snapshot.colors.palette(for: kind, dark: dark) }
    var paper: Color { Color(ink: colors.paper) }

    var body: some View {
        GeometryReader { geometry in
            switch kind {
            case .today: dateCard(geometry.size)
            case .month: monthCard(geometry.size)
            case .entry: page(geometry.size).privacySensitive()
            }
        }
    }

    private func book(_ size: CGFloat) -> Font {
        .custom(Face.regular(size).fontName, fixedSize: size)
    }

    private var monthName: String {
        if LocalizedDate.chinese {
            return ["一","二","三","四","五","六","七","八","九","十","十一","十二"][today.month - 1] + "月"
        }
        return LocalizedDate.monthNames[today.month - 1]
    }

    private func dateCard(_ size: CGSize) -> some View {
        let side = min(size.width, size.height)
        let middle = size.width / 2
        let recorded = snapshot.recorded.contains(today.iso)
        let digits = String(today.day)
        let italic = Font.custom("BodoniSvtyTwoITCTT-BookIta", fixedSize: side * 0.55)
        // These two swashes dip below the line into the writing status.
        let first: Font = today.day == 7 || today.day == 9
            ? italic : .custom("SnellRoundhand", fixedSize: side * 0.695)
        return ZStack {
            Text(verbatim: monthName + "　" + today.weekdayName)
                .font(book(side * 0.072)).tracking(side * 0.004)
                .foregroundColor(Color(ink: colors.accent))
                .lineLimit(1).minimumScaleFactor(0.65).frame(width: side * 0.88)
                .position(x: middle, y: side * 0.132)
            HStack(alignment: .firstTextBaseline, spacing: side * (digits.hasSuffix("1") ? -0.032 : 0.022)) {
                Text(verbatim: String(digits.prefix(1))).font(first)
                if digits.count > 1 {
                    Text(verbatim: String(digits.suffix(1))).font(italic)
                }
            }
            .fixedSize()
            .foregroundColor(Color(ink: colors.ink))
            .position(x: middle - side * 0.018, y: side * 0.44)
            Text(verbatim: tr(recorded ? "widget.recorded" : "quietToday"))
                .font(book(side * 0.083)).tracking(side * 0.005)
                .foregroundColor(Color(ink: colors.secondary))
                .lineLimit(1).minimumScaleFactor(0.65).frame(width: side * 0.87)
                .position(x: middle, y: side * 0.77)
            mark(width: side * 0.12)
                .position(x: middle, y: side * 0.90)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: today.title + " " + tr(recorded ? "widget.recorded" : "quietToday")))
    }

    private func monthCard(_ size: CGSize) -> some View {
        let month = Month(today)
        let side = min(size.width, size.height)
        let weeks = (month.leadingGaps + month.dayCount + 6) / 7
        let cell = side * 0.84 / 7
        let row = side * 0.87 / CGFloat(weeks + 1)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    Text(verbatim: LocalizedDate.gridWeekdays[index])
                        .font(book(side * 0.061)).foregroundColor(Color(ink: colors.secondary))
                        .lineLimit(1).minimumScaleFactor(0.58).frame(width: cell, height: row)
                }
            }
            ForEach(0..<weeks, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let n = week * 7 + column + 1 - month.leadingGaps
                        if (1...month.dayCount).contains(n) {
                            dayCell(n, side: side, width: cell, height: row)
                        } else {
                            Color.clear.frame(width: cell, height: row).accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .foregroundColor(Color(ink: colors.ink))
        .frame(width: size.width, height: size.height)
    }

    private func dayCell(_ number: Int, side: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        let date = Day(year: today.year, month: today.month, day: number)
        let recorded = date <= today && snapshot.recorded.contains(date.iso)
        let selected = date == today
        let ink = selected ? colors.numeral : recorded ? colors.ink : date > today ? colors.muted : colors.secondary
        let circle = min(width, height) * 0.94
        return Text(verbatim: String(number))
            .font(.custom(recorded || selected ? "TimesNewRomanPS-BoldMT" : "TimesNewRomanPSMT", fixedSize: side * 0.069))
            .foregroundColor(Color(ink: ink))
            .frame(width: width, height: height)
            .background {
                if selected {
                    Circle().fill(Color(ink: colors.circle))
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.11), lineWidth: 0.5))
                        .frame(width: circle, height: circle)
                }
            }
            .accessibilityLabel(Text(verbatim: date.previewTitle + (recorded ? " " + tr("widget.entry") : "")))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func mark(width: CGFloat) -> some View {
        if let url = Bundle.main.url(forResource: "mark", withExtension: "svg"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
                .foregroundColor(Color(ink: colors.accent))
                .frame(width: width, height: width / 2)
                .accessibilityHidden(true)
        }
    }

    private func monthDay(_ day: Day) -> String {
        if LocalizedDate.chinese {
            let words = NumberFormatter()
            words.locale = LocalizedDate.locale
            words.numberStyle = .spellOut
            if let m = words.string(from: NSNumber(value: day.month)),
               let d = words.string(from: NSNumber(value: day.day)) {
                return m + "月" + d + "日"
            }
        }
        return day.shortTitle()
    }

    private func letterFont(_ size: CGFloat) -> NSFont {
        let family = LocalizedDate.language == "zh-Hant" ? "Kaiti TC" : "Kaiti SC"
        if LocalizedDate.chinese, let font = NSFont(name: family, size: size) { return font }
        let base = Face.regular(size)
        return NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask)
    }

    // Balance two short lines at a natural pause. Leave longer passages to the text engine.
    private func balanced(_ text: String, font: NSFont, width: CGFloat) -> String {
        func measure(_ s: Substring) -> CGFloat {
            (String(s) as NSString).size(withAttributes: [.font: font]).width
        }
        let full = measure(text[...])
        guard full > width, full <= 2 * width else { return text }
        let breaks = text.indices.filter { "，。！？；".contains(text[$0]) }.map { text.index(after: $0) }
        guard let split = breaks.min(by: { abs(measure(text[..<$0]) - full/2) < abs(measure(text[..<$1]) - full/2) }),
              measure(text[..<split]) <= width, measure(text[split...]) <= width else { return text }
        return String(text[..<split]) + "\n" + text[split...]
    }

    @ViewBuilder private func page(_ size: CGSize) -> some View {
        let scale = min(size.width / 338, size.height / 158)
        if let excerpt = snapshot.excerpt, let day = Day(iso: excerpt.date) {
            let date = day.year == today.year ? monthDay(day) : day.shortTitle(relativeTo: today)
            let text = excerpt.text
            let accent = Color(ink: colors.accent)
            Group {
                switch snapshot.entryStyle {
                case .titlePage:
                    VStack(spacing: 0) {
                        mark(width: 19 * scale)
                        Spacer(minLength: 3 * scale)
                        passage(text, font: Face.regular(16.3 * scale),
                                width: size.width - 46 * scale, spacing: 5 * scale)
                        Spacer(minLength: 5 * scale)
                        Text(verbatim: date).font(book(10.6 * scale))
                            .tracking(LocalizedDate.chinese ? 1.4 * scale : 0).foregroundColor(accent)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }.padding(.vertical, 18 * scale).padding(.horizontal, 17 * scale)
                case .letter:
                    VStack(alignment: .leading, spacing: 16 * scale) {
                        passage(text, font: letterFont(17.6 * scale),
                                width: size.width - 50 * scale, spacing: 7 * scale)
                        HStack(spacing: 8 * scale) {
                            Spacer(minLength: 0)
                            Text(verbatim: date)
                                .font(.custom(letterFont(12.6 * scale).fontName, fixedSize: 12.6 * scale))
                                .tracking(LocalizedDate.chinese ? 0.65 * scale : 0).foregroundColor(accent)
                                .lineLimit(1).minimumScaleFactor(0.8)
                            mark(width: 16 * scale)
                        }
                    }.padding(.horizontal, 25 * scale).offset(y: 5 * scale)
                case .vertical:
                    verticalPage(text, day: day, size: size, scale: scale)
                case .minimal:
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        passage(text, font: Face.regular(17.9 * scale),
                                width: size.width - 43 * scale, spacing: 6 * scale)
                        Spacer(minLength: 9 * scale)
                        mark(width: 16 * scale)
                    }.padding(.vertical, 17 * scale).padding(.top, 8 * scale).padding(.horizontal, 20 * scale)
                }
            }
            .frame(width: size.width, height: size.height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: day.title + " " + text))
        } else {
            Text(verbatim: tr(snapshot.entryEnabled ? "writeToday" : "widget.open"))
                .font(book(15 * scale)).foregroundColor(Color(ink: colors.accent))
                .padding(.horizontal, 18 * scale).frame(width: size.width, height: size.height, alignment: .leading)
        }
    }

    private func passage(_ text: String, font: NSFont, width: CGFloat, spacing: CGFloat) -> some View {
        Text(verbatim: balanced(text, font: font, width: width))
            .font(.custom(font.fontName, fixedSize: font.pointSize)).foregroundColor(Color(ink: colors.ink))
            .lineSpacing(spacing).lineLimit(3)
            .multilineTextAlignment(snapshot.entryStyle == .letter ? .leading : .center)
    }

    @ViewBuilder private func verticalPage(_ text: String, day: Day, size: CGSize, scale: CGFloat) -> some View {
        let ink = Color(ink: colors.ink)
        let accent = Color(ink: colors.accent)
        let height = size.height - 30 * scale
        HStack(alignment: .center, spacing: 36 * scale) {
            VStack(spacing: 9 * scale) {
                if LocalizedDate.chinese {
                    HStack(alignment: .top, spacing: 3 * scale) {
                        upright(monthDay(day), size: 11.4 * scale, advance: 14.9 * scale, color: accent)
                        if today.year != day.year {
                            let digits = Array("〇一二三四五六七八九")
                            let year = String(String(day.year).compactMap(\.wholeNumberValue).map { digits[$0] })
                            upright(year + "年", size: 11.4 * scale, advance: 14.9 * scale, color: accent)
                        }
                    }
                } else {
                    Text(verbatim: day.shortTitle(relativeTo: today)).font(book(11.4 * scale))
                        .foregroundColor(accent).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: height - 20 * scale).rotationEffect(.degrees(90))
                        .frame(width: 16 * scale, height: height - 20 * scale)
                }
                mark(width: 16 * scale)
            }
            if text.unicodeScalars.contains(where: { (0x3040...0x30FF).contains($0.value) ||
                (0x3400...0x9FFF).contains($0.value) || (0xAC00...0xD7A3).contains($0.value) }) {
                let lines = Self.columns(text)
                HStack(alignment: .top, spacing: 21 * scale) {
                    ForEach(lines.indices.reversed(), id: \.self) { index in
                        upright(lines[index], size: 13.15 * scale, advance: 14.25 * scale, color: ink)
                    }
                }
            } else {
                // Rotate words together for scripts that use a horizontal baseline.
                Text(verbatim: text).font(book(14 * scale)).foregroundColor(ink)
                    .lineSpacing(7 * scale).lineLimit(7)
                    .frame(width: height).fixedSize(horizontal: false, vertical: true)
                    .rotationEffect(.degrees(90)).frame(width: 180 * scale, height: height)
            }
        }
    }

    // Nine full-height characters per column, with room for hanging punctuation.
    static func columns(_ text: String) -> [String] {
        var rest = text[...]
        var lines: [String] = []
        while !rest.isEmpty && lines.count < 6 {
            var part = rest.prefix(9)
            if part.count < rest.count {
                if let pause = part.lastIndex(where: { "，。！？；、".contains($0) }),
                   part.distance(from: part.startIndex, to: pause) >= 3 {
                    part = part[...pause]
                }
                if "，。！？；、".contains(rest[part.endIndex]) {
                    part = rest[...part.endIndex]
                }
            }
            rest = rest[part.endIndex...]
            if lines.count == 5 && !rest.isEmpty {
                lines.append(String(part.prefix(8)) + "︙")
            } else {
                lines.append(String(part))
            }
        }
        return lines
    }

    private func upright(_ line: String, size: CGFloat, advance: CGFloat, color: Color) -> some View {
        let characters = Array(line)
        return VStack(spacing: 0) {
            ForEach(characters.indices, id: \.self) { index in
                let ch = characters[index]
                let punctuation = "，。！？；、".contains(ch)
                Text(verbatim: String(ch)).font(book(size)).foregroundColor(color).fixedSize()
                    .offset(x: punctuation ? size * 0.56 : 0, y: punctuation ? -size * 0.3 : 0)
                    .frame(width: size * 1.08, height: punctuation ? advance * 0.64 : advance)
            }
        }
    }
}
