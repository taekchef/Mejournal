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

/// One page of paper: the date, the words, and nothing else. Every control on it lines up with
/// the left or the right edge of the text column. The calendar never floats over the page: while
/// it is open it takes the page's place, and so do the results of a search. A page carries no
/// mark of any kind: what can be known about it is told to the pointer, or by what happens.
///
/// The first line is shaped the same either way, ‹ title ›, so the title stands still when the
/// calendar opens. On the page the steps go a day at a time; in the calendar a month at a time.
final class SheetView: NSView {
    enum Mode { case page, calendar }

    static let textWidth: CGFloat = 572
    static let topInset: CGFloat = 84
    static let afterDate: CGFloat = 37
    static let bottomInset: CGFloat = 126
    /// The narrowest the page can be and still hold everything in its first line.
    static let leastWidth: CGFloat = 460

    /// Step to the day before and the day after.
    let previousDay = IconButton(.chevronLeft)
    let nextDay = IconButton(.chevronRight)
    let dateButton = DateButton()
    let todayButton = TextButton("今天")
    let search = SearchControl()
    let almanac = Almanac()
    /// Offers to write a day that went by unwritten.
    let writeLate = TextButton("补写这一天")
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
    /// Whether the day on screen is one that went by unwritten, so that writing it is offered.
    var offersLateWrite = false {
        didSet {
            guard offersLateWrite != oldValue else { return }
            needsLayout = true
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
        // In order, so that what comes later lies over what came before: the offer to write
        // stands on the paper itself.
        for view in [previousDay, nextDay, dateButton, todayButton, search, almanac.grid, almanac.title, almanac.previous, almanac.next,
                     editor, writeLate, results] as [NSView] {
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

        for button in [todayButton, writeLate] as [TextButton] {
            button.size = 11
            button.paddingX = 9
            button.color = Theme.muted
            button.hoverColor = Theme.ink
        }
        for arrow in [almanac.previous, almanac.next, previousDay, nextDay] {
            arrow.frame.size = NSSize(width: 22, height: 22)
            arrow.isBordered = true
        }
        previousDay.label = "前一天"
        nextDay.label = "后一天"
        previousDay.action = { [weak self] in self?.onDay?(-1) }
        nextDay.action = { [weak self] in self?.onDay?(1) }
        todayButton.action = { [weak self] in self?.onToday?() }
        writeLate.action = { [weak self] in self?.onWriteLate?() }
        showMode()
    }

    required init?(coder: NSCoder) { fatalError() }

    var onToday: (() -> Void)?
    var onWriteLate: (() -> Void)?
    /// Asked for the day `step` days from the one on screen.
    var onDay: ((Int) -> Void)?
    /// A click on the paper itself, in the page's coordinates.
    var onClick: ((NSPoint) -> Void)?
    /// Overlays are positioned by the controller; the sheet only tells them when it moves.
    var onLayout: (() -> Void)?

    private func showMode() {
        let calendar = mode == .calendar
        dateButton.isHidden = calendar
        previousDay.isHidden = calendar
        nextDay.isHidden = calendar
        almanac.show(calendar)
        // The results stand where the grid was; the grid itself must be gone from under them.
        almanac.showGrid(calendar && !showsResults)
        results.isHidden = !(calendar && showsResults)
        // The search box belongs to the calendar, and stays on the page only while it is in use.
        search.isHidden = !(calendar || isSearching)
        editor.isHidden = calendar
        writeLate.isHidden = true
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
        func put(_ control: NSView, at x: CGFloat, width: CGFloat? = nil) {
            let size = control.intrinsicContentSize
            let wide = ceil(width ?? size.width)
            control.frame = NSRect(x: aligned(x), y: aligned(middle - ceil(size.height) / 2), width: wide, height: ceil(size.height))
        }

        // On the left: the date or the calendar's title, each between its steps. The steps stand
        // where the words begin, so the left edge is one straight line down the page.
        let steppingBack = mode == .page ? previousDay : almanac.previous
        let heading = mode == .page ? dateButton : almanac.title
        let steppingOn = mode == .page ? nextDay : almanac.next
        put(steppingBack, at: left)
        put(heading, at: left + steppingBack.frame.width + 8)
        put(steppingOn, at: heading.frame.maxX + 8)
        let leftEnd = steppingOn.frame.maxX

        // On the right, from the edge inwards: the search box, then "今天". In a window too narrow
        // for both ends, the box gives up width before anything meets anything.
        let parked = ([search, todayButton] as [NSView]).filter { !$0.isHidden }
        let wanted = parked.map { ceil($0.intrinsicContentSize.width) }
        let gap: CGFloat = 12
        let needed = wanted.reduce(0, +) + gap * CGFloat(parked.count - 1)
        var shortage = max(0, needed - (right - leftEnd - gap))
        var parkX = right
        for (control, full) in zip(parked, wanted) {
            // The box keeps enough for its glass, its words and its way out.
            let width = control === search ? max(SearchControl.leastWidth, full - shortage) : full
            shortage -= full - width
            parkX -= width
            put(control, at: parkX, width: width)
            parkX -= gap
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
            // A day that went by unwritten waits to be asked.
            writeLate.isHidden = editor.isEditable || !offersLateWrite
            if !writeLate.isHidden {
                let size = writeLate.intrinsicContentSize
                writeLate.frame = NSRect(x: left, y: aligned(top + (Face.lineHeight - size.height) / 2), width: ceil(size.width), height: ceil(size.height))
            }
        }
        onLayout?()
    }

    /// The things on the page that are laid over one another, named in pairs. There should be none.
    func overlaps() -> [String] {
        let parts: [(String, NSView)] = [("day‹", previousDay), ("date", dateButton), ("day›", nextDay), ("today", todayButton), ("search", search),
                                         ("‹", almanac.previous), ("title", almanac.title), ("›", almanac.next), ("grid", almanac.grid),
                                         ("results", results), ("editor", editor), ("write-late", writeLate)]
        let shown = parts.filter { !$0.1.isHiddenOrHasHiddenAncestor }
        var pairs: [String] = []
        for a in shown.indices {
            for b in shown.indices where b > a {
                let first = shown[a].1.convert(shown[a].1.bounds, to: self)
                let second = shown[b].1.convert(shown[b].1.bounds, to: self)
                // A view that has never been placed is not on the page yet. The offer to write
                // is meant to stand on the paper, which is empty under it.
                let meant = [shown[a].0, shown[b].0].sorted().joined(separator: "/") == "editor/write-late"
                if !meant, !first.isEmpty, !second.isEmpty, first.intersects(second) { pairs.append("\(shown[a].0) over \(shown[b].0)") }
            }
        }
        return pairs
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
