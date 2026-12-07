import AppKit

/// The small bar that floats over selected text: bold, underline, strikethrough, and two inks.
final class FormatBar: NSView {
    enum Action: Int { case bold, underline, strike, ink, red }

    static let size = NSSize(width: 142, height: 33)
    private static let swatches: [Action] = [.ink, .red]

    var style = InlineStyle() { didSet { needsDisplay = true } }
    var onAction: ((Action) -> Void)?
    private var hovered: Action?
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: NSRect(origin: .zero, size: FormatBar.size))
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    private func rect(_ action: Action) -> NSRect {
        switch action {
        case .bold: return NSRect(x: 4, y: 4, width: 25, height: 25)
        case .underline: return NSRect(x: 31, y: 4, width: 25, height: 25)
        case .strike: return NSRect(x: 58, y: 4, width: 25, height: 25)
        case .ink: return NSRect(x: 92, y: 4, width: 22, height: 25)
        case .red: return NSRect(x: 114, y: 4, width: 22, height: 25)
        }
    }

    private func isActive(_ action: Action) -> Bool {
        switch action {
        case .bold: return style.bold
        case .underline: return style.underline
        case .strike: return style.strike
        case .ink: return !style.red
        case .red: return style.red
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking = tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    private func action(at point: NSPoint) -> Action? {
        for action in [Action.bold, .underline, .strike, .ink, .red] where rect(action).contains(point) { return action }
        return nil
    }

    override func mouseMoved(with event: NSEvent) {
        let found = action(at: convert(event.locationInWindow, from: nil))
        guard found != hovered else { return }
        hovered = found
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if let action = action(at: convert(event.locationInWindow, from: nil)) { onAction?(action) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let scale = window?.backingScaleFactor ?? 2
        Theme.sheet.setFill()
        bounds.fill()
        Draw.frame(bounds, color: Theme.line, scale: scale)
        Draw.rule(atX: 87, from: 7, to: bounds.height - 7, color: Theme.line, scale: scale)

        for action in [Action.bold, .underline, .strike] {
            if hovered == action || isActive(action) {
                Theme.wash.setFill()
                rect(action).fill()
            }
            var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: Theme.ink]
            switch action {
            case .bold: attributes[.font] = Face.bold(12)
            case .underline:
                attributes[.font] = Face.regular(12)
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            default:
                attributes[.font] = Face.regular(12)
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            Draw.draw(NSAttributedString(string: ["B", "U", "S"][action.rawValue], attributes: attributes), centeredIn: rect(action))
        }
        for action in FormatBar.swatches {
            if hovered == action {
                Theme.wash.setFill()
                rect(action).fill()
            }
            (action == .red ? Theme.red : Theme.ink).setFill()
            NSRect(x: rect(action).midX - 5, y: rect(action).midY - 5, width: 10, height: 10).fill()
        }
    }
}
