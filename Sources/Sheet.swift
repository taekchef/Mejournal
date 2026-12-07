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

    override var intrinsicContentSize: NSSize {
        let size = title.size()
        return NSSize(width: ceil(size.width), height: ceil(size.height))
    }

    private var title: NSAttributedString {
        if let rendered = rendered { return rendered }
        // A wider step before the weekday keeps it from crowding the date.
        let made = Draw.text(date.title.replacingOccurrences(of: " ", with: "  "), size: 12, color: Theme.muted, kern: Face.kern(0.09, of: 12))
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
    override func accessibilityLabel() -> String? { "看日历" }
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
        previous.label = "前一天"
        next.label = "后一天"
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
    /// The narrowest the page can be and still hold everything in its first line: the date with
    /// its steps, the search box, and the way back to today.
    static let leastWidth: CGFloat = 480
    /// What a day with nothing on it says: today in its own words, any other day in its.
    /// It is shown, and never stored.
    static func idleWords(for day: Day, today: Day) -> String { day == today ? "今日无事。" : "这一天无事。" }

    let dayHeader = DayHeader()
    var dateButton: DateButton { dayHeader.dateButton }
    var previousDay: IconButton { dayHeader.previous }
    var nextDay: IconButton { dayHeader.next }
    /// Brings today back, from another day or from another month.
    let returnButton = IconButton(.returnArrow)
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

    /// Where the words start, under the date.
    var textTop: CGFloat {
        SheetView.topInset + ceil(dateButton.intrinsicContentSize.height) + SheetView.afterDate
    }

    /// Where the text column starts, in the page's own coordinates.
    var textLeft: CGFloat { editor.frame.minX }

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 660, height: 600))
        // In order, so that what comes later lies over what came before.
        for view in [dayHeader, returnButton, search, almanac.grid, almanac.title, almanac.previous, almanac.next,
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

        returnButton.frame = NSRect(x: 0, y: 0, width: 22, height: 22)
        returnButton.inset = 0.14
        returnButton.label = "回到今天"
        returnButton.action = { [weak self] in self?.onToday?() }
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
        let inset = max(17, (bounds.width - SheetView.textWidth) / 2)
        let column = bounds.width - 2 * inset
        let body: CGFloat
        switch mode {
        case .calendar:
            body = showsResults ? min(ceil(resultsList.fittingHeight), ResultsList.maxHeight) : almanac.height(forWidth: column)
        case .page:
            body = ceil(editor.fittingSize.height)
        }
        return textTop + body + SheetView.bottomInset
    }

    override func layout() {
        // The column is centred with at least the usual margin; only a narrow window squeezes it.
        let width = bounds.width
        let inset = max(17, (width - SheetView.textWidth) / 2)
        let left = aligned(inset)
        let right = aligned(width - inset)
        let column = right - left
        let dateSize = dateButton.intrinsicContentSize
        // Everything in the first line hangs from the middle of where the date is.
        let middle = SheetView.topInset + ceil(dateSize.height) / 2
        func put(_ control: NSView, at x: CGFloat) {
            let size = control.intrinsicContentSize
            control.frame = NSRect(x: aligned(x), y: aligned(middle - ceil(size.height) / 2), width: ceil(size.width), height: ceil(size.height))
        }

        // On the left: the date or the calendar's title, where the words begin, with the steps
        // after it. The left edge is one straight line down the page.
        if mode == .page {
            dayHeader.frame = NSRect(x: left, y: aligned(SheetView.topInset), width: ceil(dayHeader.fittingWidth), height: ceil(dateSize.height))
        } else {
            put(almanac.title, at: left)
            put(almanac.previous, at: almanac.title.frame.maxX + 10)
            put(almanac.next, at: almanac.previous.frame.maxX + 2)
        }

        // On the right, from the edge inwards: the search box, then the way back to today. The
        // window is never allowed to get narrower than both ends need.
        var parkX = right
        for control in [search, returnButton] as [NSView] where !control.isHidden {
            parkX -= ceil(control.intrinsicContentSize.width)
            put(control, at: parkX)
            parkX -= 12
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
                almanac.grid.frame = NSRect(x: left, y: top, width: column, height: almanac.height(forWidth: column))
            }
        case .page:
            let fitting = ceil(editor.fittingSize.height)
            let height = max(fitting, bounds.height - top)
            let frame = NSRect(x: left, y: top, width: column, height: height)
            if editor.frame != frame { editor.frame = frame }
            // A day with nothing on it says so, for as long as it can be written on.
            placeholder.frame = NSRect(x: left, y: top, width: column, height: Face.lineHeight)
            placeholder.isHidden = !editor.isEditable || !RichText.isEmpty(editor.attributedString())
        }
        onLayout?()
    }

    /// The things on the page that are laid over one another, named in pairs. There should be none.
    func overlaps() -> [String] {
        let parts: [(String, NSView)] = [("day ‹", previousDay), ("date", dateButton), ("day ›", nextDay), ("return", returnButton),
                                         ("search", search), ("month ‹", almanac.previous), ("title", almanac.title), ("month ›", almanac.next),
                                         ("grid", almanac.grid), ("results", results), ("editor", editor), ("idle words", placeholder)]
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
        let inset = max(17, (bounds.width - SheetView.textWidth) / 2)
        let line: [(String, NSView)] = [("day ‹", previousDay), ("date", dateButton), ("day ›", nextDay), ("return", returnButton),
                                        ("search", search), ("month ‹", almanac.previous), ("title", almanac.title), ("month ›", almanac.next)]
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

/// The whole window: the page, and the margin for notes when a past day has any.
final class PageView: NSView {
    let scroll = NSScrollView()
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
        scroll.documentView = sheet
        for view in [scroll, notes, lines] as [NSView] { addSubview(view) }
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
        // The margin for notes is there only when the window is wide enough for the page to keep
        // everything in its first line beside it. Narrower, the page takes the whole width.
        let margin = notes.isHidden || bounds.width < NotesPanel.leastWindowWidth ? 0 : NotesPanel.width
        let content = bounds.width - margin
        scroll.frame = NSRect(x: 0, y: 0, width: content, height: bounds.height)
        notes.frame = NSRect(x: content, y: 0, width: margin, height: bounds.height)
        lines.frame = bounds
        lines.isHidden = margin == 0

        // A scroll view's content must start at the origin, so the sheet fills it and centres
        // the column itself.
        let visible = scroll.contentView.bounds.height
        let height = max(sheet.preferredHeight, visible)
        let frame = NSRect(x: 0, y: 0, width: content, height: height)
        if sheet.frame != frame { sheet.frame = frame }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    func layoutNow() {
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    /// Called whenever the page scrolled or changed size, so margin lines can follow their text.
    var onScroll: (() -> Void)?
    /// Called once, the first time the page is painted.
    var onFirstDraw: (() -> Void)?
    private var hasDrawn = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }

    @objc private func scrolled() { onScroll?() }
}
