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
    static let lineHeight: CGFloat = 23

    static func paragraph() -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight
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

/// A draft and a saved note use the same width, date and first baseline.
protocol NoteBody: NSView {
    func height(forWidth width: CGFloat) -> CGFloat
}

extension TextBlock: NoteBody {}

class NoteRow: HoverView {
    static let width = NotesPanel.width - 2 * NotesPanel.inset
    private let dateText: String
    private let date = TextBlock()
    private let actions: [TextButton]
    let body: any NoteBody
    var detached = false {
        didSet {
            if detached != oldValue {
                date.text = NoteStyle.date(detached ? dateText + " · " + tr("detached") : dateText)
            }
        }
    }

    init(dateText: String, body: any NoteBody, actions: [TextButton]) {
        self.dateText = dateText
        self.body = body
        self.actions = actions
        super.init(frame: .zero)
        date.text = NoteStyle.date(dateText)
        addSubview(date)
        addSubview(body)
        for button in actions {
            button.size = 11
            button.paddingX = 5
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    // Measure both modes with the same available width so saving never shifts a connector.
    private static let dateWidth: CGFloat = {
        let pairs = [["edit", "delete"], ["cancel", "save"], ["cancel", "add"]]
        let reserved = pairs.map { keys in
            keys.reduce(CGFloat.zero) { $0 + ceil(Draw.text(tr($1), size: 11, color: Theme.ink).size().width) + 14 }
        }.max()!
        return max(1, width - reserved)
    }()
    private var dateHeight: CGFloat { date.height(forWidth: NoteRow.dateWidth) }
    var connectionY: CGFloat { dateHeight / 2 }
    private var bodyTop: CGFloat { dateHeight + 5 }

    func fit() {
        let size = NSSize(width: NoteRow.width, height: bodyTop + body.height(forWidth: NoteRow.width))
        if frame.size != size {
            frame.size = size
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        var right = bounds.width
        for button in actions.reversed() {
            let size = button.intrinsicContentSize
            button.frame = NSRect(x: right - size.width, y: 0, width: size.width, height: bodyTop)
            right = button.frame.minX - 4
        }
        date.frame = NSRect(x: 0, y: 0, width: NoteRow.dateWidth, height: dateHeight)
        body.frame = NSRect(x: 0, y: bodyTop, width: bounds.width, height: bounds.height - bodyTop)
    }
}

final class NoteCard: NoteRow {
    private let edit = TextButton(tr("edit"))
    private let delete = TextButton(tr("delete"))
    var onEdit: (() -> Void)?
    var onDelete: (() -> Void)?
    var onEmphasis: ((Bool) -> Void)?

    init(note: Note, dateText: String) {
        let content = TextBlock()
        content.text = NoteStyle.body(note.text)
        super.init(dateText: dateText, body: content, actions: [edit, delete])
        edit.action = { [weak self] in self?.onEdit?() }
        delete.action = { [weak self] in self?.onDelete?() }
        edit.isHidden = true
        delete.isHidden = true
        onHover = { [weak self] hovering in
            self?.onEmphasis?(hovering)
            self?.edit.isHidden = !hovering || self?.onEdit == nil
            self?.delete.isHidden = !hovering || self?.onDelete == nil
        }
    }

    required init?(coder: NSCoder) { fatalError() }
}

/// Write directly on the paper. The hint is never part of the editable text.
final class NoteComposer: NoteRow {
    let text = ComposerText()
    private let confirm: TextButton
    private let cancel = TextButton(tr("cancel"))
    var onConfirm: (() -> Void)?
    var onCancel: (() -> Void)?
    var onResize: (() -> Void)?

    init(draft: String, dateText: String) {
        confirm = TextButton(draft.isEmpty ? tr("add") : tr("save"))
        confirm.color = Theme.accent
        confirm.hoverColor = Theme.ink
        super.init(dateText: dateText, body: text, actions: [cancel, confirm])
        text.onChange = { [weak self] in self?.updateDraft() }
        text.onConfirm = { [weak self] in self?.submit() }
        text.onCancel = { [weak self] in self?.onCancel?() }
        confirm.action = { [weak self] in self?.submit() }
        cancel.action = { [weak self] in self?.onCancel?() }
        value = draft
    }

    required init?(coder: NSCoder) { fatalError() }

    var value: String {
        get { text.string }
        set {
            text.textStorage?.setAttributedString(NSAttributedString(string: newValue, attributes: NoteStyle.typing))
            text.typingAttributes = NoteStyle.typing
            updateDraft()
        }
    }

    func focus() {
        window?.makeFirstResponder(text)
    }

    private func submit() {
        guard confirm.isEnabled, !text.hasMarkedText() else { return }
        onConfirm?()
    }

    private func updateDraft() {
        text.hint.isHidden = !text.string.isEmpty
        confirm.isEnabled = !text.hasMarkedText() && !text.string.allSatisfy(\.isWhitespace)
        onResize?()
    }
}

final class ComposerText: NSTextView, NoteBody {
    let hint = TextBlock()
    var onChange: (() -> Void)?
    var onConfirm: (() -> Void)?
    var onCancel: (() -> Void)?

    convenience init() {
        let storage = NSTextStorage()
        let manager = InkLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: NoteRow.width, height: 2_000_000))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        container.heightTracksTextView = false
        manager.addTextContainer(container)
        self.init(frame: NSRect(x: 0, y: 0, width: NoteRow.width, height: NoteStyle.lineHeight), textContainer: container)
        isRichText = false
        importsGraphics = false
        drawsBackground = false
        // NoteRow sizes both the editor and the saved text to the same whole-point height.
        isVerticallyResizable = false
        isHorizontallyResizable = false
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainerInset = .zero
        focusRingType = .none
        typingAttributes = NoteStyle.typing
        insertionPointColor = Theme.accent
        setAccessibilityLabel(tr("noteText"))
        var attributes = NoteStyle.typing
        attributes[.foregroundColor] = Theme.faint
        hint.text = NSAttributedString(string: tr("noteHint"), attributes: attributes)
        hint.frame = NSRect(x: 2, y: 0, width: NoteRow.width - 2, height: hint.height(forWidth: NoteRow.width - 2))
        addSubview(hint)
        isContinuousSpellCheckingEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        if frame.width != width { frame.size.width = width }
        guard let manager = layoutManager, let container = textContainer else { return NoteStyle.lineHeight }
        manager.ensureLayout(for: container)
        let bottom = max(manager.usedRect(for: container).maxY, manager.extraLineFragmentRect.maxY)
        // The placeholder may have a different script and font fallback than the actual note.
        return string.isEmpty ? max(hint.frame.height, ceil(bottom)) : ceil(bottom)
    }

    override func didChangeText() {
        super.didChangeText()
        onChange?()
    }

    // Input methods can display a spelling before didChangeText is sent.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        onChange?()
    }

    override func unmarkText() {
        super.unmarkText()
        onChange?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, !hasMarkedText(),
           event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
           event.charactersIgnoringModifiers == "\r" || event.charactersIgnoringModifiers == "\u{3}" {
            onConfirm?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { onConfirm?() }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// A full row of the gutter stays clickable, including the space around the label.
final class NoteTrigger: HoverView {
    static let preferredWidth = max(52, ceil(Draw.text("+ " + tr("note"), size: 12, color: Theme.accent).size().width) + 10)
    var action: (() -> Void)?

    override func draw(_ dirtyRect: NSRect) {
        (isHovering ? Theme.wash : Theme.paper).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        let label = ["+ " + tr("note"), tr("note")].first {
            Draw.text($0, size: 12, color: Theme.accent).size().width + 4 <= bounds.width
        } ?? "+"
        Draw.draw(Draw.text(label, size: 12, color: isHovering ? Theme.ink : Theme.accent), centeredIn: bounds)
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { action?() }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { tr("newNote") }
    override func accessibilityPerformPress() -> Bool { action?(); return true }
}

/// The margin is part of the same scrollable document as the text and the connecting lines.
final class NotesPanel: NSView {
    static let width: CGFloat = 240
    static let inset: CGFloat = 16
    private let title = TextBlock()
    var compact = false {
        didSet { title.isHidden = compact }
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let view = super.hitTest(point)
        return view === self ? nil : view
    }
    private(set) var cards: [NoteRow] = []

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        addSubview(title)
        title.text = Draw.text(tr("notes"), size: 11, color: Theme.muted, kern: 2)
        title.frame = NSRect(x: NotesPanel.inset, y: SheetView.topInset, width: 100, height: 17)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setCards(_ cards: [NoteRow]) {
        for card in self.cards { card.removeFromSuperview() }
        self.cards = cards
        for card in cards { addSubview(card) }
    }

    /// Keep model indices stable for editing. Only the visual order follows the text.
    func place(anchors: [NSPoint?]) -> [NSPoint] {
        let order = cards.indices.sorted { a, b in
            guard let lhs = anchors[a] else { return false }
            guard let rhs = anchors[b] else { return true }
            return lhs.y == rhs.y ? lhs.x < rhs.x : lhs.y < rhs.y
        }
        // The closest non-overlapping placement is obtained by subtracting the stack
        // heights, pooling adjacent inverted offsets, then adding the heights back.
        // Crowded cards can share the displacement both above and below their passages.
        let gap: CGFloat = 18
        var heights: [CGFloat] = []
        var offsets: [CGFloat] = []
        var groups: [(start: Int, count: Int, top: CGFloat)] = []
        var stack: CGFloat = 0
        var ends = Array(repeating: NSPoint.zero, count: cards.count)
        for index in order {
            let card = cards[index]
            card.detached = anchors[index] == nil
            card.fit()
            let offset = card.connectionY
            let desired = anchors[index].map { $0.y - offset - stack } ?? groups.last?.top ?? 0
            groups.append((heights.count, 1, desired))
            offsets.append(offset)
            heights.append(stack)
            stack += card.frame.height + gap
            while groups.count > 1, groups[groups.count - 2].top > groups[groups.count - 1].top {
                let right = groups.removeLast(), left = groups.removeLast()
                let count = left.count + right.count
                let average = (left.top * CGFloat(left.count) + right.top * CGFloat(right.count)) / CGFloat(count)
                groups.append((left.start, count, average))
            }
        }
        for group in groups {
            let first = max(title.frame.maxY + gap, group.top)
            for row in group.start..<(group.start + group.count) {
                let index = order[row], top = first + heights[row]
                cards[index].frame.origin = NSPoint(x: NotesPanel.inset, y: top)
                ends[index] = NSPoint(x: NotesPanel.inset - 7, y: top + offsets[row])
            }
        }
        return ends
    }

    var requiredHeight: CGFloat { (cards.map { $0.frame.maxY }.max() ?? 0) + 40 }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A leader leaves its highlight horizontally. Only the empty margin may contain a bend.
final class NotesLinesView: NSView {
    struct Segment: Equatable {
        let index: Int
        let from: NSPoint
        let to: NSPoint
        let bendX: CGFloat
    }
    var segments: [Segment] = [] {
        didSet { if segments != oldValue { needsDisplay = true } }
    }
    var emphasized: Int? {
        didSet { if emphasized != oldValue { needsDisplay = true } }
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        for segment in segments {
            let from = segment.from, to = segment.to
            let active = segment.index == emphasized
            let color = active ? Theme.accent : Theme.thread.withAlphaComponent(0.78)
            let bend = max(from.x, segment.bendX)
            let handle = (to.x - bend) * 0.48
            let path = NSBezierPath()
            path.move(to: from)
            path.line(to: NSPoint(x: bend, y: from.y))
            path.curve(to: to, controlPoint1: NSPoint(x: bend + handle, y: from.y),
                       controlPoint2: NSPoint(x: to.x - handle, y: to.y))
            path.lineWidth = active ? 1.5 : 1
            path.lineCapStyle = .round
            color.setStroke()
            path.stroke()
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: from.x - 1.5, y: from.y - 1.5, width: 3, height: 3)).fill()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
