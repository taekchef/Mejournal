import AppKit

/// The date at the top of the page, and the way into the calendar. It carries nothing but its
/// words: the only sign that it can be clicked is that it darkens under the pointer.
final class DateButton: HoverView {
    var date = Day(year: 2000, month: 1, day: 1) {
        didSet {
            rendered = nil
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    private var rendered: NSAttributedString?
    // The steps stay under the pointer even when a month or day loses a digit.
    private static let fullDateWidth: CGFloat = (1...12).flatMap { month in
        (20...26).map { day in
            let title = Day(year: 2000, month: month, day: day).title
            return ceil(label(title).size().width)
        }
    }.max() ?? 0

    private static func label(_ text: String) -> NSAttributedString {
        Draw.text(text, size: 12, color: Theme.muted, kern: Face.kern(LocalizedDate.chinese ? 0.09 : 0.035, of: 12))
    }

    override var intrinsicContentSize: NSSize {
        let size = title.size()
        return NSSize(width: max(Self.fullDateWidth, ceil(size.width)), height: ceil(size.height))
    }

    private var title: NSAttributedString {
        if let rendered = rendered { return rendered }
        let made = Self.label(date.title)
        rendered = made
        return made
    }

    private var tint: NSColor { isHovering ? Theme.ink : Theme.muted }

    override func draw(_ dirtyRect: NSRect) {
        let string = NSMutableAttributedString(attributedString: title)
        string.addAttribute(.foregroundColor, value: tint, range: NSRange(location: 0, length: string.length))
        string.draw(at: .zero)
    }

    override func mouseDown(with event: NSEvent) { action?() }

    var action: (() -> Void)?

    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { tr("openCalendar") }
    override func accessibilityPerformPress() -> Bool {
        action?()
        return true
    }
}

/// The first line of a page: its date, and the steps to the days beside it. The steps are not
/// seen until the pointer rests on this line, and the date never moves to make room for them.
final class DayHeader: NSView {
    let previous = IconButton(.chevronLeft)
    let dateButton = DateButton()
    let next = IconButton(.chevronRight)
    /// Asked for the day `step` days from the one on screen.
    var onDay: ((Int) -> Void)?
    /// Whether the pointer is resting on the line. That, and only that, shows the steps.
    var isResting = false {
        didSet {
            guard isResting != oldValue else { return }
            for arrow in [previous, next] { arrow.alphaValue = isResting ? 1 : 0 }
        }
    }
    private var area: NSTrackingArea?

    override var isFlipped: Bool { true }

    /// No word of the pointer comes while the line is away, so the steps go with it, and on its
    /// return the pointer is asked for: it may be resting there already.
    override var isHidden: Bool {
        didSet {
            guard isHidden != oldValue else { return }
            isResting = isHidden ? false : underPointer
        }
    }

    /// The line, with a little room above and below so that the pointer is not let go between the
    /// date and its taller steps.
    private var restingRect: NSRect { NSRect(x: 0, y: -4, width: bounds.width, height: bounds.height + 8) }

    private var underPointer: Bool {
        guard let window = window, !isHiddenOrHasHiddenAncestor else { return false }
        return NSMouseInRect(window.mouseLocationOutsideOfEventStream, convert(restingRect, to: nil), false)
    }

    init() {
        super.init(frame: .zero)
        for view in [dateButton, previous, next] as [NSView] { addSubview(view) }
        previous.label = tr("prevDay")
        next.label = tr("nextDay")
        previous.action = { [weak self] in self?.onDay?(-1) }
        next.action = { [weak self] in self?.onDay?(1) }
        previous.frame = NSRect(x: 0, y: 0, width: 22, height: 22)
        next.frame = NSRect(x: 0, y: 0, width: 22, height: 22)
        previous.alphaValue = 0
        next.alphaValue = 0
    }

    required init?(coder: NSCoder) { fatalError() }

    /// How wide the line is: the date, a little room, then the two steps.
    var fittingWidth: CGFloat { ceil(dateButton.intrinsicContentSize.width) + 10 + 22 + 2 + 22 }

    override func layout() {
        super.layout()
        // The date stands still where the words begin and the steps follow it. They are taller
        // than the line, so they reach a little above and below it rather than making it taller.
        dateButton.frame = NSRect(x: 0, y: 0, width: ceil(dateButton.intrinsicContentSize.width), height: bounds.height)
        previous.frame.origin = NSPoint(x: ceil(dateButton.frame.maxX) + 10, y: (bounds.height - 22) / 2)
        next.frame.origin = NSPoint(x: previous.frame.maxX + 2, y: previous.frame.minY)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = area { removeTrackingArea(area) }
        let fresh = NSTrackingArea(rect: restingRect, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(fresh)
        area = fresh
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { isResting = true }
    override func mouseExited(with event: NSEvent) { isResting = false }
}

/// One page of paper: the date, the words, and nothing else. Every control on it lines up with
/// the left or the right edge of the text column, and none of it has a box around it. The
/// calendar never floats over the page: while it is open it takes the page's place, and so do
/// the results of a search. The first line is shaped the same either way, title then steps, so
/// the title stands still when the calendar opens. On the page the steps go a day at a time and
/// wait for the pointer; in the calendar a month at a time, always in view.
///
/// A page carries no mark of any kind. What can be known about it is told by its own words, to
/// the pointer, or by what happens.
final class SheetView: NSView {
    enum Mode { case page, calendar }

    static let textWidth: CGFloat = 572
    static let topInset: CGFloat = 84
    static let afterDate: CGFloat = 37
    static let bottomInset: CGFloat = 126
    /// What a day with nothing on it says: today in its own words, any other day in its.
    /// It is shown, and never stored.
    static func idleWords(for day: Day, today: Day) -> String { day == today ? tr("quietToday") : tr("quietPast") }

    let dayHeader = DayHeader()
    var dateButton: DateButton { dayHeader.dateButton }
    var previousDay: IconButton { dayHeader.previous }
    var nextDay: IconButton { dayHeader.next }
    /// Brings today back, from another day or from another month.
    private static let actionWidth = [tr("today"), tr("thisMonth")].map {
        ceil(Draw.text($0, size: 12, color: Theme.accent, kern: Face.kern(0.05, of: 12)).size().width) + 6
    }.max()!
    let todayButton = TextButton("")
    let returnButton = TextButton(tr("backCalendar"))
    let search = SearchControl()
    let almanac = Almanac()
    /// What an empty page shows while it is open for writing. It only paints.
    let placeholder = PlaceholderView.page
    let editor = Editor(width: SheetView.textWidth)
    let results = NSScrollView()
    let resultsList = ResultsList()

    var mode: Mode = .page {
        didSet {
            guard mode != oldValue else { return }
            showMode()
            layoutNow()
        }
    }
    /// Whether the search box is in play on the page itself, stepping through hits.
    var isSearching = false {
        didSet {
            guard isSearching != oldValue else { return }
            showMode()
            layoutNow()
        }
    }
    /// Whether a search has said something. Its results stand where the calendar's grid was.
    var showsResults = false {
        didSet {
            guard showsResults != oldValue else { return }
            showMode()
            layoutNow()
        }
    }

    // Dates, the calendar and every entry share one origin. Notes may shorten
    // the lines on the right, but never recenter the page around a narrower sheet.
    var showsNotes = false {
        didSet { if oldValue != showsNotes { needsLayout = true } }
    }

    var columnInset: CGFloat { max(17, (bounds.width - SheetView.textWidth) / 2) }

    private var viewport: CGFloat { enclosingScrollView?.contentSize.height ?? bounds.height }
    // Compress the blank space, never the type. The header stays put as excerpts change.
    private var compression: CGFloat { mode == .calendar || isSearching ? min(1, max(0, (480 - viewport) / 120)) : 0 }
    private var topInset: CGFloat { SheetView.topInset - (46 * compression).rounded() }

    /// Where the words start, under the date.
    var textTop: CGFloat {
        topInset + ceil(dateButton.intrinsicContentSize.height) + SheetView.afterDate - (25 * compression).rounded()
    }

    /// Where the text column starts, in the page's own coordinates.
    var textLeft: CGFloat { editor.frame.minX }

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 660, height: 600))
        // In order, so that what comes later lies over what came before.
        for view in [dayHeader, todayButton, returnButton, search, almanac.grid, almanac.grid.preview, almanac.title, almanac.previous, almanac.next,
                     editor, placeholder, results] as [NSView] {
            addSubview(view)
            view.autoresizingMask = []
        }
        results.drawsBackground = false
        results.hasVerticalScroller = true
        results.autohidesScrollers = true
        results.horizontalScrollElasticity = .none
        results.automaticallyAdjustsContentInsets = false
        results.scrollerStyle = .overlay
        results.documentView = resultsList

        for button in [todayButton, returnButton] {
            button.kern = Face.kern(0.05, of: 12)
            button.color = Theme.accent
            button.hoverColor = Theme.ink
            button.paddingX = 3
            button.paddingY = 4
        }
        returnButton.isHidden = true
        todayButton.action = { [weak self] in self?.onToday?() }
        dayHeader.onDay = { [weak self] step in self?.onDay?(step) }
        showMode()
    }

    required init?(coder: NSCoder) { fatalError() }

    var onToday: (() -> Void)?
    /// Asked for the day `step` days from the one on screen.
    var onDay: ((Int) -> Void)?
    /// A click on the paper itself, in the page's coordinates.
    var onClick: ((NSPoint) -> Void)?
    /// Overlays are positioned by the controller; the sheet only tells them when it moves.
    var onLayout: (() -> Void)?

    private func showMode() {
        let calendar = mode == .calendar
        todayButton.text = calendar ? tr("thisMonth") : tr("today")
        dayHeader.isHidden = calendar
        almanac.show(calendar)
        // The results stand where the grid was; the grid itself must be gone from under them.
        almanac.showGrid(calendar && !showsResults)
        results.isHidden = !(calendar && showsResults)
        // The search box belongs to the calendar, and stays on the page only while it is in use.
        search.isHidden = !(calendar || isSearching)
        editor.isHidden = calendar
        // Whether the empty page's words show is decided again with every layout.
        placeholder.isHidden = true
    }

    private var scale: CGFloat { window?.backingScaleFactor ?? 2 }
    private func aligned(_ value: CGFloat) -> CGFloat { Draw.align(value, scale: scale) }

    /// Lays the page out now, and again when the window next draws.
    private func layoutNow() {
        needsLayout = true
        layoutSubtreeIfNeeded()
        onLayout?()
    }

    /// Height the page needs to show everything it holds, before it is stretched to the window.
    var preferredHeight: CGFloat {
        let body: CGFloat
        switch mode {
        case .calendar:
            if !showsResults {
                let grid = almanac.grid
                return (grid.preview.isHidden ? grid.frame.maxY : grid.preview.frame.maxY) + 10
            }
            body = min(ceil(resultsList.fittingHeight), ResultsList.maxHeight)
        case .page:
            if let manager = editor.layoutManager, let container = editor.textContainer {
                manager.ensureLayout(for: container)
                body = ceil(max(manager.usedRect(for: container).maxY, manager.extraLineFragmentRect.maxY))
            } else { body = 0 }
        }
        return textTop + body + SheetView.bottomInset
    }

    override func layout() {
        // The column is centred with at least the usual margin; only a narrow window squeezes it.
        let width = bounds.width
        let inset = columnInset
        let left = aligned(inset)
        let right = aligned(width - inset)
        let column = right - left
        let dateSize = dateButton.intrinsicContentSize
        // Everything in the first line hangs from the middle of where the date is.
        let middle = topInset + ceil(dateSize.height) / 2
        func put(_ control: NSView, at x: CGFloat, width: CGFloat? = nil) {
            let size = control.intrinsicContentSize
            control.frame = NSRect(x: aligned(x), y: aligned(middle - ceil(size.height) / 2), width: width ?? ceil(size.width), height: ceil(size.height))
        }

        // On the left: the date or the calendar's title, where the words begin, with the steps
        // after it. The left edge is one straight line down the page.
        if mode == .page {
            dayHeader.frame = NSRect(x: left, y: aligned(topInset), width: ceil(dayHeader.fittingWidth), height: ceil(dateSize.height))
        } else {
            put(almanac.title, at: left)
            put(almanac.previous, at: almanac.title.frame.maxX + 10)
            put(almanac.next, at: almanac.previous.frame.maxX + 2)
        }

        // The return action belongs with the date controls, away from the notes.
        let gap: CGFloat = 12
        if !todayButton.isHidden {
            let stepsEnd = mode == .page ? dayHeader.frame.maxX : almanac.next.frame.maxX
            put(todayButton, at: stepsEnd + gap)
        }
        if !returnButton.isHidden {
            put(returnButton, at: right - ceil(returnButton.intrinsicContentSize.width))
        }
        // Reserve the full date and action even when hidden, so searching
        // across days keeps the field and its controls in place.
        if !search.isHidden {
            let room = column - dayHeader.fittingWidth - Self.actionWidth - 2 * gap
            let fieldWidth = min(search.intrinsicContentSize.width, room)
            put(search, at: right - fieldWidth, width: fieldWidth)
        }

        let top = textTop
        switch mode {
        case .calendar:
            if showsResults {
                let full = ceil(resultsList.fittingHeight)
                let height = min(full, ResultsList.maxHeight)
                results.frame = NSRect(x: left, y: top, width: column, height: height)
                resultsList.frame = NSRect(x: 0, y: 0, width: column, height: max(full, height))
            } else {
                let height = almanac.height(available: viewport - top)
                almanac.grid.frame = NSRect(x: left, y: top, width: column, height: height)
                almanac.grid.preview.place(below: almanac.grid.frame, viewport: viewport)
            }
        case .page:
            let fitting = ceil(editor.fittingSize.height)
            let height = max(fitting, bounds.height - top)
            // Leave the trigger outside the editing surface even at the minimum width.
            let trailing = max(inset, showsNotes ? NotesPanel.width + 32 : 44)
            let bodyWidth = aligned(width - trailing) - left
            let frame = NSRect(x: left, y: top, width: bodyWidth, height: height)
            if editor.frame != frame { editor.frame = frame }
            // A day with nothing on it says so, for as long as it can be written on.
            placeholder.frame = NSRect(x: left, y: top, width: bodyWidth, height: Face.lineHeight)
            placeholder.isHidden = !editor.isEditable || !RichText.isEmpty(editor.attributedString())
        }
        onLayout?()
    }

    /// The things on the page that are laid over one another, named in pairs. There should be none.
    func overlaps() -> [String] {
        let parts: [(String, NSView)] = [("day ‹", previousDay), ("date", dateButton), ("day ›", nextDay), ("today", todayButton),
                                         ("search", search), ("month ‹", almanac.previous), ("title", almanac.title), ("month ›", almanac.next),
                                         ("grid", almanac.grid), ("excerpt", almanac.grid.preview), ("return", returnButton), ("results", results), ("editor", editor), ("idle words", placeholder)]
        let shown = parts.filter { !$0.1.isHiddenOrHasHiddenAncestor }
        var pairs: [String] = []
        for a in shown.indices {
            for b in shown.indices where b > a {
                let first = shown[a].1.convert(shown[a].1.bounds, to: self)
                let second = shown[b].1.convert(shown[b].1.bounds, to: self)
                // A view that has never been placed is not on the page yet. The idle words are
                // meant to stand on the paper, which is empty under them.
                let meant = [shown[a].0, shown[b].0].sorted().joined(separator: "/") == "editor/idle words"
                if !meant, !first.isEmpty, !second.isEmpty, first.intersects(second) { pairs.append("\(shown[a].0) over \(shown[b].0)") }
            }
        }
        return pairs
    }

    /// Controls of the first line that do not lie between the two edges of the text column.
    /// A control pushed past the right edge overlaps nothing, so `overlaps()` would not see it.
    func strays() -> [String] {
        let inset = columnInset
        let line: [(String, NSView)] = [("day ‹", previousDay), ("date", dateButton), ("day ›", nextDay), ("today", todayButton),
                                        ("search", search), ("return", returnButton), ("month ‹", almanac.previous), ("title", almanac.title), ("month ›", almanac.next)]
        return line.compactMap { name, view in
            guard !view.isHiddenOrHasHiddenAncestor, !view.frame.isEmpty else { return nil }
            let frame = view.convert(view.bounds, to: self)
            // The steps by the date reach a little above and below the line, never past its ends.
            let inside = frame.minX >= inset - 0.5 && frame.maxX <= aligned(bounds.width - inset) + 0.5
            return inside ? nil : name
        }
    }

    override func mouseDown(with event: NSEvent) {
        onClick?(convert(event.locationInWindow, from: nil))
    }
}

/// The whole window: the page and any notes in its right margin.
final class PageView: NSView {
    let scroll = NSScrollView()
    let document = FlippedView()
    let sheet = SheetView()
    let notes = NotesPanel()
    let lines = NotesLinesView()

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: 680))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.horizontalScrollElasticity = .none
        scroll.verticalScrollElasticity = .automatic
        scroll.automaticallyAdjustsContentInsets = false
        scroll.scrollerStyle = .overlay
        scroll.documentView = document
        addSubview(scroll)
        for view in [sheet, notes, lines] as [NSView] { document.addSubview(view) }
        // Tracking the page, including the gap and the button, avoids a fragile leave timer.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved,
                                                            .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
                                               name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        notes.isHidden = true
        lines.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        Theme.paper.setFill()
        dirtyRect.fill()
        if !hasDrawn {
            hasDrawn = true
            onFirstDraw?()
        }
    }

    override func layout() {
        scroll.frame = bounds
        let visible = scroll.contentView.bounds.size
        let margin = notes.isHidden ? 0 : NotesPanel.width
        sheet.showsNotes = !notes.isHidden
        // Measure at the new width first. Text wraps differently when the margin appears.
        if sheet.frame.width != visible.width {
            sheet.frame.size.width = visible.width
            sheet.needsLayout = true
        }
        sheet.layoutSubtreeIfNeeded()
        let paperHeight = max(sheet.preferredHeight, visible.height)
        let frame = NSRect(x: 0, y: 0, width: visible.width, height: paperHeight)
        if sheet.frame != frame {
            sheet.frame = frame
            sheet.needsLayout = true
            sheet.layoutSubtreeIfNeeded()
        }
        // Use spare paper beside the text first. Keep the heading out of the
        // date and search row when the margin has to start below that row.
        let edge = notes.isHidden ? visible.width : min(visible.width - margin, sheet.editor.frame.maxX + 44)
        notes.compact = sheet.columnInset < margin
        notes.frame = NSRect(x: edge, y: 0, width: margin, height: paperHeight)
        lines.isHidden = margin == 0
        onLayoutNotes?()
        let height = margin == 0 ? paperHeight : max(paperHeight, notes.requiredHeight)
        notes.frame.size.height = height
        let size = NSSize(width: visible.width, height: height)
        if document.frame.size != size { document.frame.size = size }
        lines.frame = document.bounds
    }

    override func setFrameSize(_ newSize: NSSize) {
        if newSize != frame.size { sheet.needsLayout = true }
        super.setFrameSize(newSize)
        needsLayout = true
    }

    func layoutNow() {
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    var onLayoutNotes: (() -> Void)?
    var onHover: ((NSPoint?) -> Void)?
    var onFirstDraw: (() -> Void)?
    private var hasDrawn = false

    override func mouseMoved(with event: NSEvent) {
        onHover?(document.convert(event.locationInWindow, from: nil))
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) {
        sheet.almanac.grid.clearHover()
        onHover?(nil)
    }
    @objc private func scrolled() { onHover?(nil) }
}
