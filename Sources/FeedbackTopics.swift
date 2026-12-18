import AppKit

final class TopicControl: PlainButton {
    enum Kind { case type, feature, list }
    let kind: Kind
    init(_ text: String, kind: Kind, frame: NSRect) {
        self.kind = kind
        super.init(text, frame, size: 13)
        font = MessageFace.body(kind == .list ? 14 : 13)
        if kind != .list { setAccessibilityRole(.checkBox) }
    }
    required init?(coder: NSCoder) { fatalError() }
    var selected: Bool = false {
        didSet {
            setAccessibilityValue(selected ? 1 : 0)
            needsDisplay = true
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        let y = bounds.midY
        var ink: NSColor = Theme.ink
        if kind == .type {
            (selected ? Theme.accent : (over ? Theme.noteMark : Theme.wash)).setFill()
            bounds.fill()
            if selected { ink = Theme.paper }
        } else if kind == .feature {
            if over {
                Theme.wash.setFill()
                bounds.fill()
            }
            let box = NSRect(x: 6, y: y - 6, width: 12, height: 12)
            if selected {
                Theme.accent.setFill()
                box.fill()
                Theme.paper.setStroke()
                let check = NSBezierPath()
                check.lineWidth = 1.3
                check.move(to: NSPoint(x: 8.5, y: y))
                check.line(to: NSPoint(x: 11.2, y: y + 2.5))
                check.line(to: NSPoint(x: 16, y: y - 3))
                check.stroke()
            } else {
                let outline = NSBezierPath(rect: box)
                outline.lineWidth = 0.85
                Theme.thread.setStroke()
                outline.stroke()
            }
        } else {
            ink = selected || over ? Theme.accent : Theme.muted
            let chevron = NSBezierPath()
            let x = bounds.width - 7
            chevron.move(to: NSPoint(x: x - 4, y: y - 2))
            chevron.line(to: NSPoint(x: x, y: y + 2))
            chevron.line(to: NSPoint(x: x + 4, y: y - 2))
            chevron.lineWidth = 1.25
            ink.setStroke()
            chevron.stroke()
        }
        let str = NSAttributedString(string: title, attributes: [.font: font!, .foregroundColor: ink])
        switch kind {
        case .type: Draw.draw(str, centeredIn: bounds)
        case .feature: Draw.draw(str, leftAlignedAt: 26, centerY: y)
        case .list: Draw.draw(str, rightAlignedTo: bounds.maxX - 23, centerY: y)
        }
        if window?.firstResponder === self && window?.isKeyWindow == true {
            Draw.frame(bounds.insetBy(dx: 0.5, dy: 0.5), color: Theme.accent, scale: 1)
        }
    }
}

final class TopicList: NSView {
    let options = [tr("writing"), tr("notes"), tr("calendar"), tr("search"), tr("images"), tr("formatting"), tr("icon"), tr("theme"), tr("installation"), tr("other")]
    let box = NSRect(x: 30, y: 5, width: 382, height: 183)
    let reset = PlainButton(tr("reset"), NSRect(x: 37, y: 9, width: 84, height: 28))
    let done = PlainButton(tr("done"), NSRect(x: 321, y: 9, width: 84, height: 28))
    var onChange: (() -> Void)?
    private(set) var choices: [TopicControl] = []
    var calendarChoice: TopicControl { choices[2] }
    var chosen: [String] { choices.filter(\.selected).map(\.title) }
    override var acceptsFirstResponder: Bool { true }
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 442, height: 286))
        isHidden = true
        for (i, text) in options.enumerated() {
            let item = TopicControl(
                text, kind: .feature,
                frame: NSRect(x: 40 + (i % 2) * 183, y: 154 - (i / 2) * 27, width: 178, height: 27))
            item.onTap = { [weak self, weak item] in
                item?.selected.toggle()
                self?.onChange?()
            }
            choices.append(item)
            addSubview(item)
        }
        reset.onTap = { [weak self] in self?.clear() }
        done.onTap = { [weak self] in self?.hide() }
        for b in [reset, done] {
            b.font = MessageFace.body(13)
            addSubview(b)
        }
        done.active = true
    }
    required init?(coder: NSCoder) { fatalError() }
    func clear() {
        choices.forEach { $0.selected = false }
        onChange?()
    }
    func show() {
        isHidden = false
        window?.makeFirstResponder(self)
    }
    func hide() {
        if !isHidden {
            isHidden = true
            window?.makeFirstResponder(nil)
        }
    }
    override func mouseDown(with event: NSEvent) {
        if !box.contains(convert(event.locationInWindow, from: nil)) { hide() }
    }
    override func cancelOperation(_ sender: Any?) { hide() }
    override func keyDown(with event: NSEvent) {
        if [36, 53, 76].contains(event.keyCode) {
            hide()
            return
        }
        super.keyDown(with: event)
    }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 9
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.13)
        shadow.set()
        Theme.sheet.setFill()
        box.fill()
        NSGraphicsContext.restoreGraphicsState()
        Draw.frame(box, color: Theme.line, scale: 1)
        Draw.rule(at: 41, from: 40, to: 402, color: Theme.line, scale: 1)
    }
}
