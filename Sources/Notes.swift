import AppKit

/// Multi-line text laid out with the page's own line boxes, for reading only.
class TextBlock: NSView {
    private let manager = InkLayoutManager()
    private let container = NSTextContainer(size: NSSize(width: 200, height: 2_000_000))
    private let storage = NSTextStorage()

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        storage.addLayoutManager(manager)
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
    }

    required init?(coder: NSCoder) { fatalError() }

    var text: NSAttributedString {
        get { storage }
        set {
            storage.setAttributedString(newValue)
            needsLayout = true
            needsDisplay = true
        }
    }

    /// Height the words take when laid out `width` wide.
    func height(forWidth width: CGFloat) -> CGFloat {
        let size = NSSize(width: max(width, 1), height: 2_000_000)
        if container.size.width != size.width { container.size = size }
        manager.ensureLayout(for: container)
        return ceil(manager.usedRect(for: container).height)
    }

    override func draw(_ dirtyRect: NSRect) {
        if container.size.width != bounds.width { container.size = NSSize(width: max(bounds.width, 1), height: 2_000_000) }
        manager.ensureLayout(for: container)
        let glyphs = manager.glyphRange(for: container)
        manager.drawBackground(forGlyphRange: glyphs, at: .zero)
        manager.drawGlyphs(forGlyphRange: glyphs, at: .zero)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

enum NoteStyle {
    static func paragraph() -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = 23
        return style
    }

    static var typing: [NSAttributedString.Key: Any] {
        [.font: Face.regular(13), .foregroundColor: Theme.ink, .paragraphStyle: paragraph()]
    }

    static func body(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text.isEmpty ? " " : text, attributes: typing)
    }

    static func date(_ text: String) -> NSAttributedString {
        Draw.text(text, size: 10, color: Theme.muted)
    }
}

/// A note in the margin: the day it was written, then the words.
final class NoteCard: HoverView {
    static let width: CGFloat = NotesPanel.width - 32

    let note: Note
    private let date = TextBlock()
    private let body = TextBlock()
    private let edit = TextButton("编辑")
    private let delete = TextButton("删除")
    var onEdit: (() -> Void)?
    var onDelete: (() -> Void)?

    init(note: Note, dateText: String) {
        self.note = note
        super.init(frame: .zero)
        date.text = NoteStyle.date(dateText)
        body.text = NoteStyle.body(note.text)
        for view in [date, body, edit, delete] as [NSView] { addSubview(view) }
        for button in [edit, delete] { button.size = 11 }
        edit.action = { [weak self] in self?.onEdit?() }
        delete.action = { [weak self] in self?.onDelete?() }
        edit.isHidden = true
        delete.isHidden = true
        onHover = { [weak self] hovering in
            self?.edit.isHidden = !hovering
            self?.delete.isHidden = !hovering
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private var dateHeight: CGFloat { date.height(forWidth: NoteCard.width) }
    private var bodyHeight: CGFloat { body.height(forWidth: NoteCard.width) }

    /// Measures the words at the width the card will have, which is not its width yet.
    func fit() {
        let height = dateHeight + 5 + bodyHeight + 8 + 16
        if frame.height != height || frame.width != NoteCard.width {
            frame.size = NSSize(width: NoteCard.width, height: height)
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        let top = dateHeight
        date.frame = NSRect(x: 0, y: 0, width: NoteCard.width, height: top)
        body.frame = NSRect(x: 0, y: top + 5, width: NoteCard.width, height: bodyHeight)
        let actionsY = top + 5 + bodyHeight + 8
        edit.frame = NSRect(x: 0, y: actionsY, width: edit.intrinsicContentSize.width, height: edit.intrinsicContentSize.height)
        delete.frame = NSRect(x: 40, y: actionsY, width: delete.intrinsicContentSize.width, height: delete.intrinsicContentSize.height)
    }
}

/// The box a note is typed into. Return makes a new line, ⌘Return keeps the note, Esc drops it.
final class NoteComposer: NSView, NSTextViewDelegate {
    static let width = NoteCard.width
    let text = ComposerText()
    private let confirm = TextButton("添加")
    private let cancel = TextButton("取消")
    var onConfirm: (() -> Void)?
    var onCancel: (() -> Void)?
    var onResize: (() -> Void)?

    override var isFlipped: Bool { true }

    init(draft: String) {
        super.init(frame: .zero)
        for view in [text, confirm, cancel] as [NSView] { addSubview(view) }
        for button in [confirm, cancel] { button.size = 11 }
        text.string = draft
        text.delegate = self
        text.onConfirm = { [weak self] in self?.onConfirm?() }
        text.onCancel = { [weak self] in self?.onCancel?() }
        confirm.action = { [weak self] in self?.onConfirm?() }
        cancel.action = { [weak self] in self?.onCancel?() }
    }

    required init?(coder: NSCoder) { fatalError() }

    var value: String {
        get { text.string }
        set { text.string = newValue }
    }

    private var boxHeight: CGFloat {
        // Measured at the width the box will have, before it has it.
        if text.frame.width != NoteComposer.width { text.frame.size.width = NoteComposer.width }
        return max(56, ceil(text.fittingSize.height))
    }

    func focus() {
        window?.makeFirstResponder(text)
    }

    func fit() {
        let height = boxHeight + 34
        if frame.height != height || frame.width != NoteComposer.width {
            frame.size = NSSize(width: NoteComposer.width, height: height)
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        let boxHeight = frame.height - 34
        text.frame = NSRect(x: 0, y: 0, width: NoteComposer.width, height: boxHeight)
        let y = boxHeight + 9
        confirm.frame = NSRect(x: 0, y: y, width: confirm.intrinsicContentSize.width, height: confirm.intrinsicContentSize.height)
        cancel.frame = NSRect(x: 40, y: y, width: cancel.intrinsicContentSize.width, height: cancel.intrinsicContentSize.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let scale = window?.backingScaleFactor ?? 2
        Theme.sheet.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 34).fill()
        Draw.frame(NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 34), color: Theme.line, scale: scale)
    }

    func textDidChange(_ notification: Notification) {
        needsLayout = true
        onResize?()
    }
}

final class ComposerText: NSTextView {
    var onConfirm: (() -> Void)?
    var onCancel: (() -> Void)?

    convenience init() {
        let storage = NSTextStorage()
        let manager = InkLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: 200, height: 2_000_000))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        container.heightTracksTextView = false
        manager.addTextContainer(container)
        self.init(frame: NSRect(x: 0, y: 0, width: 200, height: 56), textContainer: container)
        isRichText = false
        importsGraphics = false
        drawsBackground = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainerInset = NSSize(width: 9, height: 8)
        typingAttributes = NoteStyle.typing
        insertionPointColor = Theme.ink
        isContinuousSpellCheckingEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
    }

    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { onConfirm?() }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// The margin beside a past day: its title and the notes, each as near its passage as fits.
final class NotesPanel: NSView {
    static let width: CGFloat = 240
    /// The window has to be this wide before the page gives any of itself up to the margin.
    static let leastWindowWidth: CGFloat = NotesPanel.width + SheetView.leastWidth
    static let firstTop: CGFloat = SheetView.topInset + 17 + SheetView.afterDate

    let scroll = NSScrollView()
    let content = FlippedView()
    private let title = TextBlock()
    private(set) var cards: [NSView] = []

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.horizontalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false
        scroll.scrollerStyle = .overlay
        scroll.documentView = content
        addSubview(scroll)
        content.addSubview(title)
        title.text = Draw.text("批注", size: 11, color: Theme.muted, kern: 2)
        title.frame = NSRect(x: 16, y: SheetView.topInset, width: 100, height: 17)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        var height = bounds.height
        if let last = cards.last { height = max(height, last.frame.maxY + 40) }
        let frame = NSRect(x: 0, y: 0, width: NotesPanel.width, height: height)
        if content.frame != frame { content.frame = frame }
    }

    func setCards(_ cards: [NSView]) {
        for card in self.cards { card.removeFromSuperview() }
        self.cards = cards
        for card in cards { content.addSubview(card) }
        needsLayout = true
    }

    /// `anchors` holds, for each card, the distance from the top of the page to its passage.
    func place(anchors: [CGFloat?]) {
        var next = NotesPanel.firstTop
        for (index, card) in cards.enumerated() {
            if let card = card as? NoteCard { card.fit() }
            if let card = card as? NoteComposer { card.fit() }
            let top = max(next, anchors[index] ?? 0)
            card.frame.origin = NSPoint(x: 16, y: top)
            next = top + card.frame.height + 24
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// The curved lines that tie each note to the words it is about.
final class NotesLinesView: NSView {
    var segments: [(NSPoint, NSPoint)] = [] {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard !segments.isEmpty else { return }
        Theme.accent.withAlphaComponent(0.45).setStroke()
        for (from, to) in segments {
            let path = NSBezierPath()
            path.move(to: from)
            path.curve(to: to,
                       controlPoint1: NSPoint(x: from.x + 35, y: from.y),
                       controlPoint2: NSPoint(x: to.x - 35, y: to.y))
            path.lineWidth = 1
            path.stroke()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
