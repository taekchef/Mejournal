import AppKit

/// Shared drawing helpers. Everything here keeps lines on device pixels so the
/// right-angled layout stays crisp.
enum Draw {
    /// Views report their backing scale so lines land on whole device pixels.
    static func align(_ value: CGFloat, scale: CGFloat) -> CGFloat {
        (value * scale).rounded() / scale
    }

    /// A horizontal one-device-pixel rule.
    static func rule(at y: CGFloat, from minX: CGFloat, to maxX: CGFloat, color: NSColor, scale: CGFloat) {
        color.setFill()
        NSRect(x: minX, y: align(y, scale: scale), width: maxX - minX, height: 1 / scale).fill()
    }

    static func rule(atX x: CGFloat, from minY: CGFloat, to maxY: CGFloat, color: NSColor, scale: CGFloat) {
        color.setFill()
        NSRect(x: align(x, scale: scale), y: minY, width: 1 / scale, height: maxY - minY).fill()
    }

    /// A one-pixel frame drawn just inside `rect`.
    static func frame(_ rect: NSRect, color: NSColor, scale: CGFloat) {
        let hairline = 1 / scale
        let top = align(rect.minY, scale: scale)
        let bottom = align(rect.maxY, scale: scale) - hairline
        let left = align(rect.minX, scale: scale)
        let right = align(rect.maxX, scale: scale) - hairline
        color.setFill()
        NSRect(x: left, y: top, width: right - left + hairline, height: hairline).fill()
        NSRect(x: left, y: bottom, width: right - left + hairline, height: hairline).fill()
        NSRect(x: left, y: top, width: hairline, height: bottom - top + hairline).fill()
        NSRect(x: right, y: top, width: hairline, height: bottom - top + hairline).fill()
    }

    static func text(_ string: String, size: CGFloat, color: NSColor, bold: Bool = false, kern: CGFloat = 0) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [.font: Face.font(size, bold: bold), .foregroundColor: color]
        if kern > 0 { attributes[.kern] = kern }
        return NSAttributedString(string: string, attributes: attributes)
    }

    /// Draws `string` with its left edge at `point.x` and its line box centred on `centerY`.
    static func draw(_ string: NSAttributedString, leftAlignedAt x: CGFloat, centerY: CGFloat) {
        string.draw(at: NSPoint(x: x, y: (centerY - string.size().height / 2).rounded()))
    }

    static func draw(_ string: NSAttributedString, rightAlignedTo x: CGFloat, centerY: CGFloat) {
        draw(string, leftAlignedAt: x - string.size().width, centerY: centerY)
    }

    static func draw(_ string: NSAttributedString, centeredIn rect: NSRect) {
        let size = string.size()
        string.draw(at: NSPoint(x: (rect.midX - size.width / 2).rounded(), y: (rect.midY - size.height / 2).rounded()))
    }

    /// Shortens `string` to fit `width` with an ellipsis, keeping any attributes of the visible part.
    static func truncated(_ string: NSAttributedString, to width: CGFloat) -> NSAttributedString {
        guard string.size().width > width else { return string }
        let ellipsis = NSAttributedString(string: "…", attributes: string.attributes(at: 0, effectiveRange: nil))
        let room = width - ellipsis.size().width
        var length = 0
        let ns = string.string as NSString
        while length < ns.length, string.attributedSubstring(from: NSRange(location: 0, length: length + 1)).size().width <= room {
            length += 1
        }
        let out = NSMutableAttributedString(attributedString: string.attributedSubstring(from: NSRange(location: 0, length: length)))
        out.append(ellipsis)
        return out
    }
}

/// A view that knows when the pointer is over it.
class HoverView: NSView {
    var onHover: ((Bool) -> Void)?
    private var area: NSTrackingArea?
    private var hovering = false

    override var isFlipped: Bool { true }

    var isHovering: Bool {
        get { hovering }
        set {
            guard newValue != hovering else { return }
            hovering = newValue
            needsDisplay = true
            onHover?(newValue)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = area { removeTrackingArea(area) }
        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]
        let next = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        addTrackingArea(next)
        area = next
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }
    override func mouseExited(with event: NSEvent) { isHovering = false }
}

/// A label that acts as a button: no chrome until the pointer rests on it.
final class TextButton: HoverView {
    var text: String {
        didSet { rendered = nil; invalidateIntrinsicContentSize() }
    }
    var size: CGFloat = 12
    var kern: CGFloat = 0
    var color: NSColor = Theme.muted
    var hoverColor: NSColor = Theme.accent
    var isEnabled = true { didSet { needsDisplay = true } }
    var action: (() -> Void)?
    /// Draws the label inside a thin box, with this much room on each side of it.
    var paddingX: CGFloat = 0
    private var rendered: NSAttributedString?

    init(_ text: String) {
        self.text = text
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var string: NSAttributedString {
        if let rendered = rendered { return rendered }
        let made = Draw.text(text, size: size, color: isEnabled ? (isHovering ? hoverColor : color) : color.withAlphaComponent(0.4), kern: kern)
        rendered = made
        return made
    }

    override var intrinsicContentSize: NSSize {
        let size = string.size()
        return NSSize(width: ceil(size.width) + 2 * paddingX, height: ceil(size.height) + (paddingX > 0 ? 8 : 0))
    }

    override func draw(_ dirtyRect: NSRect) {
        // Inside a thin box it reads as a button, and resting the pointer on it lights it up.
        if paddingX > 0 {
            (isHovering && isEnabled ? Theme.wash : Theme.sheet).setFill()
            bounds.fill()
            Draw.frame(bounds, color: Theme.line, scale: window?.backingScaleFactor ?? 2)
        }
        string.draw(at: NSPoint(x: paddingX, y: paddingX > 0 ? 4 : 0))
    }

    override func mouseDown(with event: NSEvent) {
        if isEnabled { action?() }
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { text }
    override func isAccessibilityEnabled() -> Bool { isEnabled }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        action?()
        return true
    }
}

/// The few glyphs the interface needs, each drawn as strokes so they take the ink of the moment.
enum Symbol {
    case chevronLeft, chevronRight, magnifier, close, plus, calendar

    /// The strokes, described from the top left of `bounds`.
    func path(in bounds: NSRect) -> NSBezierPath {
        let w = bounds.width, h = bounds.height
        let path = NSBezierPath()
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: bounds.minX + x * w, y: bounds.minY + y * h) }
        switch self {
        case .chevronLeft:
            path.move(to: point(0.6, 0.24)); path.line(to: point(0.34, 0.5)); path.line(to: point(0.6, 0.76))
        case .chevronRight:
            path.move(to: point(0.4, 0.24)); path.line(to: point(0.66, 0.5)); path.line(to: point(0.4, 0.76))
        case .magnifier:
            path.appendArc(withCenter: point(0.4, 0.4), radius: w * 0.3, startAngle: 0, endAngle: 360)
            path.move(to: point(0.62, 0.62)); path.line(to: point(0.92, 0.92))
        case .close:
            path.move(to: point(0.26, 0.26)); path.line(to: point(0.74, 0.74))
            path.move(to: point(0.74, 0.26)); path.line(to: point(0.26, 0.74))
        case .plus:
            path.move(to: point(0.5, 0.14)); path.line(to: point(0.5, 0.86))
            path.move(to: point(0.14, 0.5)); path.line(to: point(0.86, 0.5))
        case .calendar:
            path.appendRect(NSRect(x: bounds.minX + 0.12 * w, y: bounds.minY + 0.22 * h, width: 0.76 * w, height: 0.66 * h))
            path.move(to: point(0.12, 0.46)); path.line(to: point(0.88, 0.46))
            path.move(to: point(0.34, 0.08)); path.line(to: point(0.34, 0.3))
            path.move(to: point(0.66, 0.08)); path.line(to: point(0.66, 0.3))
        }
        return path
    }

    func stroke(in bounds: NSRect, color: NSColor, width: CGFloat) {
        color.setStroke()
        let path = path(in: bounds)
        path.lineWidth = width
        path.lineCapStyle = .round
        // The calendar keeps its corners square, like everything else on the page.
        path.lineJoinStyle = self == .calendar ? .miter : .round
        path.stroke()
    }
}

/// A small stroked glyph that acts as a button.
final class IconButton: HoverView {
    let symbol: Symbol
    var color: NSColor = Theme.muted
    var hoverColor: NSColor = Theme.ink
    var isEnabled = true { didSet { needsDisplay = true } }
    var action: (() -> Void)?
    /// What it says to VoiceOver.
    var label = ""
    /// Draws inside a thin box, so it reads as a button.
    var isBordered = false { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { frame.size }

    init(_ symbol: Symbol) {
        self.symbol = symbol
        super.init(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        if isBordered {
            (isHovering && isEnabled ? Theme.wash : Theme.sheet).setFill()
            bounds.fill()
            Draw.frame(bounds, color: Theme.line, scale: window?.backingScaleFactor ?? 2)
        }
        let tint = isEnabled ? (isHovering ? hoverColor : color) : color.withAlphaComponent(0.28)
        symbol.stroke(in: bounds.insetBy(dx: bounds.width * 0.24, dy: bounds.height * 0.24), color: tint, width: 1.5)
    }

    override func mouseDown(with event: NSEvent) {
        if isEnabled { action?() }
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { label }
    override func isAccessibilityEnabled() -> Bool { isEnabled }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        action?()
        return true
    }
}
