import AppKit

/// The calendar does not drop down over the page: it takes the page's place. The date line
/// becomes its title with its steps after it, the words give way to the grid, and choosing a day
/// brings the words back.
/// One surface, three levels: days, months, years. Clicking the title steps down a level;
/// choosing something steps back up.
final class Almanac {
    enum Level { case days, months, years }

    fileprivate static let weekdays = LocalizedDate.gridWeekdays
    static let weekdayRow: CGFloat = 28

    let grid = AlmanacGrid()
    let title = TextButton("")
    let previous = IconButton(.chevronLeft)
    let next = IconButton(.chevronRight)

    var today: Day = Clock.today() {
        didSet {
            month = min(month, Month(today))
            refresh()
        }
    }
    /// Days that have an entry.
    var written: Set<Day> = [] {
        didSet {
            if written != oldValue { grid.clearHover() }
            grid.needsDisplay = true
        }
    }
    /// The day on screen.
    var selected: Day? = nil { didSet { grid.needsDisplay = true } }
    var onPick: ((Day) -> Void)?
    /// The grid changed shape, so the page has to lay itself out again.
    var onChanged: (() -> Void)?
    var onCancel: (() -> Void)?

    private(set) var level: Level = .days
    private(set) var month: Month
    /// The first of the ten years shown at once.
    private(set) var decade = 2020

    init() {
        month = Month(today)
        grid.almanac = self
        for view in [grid, title, previous, next] as [NSView] { view.isHidden = true }
        // Set like the date it stands in for, so the line reads the same either way.
        title.size = 12
        title.kern = Face.kern(0.09, of: 12)
        title.color = Theme.muted
        title.hoverColor = Theme.ink
        previous.frame = NSRect(x: 0, y: 0, width: 22, height: 22)
        next.frame = NSRect(x: 0, y: 0, width: 22, height: 22)
        previous.action = { [weak self] in self?.step(-1) }
        next.action = { [weak self] in self?.step(1) }
        title.action = { [weak self] in self?.stepDown() }
    }

    func show(_ shown: Bool) {
        if !shown { grid.clearHover() }
        for view in [grid, title, previous, next] as [NSView] { view.isHidden = !shown }
    }

    /// The grid alone. The title and its steps stay while a search's results stand in its place.
    func showGrid(_ shown: Bool) {
        if !shown { grid.clearHover() }
        grid.isHidden = !shown
    }

    /// Shows one month in particular, as a search that names it asks.
    func show(_ month: Month) {
        self.month = month
        level = .days
        refresh()
    }

    /// Shows the months of one year. The month looked at stays unless it is ahead of today.
    func show(year: Int) {
        month = year == today.year ? currentMonth : Month(year: year, ordinal: min(month.ordinal, 12))
        level = .months
        refresh()
    }

    func showToday() { show(currentMonth) }

    /// Whether today is in view at this level.
    var showsToday: Bool {
        switch level {
        case .days: return month == currentMonth
        case .months: return month.year == today.year
        case .years: return decade == (today.year / 10) * 10
        }
    }

    /// An excerpt can lead back to the month or year it came from.
    func open(on day: Day, level: Level = .days) {
        month = Month(day)
        self.level = level
        decade = (day.year / 10) * 10
        refresh()
    }

    // MARK: - Moving around

    private var currentMonth: Month { Month(today) }
    var canStepBack: Bool {
        switch level {
        case .days: return month > Month(year: 1, ordinal: 1)
        case .months: return month.year > 1
        case .years: return decade > 1
        }
    }
    var canStepForward: Bool {
        switch level {
        case .days: return month < currentMonth
        case .months: return month.year < today.year
        case .years: return decade + 10 <= today.year
        }
    }

    func step(_ direction: Int) {
        guard direction < 0 ? canStepBack : canStepForward else { return }
        switch level {
        case .days: month = month.adding(months: direction)
        case .months: month = month.adding(months: 12 * direction)
        case .years: decade = max(1, decade + 10 * direction)
        }
        refresh()
    }

    func stepDown() {
        switch level {
        case .days: level = .months
        case .months:
            level = .years
            decade = (month.year / 10) * 10
        case .years: return
        }
        refresh()
    }

    /// Chooses a cell: a day opens its page, a month or a year steps back down towards the days.
    func choose(_ index: Int) {
        guard !isFuture(index) else { return }
        switch level {
        case .days:
            if let day = dayAt(index) { onPick?(day) }
        case .months:
            month = Month(year: month.year, ordinal: index + 1)
            level = .days
            refresh()
        case .years:
            let year = decade + index
            // Coming back up, land on the month being looked at, or on today's if that is ahead.
            month = year == today.year ? currentMonth : Month(year: year, ordinal: month.ordinal)
            level = .months
            refresh()
        }
    }

    private func refresh() {
        grid.clearHover()
        switch level {
        case .days:
            title.text = month.title
            previous.label = tr("prevMonth")
            next.label = tr("nextMonth")
        case .months:
            title.text = Day(year: month.year, month: 1, day: 1).yearTitle
            previous.label = tr("prevYear")
            next.label = tr("nextYear")
        case .years:
            title.text = "\(decade) – \(decade + 9)"
            previous.label = tr("prevDecade")
            next.label = tr("nextDecade")
        }
        previous.isEnabled = canStepBack
        next.isEnabled = canStepForward
        // At the widest level there is nothing further to step down to, so the title rests.
        title.hoverColor = level == .years ? Theme.muted : Theme.ink
        grid.needsDisplay = true
        onChanged?()
    }

    // MARK: - Geometry

    /// Leave room for the excerpt even in a short window. The grid never changes size on hover.
    func height(available: CGFloat) -> CGFloat {
        let rows = CGFloat(rowCount)
        if level == .days {
            return top + rows * min(44, max(30, floor((available - top - 100) / rows)))
        }
        return rows * min(52, max(38, floor((available - 224) / rows)))
    }

    func index(of day: Day) -> Int {
        switch level {
        case .days: return month.leadingGaps + day.day - 1
        case .months: return day.month - 1
        case .years: return day.year - decade
        }
    }

    private var rowCount: Int {
        level == .days ? Int(ceil(Double(month.leadingGaps + month.dayCount) / 7)) : 2
    }
    private var columns: Int { level == .days ? 7 : level == .months ? 6 : 5 }
    fileprivate var count: Int { level == .days ? month.leadingGaps + month.dayCount : level == .months ? 12 : 10 }
    private var rowHeight: CGFloat { (grid.bounds.height - top) / CGFloat(rowCount) }
    private var top: CGFloat { level == .days ? Almanac.weekdayRow : 0 }

    func rect(_ index: Int, width: CGFloat) -> NSRect {
        let cell = width / CGFloat(columns)
        return NSRect(x: CGFloat(index % columns) * cell, y: top + CGFloat(index / columns) * rowHeight, width: cell, height: rowHeight)
    }

    /// The cell under `point`, provided it can be chosen.
    fileprivate func pickableCell(at point: NSPoint, width: CGFloat) -> Int? {
        guard width > 0, rowHeight > 0, grid.bounds.contains(point) else { return nil }
        let cell = width / CGFloat(columns)
        let column = Int(point.x / cell)
        let row = Int((point.y - top) / rowHeight)
        guard point.x >= 0, point.y >= top, column < columns, row >= 0 else { return nil }
        let index = row * columns + column
        return index < count && !isFuture(index) ? index : nil
    }

    fileprivate func dayAt(_ index: Int) -> Day? {
        let number = index - month.leadingGaps + 1
        guard (1...month.dayCount).contains(number) else { return nil }
        return Day(year: month.year, month: month.ordinal, day: number)
    }

    /// Whether the cell names something that has not come yet. Such cells stay quiet.
    fileprivate func isFuture(_ index: Int) -> Bool {
        switch level {
        case .days: return dayAt(index).map { $0 > today } ?? true
        case .months: return Month(year: month.year, ordinal: index + 1) > currentMonth
        case .years: return decade + index > today.year
        }
    }

    fileprivate func label(_ index: Int) -> (text: String, isToday: Bool) {
        switch level {
        case .days:
            let day = dayAt(index)!
            return (String(day.day), day == today)
        case .months:
            return (LocalizedDate.shortMonths[index], month.year == today.year && index + 1 == today.month)
        case .years:
            return (String(decade + index), decade + index == today.year)
        }
    }

    fileprivate func hasEntries(_ index: Int) -> Bool {
        switch level {
        case .days: return dayAt(index).map { $0 <= today && written.contains($0) } ?? false
        case .months: return written.contains { $0.year == month.year && $0.month == index + 1 && $0 <= today }
        case .years: return written.contains { $0.year == decade + index && $0 <= today }
        }
    }

    struct Selection {
        let level: Level
        let days: [Day]
        let count: Int
    }

    /// Choose dates from the index first. Reading the bodies costs at most one file per row.
    func selection(at index: Int) -> Selection? {
        guard (0..<count).contains(index), !isFuture(index) else { return nil }
        switch level {
        case .days:
            guard let day = dayAt(index), written.contains(day) else { return nil }
            return Selection(level: level, days: [day], count: 1)
        case .months:
            let days = written.filter { $0.year == month.year && $0.month == index + 1 && $0 <= today }.sorted()
            guard let first = days.first, let last = days.last else { return nil }
            // Take the beginning, middle and end of the time actually covered by the entries.
            if days.count <= 3 { return Selection(level: level, days: days, count: days.count) }
            let sum = first.day + last.day
            let middle = days.dropFirst().dropLast().min { abs(2 * $0.day - sum) < abs(2 * $1.day - sum) }!
            return Selection(level: level, days: [first, middle, last], count: days.count)
        case .years:
            let year = decade + index
            let days = written.filter { $0.year == year && $0 <= today }.sorted()
            guard !days.isEmpty else { return nil }
            let quarters = Dictionary(grouping: days) { ($0.month - 1) / 3 }
            let samples = (0..<4).compactMap { quarter -> Day? in
                let middle = Day(year: year, month: quarter * 3 + 2, day: 15)
                return quarters[quarter]?.min { abs($0.distance(to: middle)) < abs($1.distance(to: middle)) }
            }
            return Selection(level: level, days: samples, count: days.count)
        }
    }
}

/// The grid itself. It takes the keyboard while the calendar is open: the arrows move, Escape leaves.
final class AlmanacGrid: NSView {
    fileprivate weak var almanac: Almanac?
    let preview = CalendarPreview()
    private var pointer: NSPoint?
    private var hover: Int? { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init() {
        super.init(frame: .zero)
        if #available(macOS 14.0, *) { clipsToBounds = true }
        setAccessibilityElement(true)
        setAccessibilityRole(.grid)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking = tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    private func cell(at point: NSPoint) -> Int? {
        almanac?.pickableCell(at: point, width: bounds.width)
    }

    func clearHover() {
        pointer = nil
        hover = nil
        preview.dismiss()
    }

    func restore(_ day: Day, scrollY: CGFloat) {
        guard let almanac else { return }
        let index = almanac.index(of: day)
        preview.schedule(almanac.selection(at: index), after: 0, scrollY: scrollY)
    }

    override func mouseMoved(with event: NSEvent) {
        guard !isHidden, let almanac else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        let approaching = !preview.isHidden && headingToPreview(from: pointer, to: point)
        pointer = point
        let index = cell(at: point)
        // A slow crossing can spend longer in a cell than the delay. Start counting
        // from the last movement toward the link, not from entry into the cell.
        let crossing = approaching && preview.isPending
        let dismiss = index == nil && !preview.isHidden && !preview.isPending
        guard hover != index || crossing || dismiss else { return }
        hover = index
        if let index, index == preview.activeDay.map(almanac.index(of:)) {
            preview.cancelPending()
            return
        }
        let selection = index.flatMap { almanac.selection(at: $0) }
        if selection == nil && preview.isHidden { preview.cancelPending(); return }
        let delay: TimeInterval
        if selection == nil { delay = 0.26 }
        else if approaching { delay = 0.12 }
        else { delay = 0 }
        preview.schedule(selection, after: delay)
    }

    private func headingToPreview(from start: NSPoint?, to end: NSPoint) -> Bool {
        guard let start, end.y > start.y else { return false }
        // Project the pointer’s path to the bottom edge of the grid, above the links.
        let exitX = end.x + (end.x - start.x) * (bounds.maxY - end.y) / (end.y - start.y)
        return (bounds.minX...bounds.maxX).contains(exitX)
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseExited(with event: NSEvent) {
        // Crossing the space below the grid must not take away the link under the pointer.
        pointer = nil
        hover = nil
        preview.cancelPending()
    }

    override func mouseDown(with event: NSEvent) {
        clearHover()
        guard let index = cell(at: convert(event.locationInWindow, from: nil)) else { return }
        almanac?.choose(index)
    }

    override func keyDown(with event: NSEvent) {
        guard let almanac = almanac else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 123: almanac.step(-1)
        case 124: almanac.step(1)
        case 53: almanac.onCancel?()
        default: super.keyDown(with: event)
        }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let almanac = almanac else { return }
        if almanac.level == .days {
            for (column, name) in Almanac.weekdays.enumerated() {
                Draw.draw(Draw.text(name, size: 10, color: Theme.muted),
                          centeredIn: NSRect(x: CGFloat(column) * bounds.width / 7, y: 0, width: bounds.width / 7, height: Almanac.weekdayRow))
            }
        }
        let highlighted = hover ?? preview.activeDay.map(almanac.index(of:))
        for index in 0..<almanac.count {
            // The slots before the first day of the month hold nothing.
            if almanac.level == .days, almanac.dayAt(index) == nil { continue }
            let rect = almanac.rect(index, width: bounds.width)
            let label = almanac.label(index)
            let state = Cell(text: label.text, isToday: label.isToday, isFuture: almanac.isFuture(index), hasEntries: almanac.hasEntries(index),
                             hovering: highlighted == index)
            if almanac.level == .days {
                drawDay(rect, state, selected: almanac.dayAt(index) == almanac.selected)
            } else {
                drawWide(rect, state)
            }
        }
    }

    private struct Cell {
        let text: String
        let isToday: Bool
        let isFuture: Bool
        let hasEntries: Bool
        let hovering: Bool
    }

    private var scale: CGFloat { window?.backingScaleFactor ?? 2 }

    private func drawDay(_ cell: NSRect, _ cellState: Cell, selected: Bool) {
        let scale = self.scale
        let side = min(36, cell.width - 8, cell.height - 2)
        let square = NSRect(x: Draw.align(cell.midX - side / 2, scale: scale), y: Draw.align(cell.midY - side / 2, scale: scale),
                            width: side, height: side)
        // Colour tells the time: faint for what has not come, accent for today, ink for what has
        // been written and muted for what has not. The little square says whether anything was.
        var tint = Theme.ink
        if cellState.isToday {
            Theme.accent.setFill()
            square.fill()
            tint = Theme.paper
        } else {
            if selected {
                Theme.wash.setFill()
                square.fill()
            } else if cellState.hovering {
                Theme.wash.withAlphaComponent(0.55).setFill()
                square.fill()
            }
            if cellState.isFuture {
                tint = Theme.ink.withAlphaComponent(0.22)
            } else if !cellState.hasEntries, !selected, !cellState.hovering {
                tint = Theme.muted
            }
        }
        // A day with words on it also carries its number in bold.
        Draw.draw(Draw.text(cellState.text, size: 13, color: tint, bold: cellState.hasEntries), centeredIn: square)
        if cellState.hasEntries {
            (cellState.isToday ? Theme.paper : Theme.accent).setFill()
            NSRect(x: square.midX + 8, y: square.midY + 8, width: 4, height: 4).fill()
        }
    }

    private func drawWide(_ cell: NSRect, _ cellState: Cell) {
        let scale = self.scale
        let label = Draw.text(cellState.text, size: 13, color: Theme.ink, bold: cellState.hasEntries)
        let room = ceil(label.size().width) + 28
        let box = NSRect(x: Draw.align(cell.midX - room / 2, scale: scale), y: Draw.align(cell.midY - 15, scale: scale), width: room, height: 30)
        var tint = Theme.ink
        if cellState.isToday {
            Theme.accent.setFill()
            box.fill()
            tint = Theme.paper
        } else if cellState.hovering {
            Theme.wash.withAlphaComponent(0.55).setFill()
            box.fill()
        }
        if cellState.isFuture {
            tint = Theme.ink.withAlphaComponent(0.22)
        } else if !cellState.hasEntries, !cellState.hovering {
            tint = Theme.muted
        }
        let text = NSMutableAttributedString(attributedString: label)
        text.addAttribute(.foregroundColor, value: tint, range: NSRange(location: 0, length: text.length))
        Draw.draw(text, centeredIn: box)
        if cellState.hasEntries {
            (cellState.isToday ? Theme.paper : Theme.accent).setFill()
            NSRect(x: box.maxX - 10, y: box.midY - 2, width: 4, height: 4).fill()
        }
    }
}
