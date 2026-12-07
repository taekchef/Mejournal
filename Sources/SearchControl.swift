import AppKit

/// The search box. It sits at the right of the date line whenever the calendar is open, and stays
/// there while hits are being stepped through. Everything a search needs is inside it: a
/// magnifying glass, the words, how many hits, the steps from hit to hit, and the way to clear it.
final class SearchControl: NSView {
    static let size = NSSize(width: 232, height: 30)
    /// What the page may narrow the box to before it would rather run out of room.
    static let leastWidth: CGFloat = 184

    let field = NSTextField()
    private let previous = IconButton(.chevronLeft)
    private let next = IconButton(.chevronRight)
    private let clearButton = IconButton(.close)
    private var counter: NSAttributedString?

    /// Where the reader is among all the hits.
    var position: (current: Int, total: Int)? = nil {
        didSet {
            // Until a hit is being looked at, only the number of hits matters.
            counter = position.map { Draw.text($0.current > 0 ? "\($0.current)/\($0.total)" : "\($0.total)", size: 11, color: Theme.muted) }
            placeParts()
        }
    }

    /// Whether there is anything to step through. Until there is, the steps stay out of sight.
    var canStep: Bool {
        get { next.isEnabled }
        set {
            previous.isEnabled = newValue
            next.isEnabled = newValue
            placeParts()
        }
    }

    var onStep: ((Int) -> Void)?
    var onClear: (() -> Void)?

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { SearchControl.size }

    init() {
        super.init(frame: NSRect(origin: .zero, size: SearchControl.size))
        isHidden = true
        for view in [field, previous, next, clearButton] as [NSView] { addSubview(view) }
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = Face.regular(12)
        field.textColor = Theme.ink
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.lineBreakMode = .byTruncatingTail
        field.setAccessibilityLabel("搜索日期或文字")
        previous.label = "上一处"
        next.label = "下一处"
        clearButton.label = "清除"
        // Until there is something to step through, the steps stay out of sight.
        previous.isEnabled = false
        next.isEnabled = false
        previous.action = { [weak self] in self?.onStep?(-1) }
        next.action = { [weak self] in self?.onStep?(1) }
        clearButton.action = { [weak self] in self?.onClear?() }
        for control in [previous, next, clearButton] { control.frame = NSRect(x: 0, y: 5, width: 20, height: 20) }
        field.frame = NSRect(x: 27, y: 5, width: 100, height: 20)
        placeParts()
    }

    required init?(coder: NSCoder) { fatalError() }

    var query: String { field.stringValue }

    /// Forgets the query, whether or not the box is being typed in.
    func clear() {
        field.currentEditor()?.string = ""
        field.stringValue = ""
        placeParts()
    }

    /// Called once the words in the box are not what they were.
    func queryChanged() { placeParts() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        // A narrower box keeps its parts, and gives the difference to the words.
        placeParts()
    }

    /// Makes room from the right edge inwards: the way to clear the words, the steps, the count.
    /// What is left belongs to the words.
    private func placeParts() {
        clearButton.isHidden = query.isEmpty
        previous.isHidden = !next.isEnabled
        next.isHidden = !next.isEnabled
        var edge = bounds.width - 5
        for control in [clearButton, next, previous] as [NSView] where !control.isHidden {
            control.frame.origin.x = edge - control.frame.width
            edge = control.frame.minX - 1
        }
        let count = previous.isHidden ? 0 : ceil(counter?.size().width ?? 0) + 14
        field.frame.size.width = edge - count - 7 - field.frame.minX
        needsDisplay = true
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        Theme.paper.setFill()
        bounds.fill()
        Draw.frame(bounds, color: Theme.line, scale: window?.backingScaleFactor ?? 2)
        Symbol.magnifier.stroke(in: NSRect(x: 9, y: 8, width: 14, height: 14), color: Theme.muted, width: 1.4)
        if let counter = counter, !previous.isHidden {
            Draw.draw(counter, rightAlignedTo: previous.frame.minX - 7, centerY: 15)
        }
    }

    override func mouseDown(with event: NSEvent) {
        // The paper around the field is part of the box: clicking it puts the caret back inside.
        window?.makeFirstResponder(field)
    }
}
