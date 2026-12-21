import AppKit
import CoreText

/// A fixed column under the calendar. The excerpts scroll with the dates and share the paper.
final class CalendarPreview: NSView {
    var read: ((Day) -> Entry?)?
    var onOpen: ((Day) -> Void)?
    var onChange: ((CGFloat?) -> Void)?
    private var request: DispatchWorkItem?
    private var generation = 0
    var isPending: Bool { request != nil }
    private(set) var rows: [Row] = []
    var activeDay: Day? { rows.first?.day }
    private var heading = ""
    private var count = ""
    private var headingY: CGFloat = 19
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func cancelPending() {
        request?.cancel()
        request = nil
        generation += 1
    }

    func dismiss() {
        cancelPending()
        guard !isHidden else { return }
        isHidden = true
        rows.forEach { $0.removeFromSuperview() }
        rows.removeAll()
        onChange?(nil)
    }

    func schedule(_ selection: Almanac.Selection?, after delay: TimeInterval, scrollY: CGFloat? = nil) {
        cancelPending()
        guard let read else { return }
        let token = generation
        let job = DispatchWorkItem { [weak self] in
            let excerpts = selection?.days.compactMap { day -> (Day, String)? in
                guard let entry = read(day), let text = Self.excerpt(entry, singleDay: selection?.level == .days) else { return nil }
                return (day, text)
            } ?? []
            DispatchQueue.main.async { [weak self] in
                // A slow read must never surface after changing cells, closing or searching.
                guard let self, self.generation == token else { return }
                self.request = nil
                guard let selection, let first = excerpts.first?.0 else { self.dismiss(); return }
                switch selection.level {
                case .days: self.heading = first.previewTitle
                case .months: self.heading = LocalizedDate.monthNames[first.month - 1]
                case .years: self.heading = first.yearTitle
                }
                self.count = selection.level == .days ? "" : tr("entryCount", String(selection.count))
                self.rows.forEach { $0.removeFromSuperview() }
                self.rows = excerpts.map { day, text in
                    let row = Row(day: day, text: text, level: selection.level)
                    row.action = { [weak self] in self?.onOpen?(day) }
                    self.addSubview(row)
                    return row
                }
                self.isHidden = false
                self.needsDisplay = true
                self.onChange?(scrollY)
            }
        }
        request = job
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay, execute: job)
    }

    static func excerpt(_ entry: Entry, singleDay: Bool = true) -> String? {
        func paragraphs(_ string: String) -> String? {
            let lines = string.split(whereSeparator: \.isNewline).lazy.compactMap { part -> String? in
                let text = part.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                return text.isEmpty ? nil : text
            }
            if !singleDay { return lines.first.map(firstSentence) }
            let text = lines.joined(separator: "\n")
            return text.isEmpty ? nil : text
        }
        if let text = paragraphs(RichText.plainText(entry.body)) {
            return text.replacingOccurrences(of: RichText.objectReplacement, with: tr("picture"))
        }
        for note in entry.notes {
            if let text = paragraphs(note.text) { return tr("note") + " · " + text }
        }
        return nil
    }

    private static let stops = "。！？!?"
    private static let closing = "。！？!?….”’」』）》】\"'"
    static func firstSentence(_ text: String) -> String {
        for i in text.indices {
            let ch = text[i]
            var end = text.index(after: i)
            if ch == "." {
                if end != text.endIndex && !text[end].isWhitespace && !closing.contains(text[end]) { continue }
            } else if !stops.contains(ch) { continue }
            while end != text.endIndex && closing.contains(text[end]) { end = text.index(after: end) }
            return String(text[..<end])
        }
        return text
    }

    /// Measure the type and tracking used for drawing. Ask Core Text only for visible line breaks.
    static func wrap(_ text: String, width: CGFloat, limit: Int) -> [String] {
        let original = Draw.text(text, size: 14, color: Theme.ink, kern: 0.25)
        let setter = CTTypesetterCreateWithAttributedString(original)
        var parts: [String] = []
        var start = 0
        while start < original.length && parts.count < limit {
            let length = CTTypesetterSuggestLineBreak(setter, start, width)
            guard length > 0 else { break }
            let range = NSRange(location: start, length: length)
            let line = original.attributedSubstring(from: range).string
            parts.append(line)
            start += length
        }
        let pauses = "，、；：,;:"
        if start < original.length, !parts.isEmpty {
            // Only shorten the last visible line. An early full stop must not hide later paragraphs.
            var tail = parts.removeLast().trimmingCharacters(in: .whitespacesAndNewlines)
            if let pause = tail.lastIndex(where: { pauses.contains($0) }), pause != tail.startIndex, pause != tail.indices.last {
                tail = String(tail[..<pause])
            }
            // Remove whole characters, including combining marks and joined emoji.
            while !tail.isEmpty && Draw.text(tail + "…", size: 14, color: Theme.ink, kern: 0.25).size().width > width {
                if tail.last?.isASCII == true, let space = tail.lastIndex(of: " ") {
                    tail = String(tail[..<space])
                } else {
                    tail.removeLast()
                }
            }
            parts.append(tail + "…")
        }
        // When a sentence spills onto a second line, prefer a clause break to a dangling ending.
        if parts.count == 2, parts[0].last?.isNewline != true,
           let pause = parts[0].lastIndex(where: { pauses.contains($0) }) {
            let end = parts[0].index(after: pause)
            let rest = String(parts[0][end...]) + parts[1]
            if Draw.text(rest, size: 14, color: Theme.ink, kern: 0.25).size().width <= width {
                parts = [String(parts[0][..<end]), rest]
            }
        }
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    func place(below grid: NSRect, viewport: CGFloat) {
        guard !isHidden, let first = rows.first else { return }
        let single = first.level == .days
        let width = min(single ? 348 : 432, grid.width)
        let compact = viewport < 480
        headingY = compact ? 13 : 19
        let gap: CGFloat = single ? 8 : (compact ? 10 : 24)
        let y = grid.maxY + gap
        let spacing: CGFloat = compact ? 22 : (single ? 25 : 23)
        let rowHeight: CGFloat = single ? spacing : (compact ? 32 : 39)
        var top: CGFloat = single ? (compact ? 28 : 33) : (compact ? 30 : 38)
        // Leave the same bottom margin as SheetView. Keep the grid fixed while hovering.
        let limit = single ? max(2, Int((viewport - y - top - 10) / spacing)) : 2
        for row in rows {
            row.place(at: top, width: width, lineLimit: limit, spacing: spacing, rowHeight: rowHeight)
            top = row.frame.maxY
        }
        frame = NSRect(x: (grid.midX - width / 2).rounded(), y: y, width: width, height: top)
    }

    override func draw(_ dirtyRect: NSRect) {
        let title = Draw.text(heading, size: 11.5, color: Theme.muted, kern: 0.65)
        let total = Draw.text(count, size: 11.5, color: Theme.muted, kern: 0.4)
        Draw.draw(title, leftAlignedAt: 0, centerY: headingY)
        Draw.draw(total, rightAlignedTo: bounds.width, centerY: headingY)
        let end = count.isEmpty ? bounds.width : bounds.width - ceil(total.size().width) - 12
        Draw.rule(at: headingY, from: ceil(title.size().width) + 12, to: end,
                  color: Theme.line, scale: window?.backingScaleFactor ?? 2)
    }

    final class Row: HoverView {
        let day: Day
        let level: Almanac.Level
        let text: String
        var action: (() -> Void)?
        private(set) var lines: [String] = []
        private var limit = 0
        private var spacing: CGFloat = 0
        private var center: CGFloat = 0
        private var inset: CGFloat { level == .days ? 0 : 82 }

        init(day: Day, text: String, level: Almanac.Level) {
            self.day = day
            self.text = text
            self.level = level
            super.init(frame: .zero)
            if #available(macOS 14.0, *) { clipsToBounds = true }
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
        }
        required init?(coder: NSCoder) { fatalError() }

        func place(at y: CGFloat, width: CGFloat, lineLimit: Int, spacing: CGFloat, rowHeight: CGFloat) {
            if width != frame.width || lineLimit != limit {
                lines = CalendarPreview.wrap(text, width: width - inset, limit: lineLimit)
                limit = lineLimit
            }
            self.spacing = spacing
            center = floor(rowHeight / 2)
            frame = NSRect(x: 0, y: y, width: width, height: rowHeight + CGFloat(lines.count - 1) * spacing)
            needsDisplay = true
        }

        override func accessibilityLabel() -> String? { tr("openEntry", day.title, lines.joined(separator: " ")) }
        override func accessibilityPerformPress() -> Bool { action?(); return true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
        override func mouseDown(with event: NSEvent) { action?() }

        override func draw(_ dirtyRect: NSRect) {
            let label = isHovering ? Theme.accent : Theme.muted
            if level != .days {
                let date = level == .years ? day.shortTitle() : LocalizedDate.day.string(from: day.noon)
                Draw.draw(Draw.text(date, size: 12, color: label, kern: 0.2), leftAlignedAt: 0, centerY: center)
                if level == .months {
                    let weekday = LocalizedDate.shortWeekdays[day.weekday - 1]
                    Draw.draw(Draw.text(weekday, size: 12, color: label, kern: 0.2), leftAlignedAt: 32, centerY: center)
                }
            }
            for (index, line) in lines.enumerated() {
                let ink = Draw.text(line, size: 14, color: isHovering ? Theme.accent : Theme.ink, kern: 0.25)
                let y = center + CGFloat(index) * spacing
                Draw.draw(ink, leftAlignedAt: inset, centerY: y)
                if isHovering {
                    Draw.rule(at: y + 10, from: inset, to: inset + ink.size().width,
                              color: Theme.line, scale: window?.backingScaleFactor ?? 2)
                }
            }
        }
    }
}
