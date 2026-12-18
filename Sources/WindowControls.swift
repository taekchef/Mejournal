import AppKit

enum MessageFace {
    static func body(_ size: CGFloat, medium: Bool = false) -> NSFont {
        if LocalizedDate.language != "zh-Hans" {
            return NSFont.systemFont(ofSize: size, weight: medium ? .medium : .regular)
        }
        return NSFont(name: medium ? "PingFangSC-Medium" : "PingFangSC-Regular", size: size)
            ?? NSFont.systemFont(ofSize: size, weight: medium ? .medium : .regular)
    }
}

func rule(_ frame: NSRect) -> NSView {
    let line = NSBox(frame: frame)
    line.boxType = .custom
    line.borderWidth = 0
    line.fillColor = Theme.line
    return line
}

func label(_ text: String, font: NSFont, color: NSColor = Theme.ink, x: CGFloat, y: CGFloat) -> NSTextField {
    let v = NSTextField(labelWithString: text)
    v.font = font
    v.textColor = color
    v.sizeToFit()
    v.setFrameOrigin(NSPoint(x: x, y: y - (v.frame.height / 2).rounded()))
    return v
}

class PlainButton: NSButton {
    var onTap: (() -> Void)?
    private var area: NSTrackingArea?
    var over = false { didSet { needsDisplay = true } }
    var active = false { didSet { needsDisplay = true } }
    var filled = false
    var underlined = false
    init(_ text: String, _ rect: NSRect, size: CGFloat = 15) {
        super.init(frame: rect)
        title = text
        font = Face.regular(size)
        setButtonType(.momentaryChange)
        isBordered = false
        focusRingType = .none
        target = self
        action = #selector(tap)
        setAccessibilityLabel(text)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func tap() { onTap?() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = area { removeTrackingArea(old) }
        let next = NSTrackingArea(
            rect: .zero, options: [.activeInActiveApp, .mouseEnteredAndExited, .inVisibleRect], owner: self)
        area = next
        addTrackingArea(next)
    }
    override func mouseEntered(with event: NSEvent) { over = true }
    override func mouseExited(with event: NSEvent) { over = false }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }
    override func draw(_ dirtyRect: NSRect) {
        if filled {
            (isEnabled ? (isHighlighted ? Theme.ink : Theme.accent) : Theme.wash).setFill()
            bounds.fill()
        }
        let color: NSColor =
            filled
            ? (isEnabled ? Theme.paper : Theme.muted)
            : ((isHighlighted || over) ? Theme.ink : active ? Theme.accent : Theme.muted)
        let text = NSAttributedString(string: title, attributes: [.font: font!, .foregroundColor: color])
        Draw.draw(text, centeredIn: bounds)
        if underlined {
            let width = text.size().width
            (over || active ? Theme.accent : Theme.thread).setFill()
            NSRect(x: bounds.midX - width / 2, y: bounds.height - 2, width: width, height: 1).fill()
        }
        if window?.firstResponder === self && window?.isKeyWindow == true {
            Draw.frame(bounds.insetBy(dx: 1, dy: 1), color: Theme.thread, scale: window?.backingScaleFactor ?? 2)
        }
    }
}
