import AppKit

/// What a search found, laid out where the calendar's grid was. A day is two lines: its date,
/// then the words on it. A month or a year is one line with a calendar mark. A row is opened by
/// clicking it, or by choosing it with the arrows and pressing Return.
final class ResultsList: NSView {
    /// What a row leads to.
    enum Target: Equatable {
        case day(Day)
        case month(Month)
        case year(Int)
    }

    struct Row {
        let target: Target
        /// The small line over the words: a day.
        let caption: NSAttributedString
        /// The words themselves, or for a month or a year its name.
        let detail: NSAttributedString
        /// A month or a year leads to the calendar, and says so with a mark instead of words.
        var isScope = false
        /// A day with nothing on it that can still be written shows a plus instead of words.
        var offersWriting = false

        var height: CGFloat { isScope ? ResultsList.scopeHeight : ResultsList.rowHeight }
    }

    static let rowHeight: CGFloat = 62
    static let scopeHeight: CGFloat = 48
    /// What fits on the page; anything further scrolls.
    static let maxHeight: CGFloat = 62 * 8

    var rows: [Row] = [] {
        didSet { changed() }
    }
    /// Said on its own when nothing was found.
    var message = "" {
        didSet { changed() }
    }
    /// The list is not the same height as it was.
    var onChanged: (() -> Void)?
    var onOpen: ((Target) -> Void)?
    /// The arrows have moved the choice to another row.
    var onSelect: ((Int) -> Void)?
    private var hovered: Int?
    /// The row the arrows have chosen, if any.
    private(set) var selected: Int?
    /// Where each row starts from the top.
    private(set) var tops: [CGFloat] = []
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.table)
    }

    required init?(coder: NSCoder) { fatalError() }

    var fittingHeight: CGFloat {
        rows.isEmpty ? (message.isEmpty ? 0 : 28) : (tops.last ?? 0) + rows.last!.height
    }

    private func changed() {
        tops = []
        var top: CGFloat = 0
        for row in rows {
            tops.append(top)
            top += row.height
        }
        frame.size.height = fittingHeight
        selected = nil
        needsDisplay = true
        enclosingScrollView?.contentView.setBoundsOrigin(.zero)
        onChanged?()
    }

    /// Moves the choice down or up through the rows, coming back round at the ends.
    func move(_ step: Int) {
        guard !rows.isEmpty else { return }
        let next = selected.map { ($0 + step + rows.count) % rows.count } ?? (step > 0 ? 0 : rows.count - 1)
        guard next != selected else { return }
        selected = next
        needsDisplay = true
        onSelect?(next)
    }

    /// Opens the chosen row, or the first one if the arrows have not chosen any.
    func openSelected() {
        guard !rows.isEmpty else { return }
        onOpen?(rows[selected ?? 0].target)
    }

    // MARK: - Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking = tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    private func row(at point: NSPoint) -> Int? {
        guard point.y >= 0 else { return nil }
        let index = tops.lastIndex { $0 <= point.y }
        return index.map { $0 < rows.count ? $0 : nil } ?? nil
    }

    override func mouseMoved(with event: NSEvent) {
        let index = row(at: convert(event.locationInWindow, from: nil))
        guard index != hovered else { return }
        hovered = index
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard let index = row(at: convert(event.locationInWindow, from: nil)) else { return }
        onOpen?(rows[index].target)
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        for (index, row) in rows.enumerated() {
            let top = tops[index]
            // The whole row is one thing to choose, by pointer or by the arrows.
            if hovered == index || selected == index {
                Theme.wash.setFill()
                NSRect(x: 0, y: top, width: bounds.width, height: row.height).fill()
            }
            if row.isScope {
                Draw.draw(Draw.truncated(row.detail, to: bounds.width - 34), leftAlignedAt: 0, centerY: top + 24)
                Symbol.calendar.stroke(in: NSRect(x: bounds.width - 15, y: top + 17, width: 14, height: 14), color: Theme.muted, width: 1.2)
            } else {
                Draw.draw(row.caption, leftAlignedAt: 0, centerY: top + 14)
                if row.offersWriting {
                    Symbol.plus.stroke(in: NSRect(x: 2, y: top + 35, width: 12, height: 12), color: Theme.muted, width: 1.3)
                }
                if row.detail.length > 0 {
                    Draw.draw(Draw.truncated(row.detail, to: bounds.width - (row.offersWriting ? 22 : 0)), leftAlignedAt: row.offersWriting ? 22 : 0, centerY: top + 41)
                }
            }
        }
        if rows.isEmpty, !message.isEmpty {
            Draw.draw(Draw.text(message, size: 14, color: Theme.muted), leftAlignedAt: 0, centerY: 14)
        }
    }
}
