import AppKit

/// Keep the preview on the page so reading it never takes focus from the editor.
final class UpdateButton: PlainButton {
    private let update: UpdateManifest
    private var pending: Timer?
    private var preview: UpdatePreview?

    init(_ title: String, update: UpdateManifest) {
        self.update = update
        super.init(title, .zero, size: 12)
        setAccessibilityHelp(update.releaseNotes ?? tr("updateHelp"))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var over: Bool {
        didSet { hover(over) }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        dismiss()
        let center = NotificationCenter.default
        if let window { center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window) }
        if let newWindow {
            center.addObserver(self, selector: #selector(dismiss), name: NSWindow.didResignKeyNotification, object: newWindow)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    private func hover(_ inside: Bool) {
        pending?.invalidate()
        if inside == (preview != nil) { return }
        // As in the welcome letter, allow time to cross from the word to the paper.
        pending = Timer.scheduledTimer(withTimeInterval: inside ? 0.18 : 0.2, repeats: false) { [weak self] _ in
            guard let self else { return }
            if inside && self.over { self.show() }
            else if !self.over && self.preview?.isHovering != true { self.dismiss() }
        }
    }

    private func show() {
        guard let window, let page = window.contentView, window.attachedSheet == nil else { return }
        let y = ceil(page.convert(bounds, from: self).maxY) + 5
        let card = UpdatePreview(version: update.version, sections: update.sections(),
                                 maxHeight: window.minSize.height - y - 14)
        card.frame.origin = NSPoint(x: page.bounds.maxX - card.frame.width - 14, y: y)
        card.autoresizingMask = [.minXMargin, .maxYMargin]
        card.onHover = { [weak self] inside in self?.hover(inside) }
        page.addSubview(card)
        preview = card
    }

    @objc private func dismiss() {
        pending?.invalidate()
        preview?.removeFromSuperview()
        preview = nil
    }
}

final class UpdatePreview: HoverView {
    init(version: String, sections: [ReleaseSection], maxHeight: CGFloat) {
        let width: CGFloat = 344
        let inset: CGFloat = 18
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 0))

        let content = FlippedView(frame: bounds)
        let number = label(version, font: Face.regular(13), color: Theme.muted, x: 0, y: 25)
        number.frame.origin.x = width - inset - number.frame.width
        content.addSubview(number)
        var groups = sections
        let indent: CGFloat = groups.isEmpty ? 0 : 13
        if groups.isEmpty { groups = [ReleaseSection(title: "Mejournal", items: [tr("updateHelp")])] }

        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        var y: CGFloat = 0
        for (index, section) in groups.enumerated() {
            y += 25
            let end = index == 0 ? number.frame.minX - 10 : width - inset
            let title = label(section.title, font: Face.bold(15), color: Theme.accent, x: inset, y: y)
            title.frame.size.width = min(title.frame.width, end - inset)
            title.lineBreakMode = .byTruncatingTail
            content.addSubview(title)
            let from = title.frame.maxX + 10
            if from < end { content.addSubview(rule(NSRect(x: from, y: y, width: end - from, height: 1))) }
            y += 12
            for line in section.items {
                y += 6
                let text = NSTextField(wrappingLabelWithString: "")
                text.attributedStringValue = NSAttributedString(string: line, attributes: [
                    .font: Face.regular(14), .foregroundColor: Theme.ink, .paragraphStyle: style
                ])
                // Measure with the cell's actual text insets, including at a line break.
                var row = NSRect(x: inset + indent, y: y, width: width - inset * 2 - indent, height: .greatestFiniteMagnitude)
                row.size.height = ceil(text.cell!.cellSize(forBounds: row).height)
                text.frame = row
                if indent > 0 {
                    content.addSubview(label("•", font: .systemFont(ofSize: 11), color: Theme.accent, x: inset, y: y + 10))
                }
                content.addSubview(text)
                y = text.frame.maxY
            }
        }
        content.frame.size.height = y + inset
        frame.size.height = min(maxHeight, content.frame.height)
        if content.frame.height > maxHeight {
            let scroll = NSScrollView(frame: bounds.insetBy(dx: 1, dy: 1))
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.scrollerStyle = .overlay
            scroll.autohidesScrollers = true
            content.frame.size.width = scroll.contentSize.width
            scroll.documentView = content
            addSubview(scroll)
        } else {
            addSubview(content)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        Theme.sheet.setFill()
        bounds.fill()
        Draw.frame(bounds, color: Theme.line, scale: window?.backingScaleFactor ?? 2)
    }
}
