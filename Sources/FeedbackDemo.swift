import AppKit

/// Only runs while the guide is showing. The real journal and the writer's
/// feedback draft are never inspected or used as the demonstration surface.
final class FeedbackDemoView: HoverView {
    var replay: (() -> Void)?
    private var clock: Timer?
    private var scene: FeedbackDemo?
    private let duration: TimeInterval = 11.7

    func play(still: Bool) {
        stop()
        guard let demo = FeedbackDemo(appearance: effectiveAppearance) else { return }
        scene = demo
        demo.advance(to: still ? 4.1 : 0)
        needsDisplay = true
        guard !still else { return }
        let start = ProcessInfo.processInfo.systemUptime
        clock = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            guard let self, let scene = self.scene else {
                timer.invalidate()
                return
            }
            let time = ProcessInfo.processInfo.systemUptime - start
            scene.advance(to: min(time, self.duration))
            self.needsDisplay = true
            if time >= self.duration {
                timer.invalidate()
                self.clock = nil
            }
        }
    }

    func stop() {
        clock?.invalidate()
        clock = nil
        scene = nil
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.paper.setFill()
        bounds.fill()
        scene?.draw(in: bounds.insetBy(dx: 1, dy: 1))
        Draw.frame(bounds, color: Theme.line, scale: window?.backingScaleFactor ?? 2)
    }

    override func mouseDown(with event: NSEvent) { replay?() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// Keep just the visible state of the sample form. The cursor and zoom can
/// move independently without asking AppKit to draw all the controls again.
private final class FeedbackDemo {
    private let menu: NSMenu
    private let selected: Int
    private let app: NSImage
    private let prefs: SettingsWindow
    private let tab: NSPoint
    private let windowOrigin = NSPoint(x: 97, y: 58)
    private let width: CGFloat = 636, height: CGFloat = 450
    private let sample = tr("demoText")
    private let heading = tr("demoTitle")
    private var settings: NSImage?
    private var time: TimeInterval = 0

    init?(appearance: NSAppearance) {
        guard let menu = NSApp.mainMenu?.items.first?.submenu,
            let index = menu.items.firstIndex(where: { $0.action == #selector(AppDelegate.openSettings(_:)) })
        else { return nil }
        self.menu = menu
        selected = index

        // A new blank page with no Store. Neither sample window is ordered on screen.
        let page = PageView()
        let paper = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 586, height: 388),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        paper.titleVisibility = .hidden
        paper.titlebarAppearsTransparent = true
        paper.backgroundColor = Theme.paper
        paper.appearance = appearance
        paper.contentView = page
        let day = Clock.today(now: Date())
        page.sheet.dateButton.date = day
        page.sheet.todayButton.isHidden = true
        page.sheet.placeholder.say(SheetView.idleWords(for: day, today: day))
        page.layoutNow()
        guard let image = Self.render(paper) else { return nil }
        app = image

        let form = SettingsWindow(picker: IconPicker(), publish: { _, _ in throw CancellationError() })
        form.window.appearance = appearance
        form.send.onTap = nil
        prefs = form
        let button = form.feedbackTab
        tab = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
    }

    private static func render(_ window: NSWindow) -> NSImage? {
        guard let view = window.contentView?.superview else { return nil }
        view.layoutSubtreeIfNeeded()
        let size = view.bounds.size
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2),
                pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        bitmap.size = size
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            view.cacheDisplay(in: view.bounds, to: bitmap)
        }
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
    }

    func advance(to t: TimeInterval) {
        let previous = time
        time = t
        guard t >= 2.32 else { return }
        var changed = settings == nil
        func crossed(_ start: TimeInterval) -> Bool { previous < start && start <= t }
        if crossed(3.86) {
            prefs.select(.feedback)
            changed = true
        }
        let titleCount = min(heading.count, max(0, Int(floor((t - 4.73) * Double(heading.count))) + 1))
        if prefs.titleField.stringValue.count != titleCount {
            prefs.titleField.stringValue = String(heading.prefix(titleCount))
            changed = true
        }
        if crossed(5.83) {
            prefs.suggestion.selected = true
            changed = true
        }
        if crossed(6.63) {
            prefs.list.show()
            changed = true
        }
        if crossed(7.50) {
            prefs.list.calendarChoice.selected = true
            prefs.list.onChange?()
            changed = true
        }
        if crossed(8.36) {
            prefs.list.hide()
            changed = true
        }
        let count = min(sample.count, max(0, Int(floor((t - 9.4) * Double(sample.count) / 1.2)) + 1))
        if prefs.editor.string.count != count {
            prefs.editor.string = String(sample.prefix(count))
            prefs.editor.didChangeText()
            changed = true
        }
        if changed { settings = Self.render(prefs.window) }
    }

    func draw(in bounds: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.clip(to: bounds)
        cg.translateBy(x: bounds.minX, y: bounds.minY)
        cg.scaleBy(x: bounds.width / width, y: bounds.height / height)
        let t = CGFloat(time)
        let dark = prefs.window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        func smooth(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
            let u = min(1, max(0, (t - a) / (b - a)))
            return u * u * (3 - 2 * u)
        }
        func rect(_ r: NSRect, _ color: NSColor, _ radius: CGFloat = 0) {
            color.setFill()
            NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
        }
        func line(
            _ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 14, _ bold: Bool = false,
            _ color: NSColor = .labelColor
        ) {
            let f = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
            let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: color])
            a.draw(at: NSPoint(x: x, y: y - a.size().height / 2))
        }
        func shadow(_ r: NSRect, _ fill: NSColor, _ radius: CGFloat, _ blur: CGFloat) {
            NSGraphicsContext.saveGraphicsState()
            let sh = NSShadow()
            sh.shadowOffset = NSSize(width: 0, height: -4)
            sh.shadowBlurRadius = blur
            sh.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.40 : 0.20)
            sh.set()
            rect(r, fill, radius)
            NSGraphicsContext.restoreGraphicsState()
        }
        func window(_ capture: NSImage, at: NSPoint, alpha: CGFloat = 1) {
            let bounds = NSRect(origin: at, size: capture.size)
            cg.saveGState()
            cg.setAlpha(alpha)
            shadow(bounds, Theme.paper, 14, 18)
            NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).addClip()
            capture.draw(
                in: bounds, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true,
                hints: [.interpolation: NSImageInterpolation.high.rawValue])
            cg.restoreGState()
        }
        let settle = smooth(2.19, 2.93)
        let read = smooth(3.70, 4.52)
        // Keep the full application menu in frame, including its update controls.
        let menuY: CGFloat = 30
        let menuHeight = menu.items.reduce(CGFloat(14)) { $0 + ($1.isSeparatorItem ? 9 : 25) }
        let zoom = min(1.48, height / (menuY + menuHeight + 14))
        let scale = zoom - (zoom - 1) * settle + 0.18 * read
        cg.scaleBy(x: scale, y: scale)
        cg.translateBy(x: -48 * read, y: -47 * read)
        let desktop =
            dark
            ? NSColor(srgbRed: 0.13, green: 0.17, blue: 0.15, alpha: 1)
            : NSColor(srgbRed: 0.79, green: 0.83, blue: 0.79, alpha: 1)
        rect(NSRect(x: 0, y: 0, width: width, height: height), desktop)
        window(app, at: NSPoint(x: 25, y: 44))
        let bg = dark ? NSColor(white: 0.16, alpha: 0.97) : NSColor(white: 0.97, alpha: 0.97)
        rect(NSRect(x: 0, y: 0, width: width, height: 30), bg)
        let open = t >= 0.94 && t < 2.32
        if open { rect(NSRect(x: 39, y: 2, width: 92, height: 26), .labelColor.withAlphaComponent(0.13), 7) }
        line("", 15, 14, 17, true)
        line("Mejournal", 49, 15, 14, true)
        var x: CGFloat = 143
        for m in (NSApp.mainMenu?.items ?? []).dropFirst() {
            line(m.title, x, 15, 14)
            x += ceil((m.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 14)]).width) + 22
        }
        var itemY: CGFloat = menuY + 7
        var hoverY: CGFloat = 0
        if open {
            let panelWidth = menu.items.map { item in
                ceil((item.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 14)]).width) + 76
            }.max() ?? 212
            let panel = NSRect(x: 39, y: menuY, width: panelWidth, height: menuHeight)
            shadow(panel, bg, 11, 13)
            for (i, item) in menu.items.enumerated() {
                if item.isSeparatorItem {
                    rect(NSRect(x: 55, y: itemY + 4, width: panelWidth - 33, height: 0.6), NSColor.separatorColor)
                    itemY += 9
                    continue
                }
                let chosen = (i == selected && t >= 1.66 && !(2.16..<2.23).contains(t))
                if chosen {
                    rect(NSRect(x: 44, y: itemY, width: panelWidth - 10, height: 25), NSColor.selectedContentBackgroundColor, 6)
                }
                let color: NSColor = chosen ? .white : (item.action == #selector(NSApplication.unhideAllApplications(_:)) ? .tertiaryLabelColor : .labelColor)
                if item.state == .on { line("✓", 44, itemY + 12.5, 12, true, color) }
                line(item.title, 57, itemY + 12.5, 14, false, color)
                if item.hasSubmenu { line("›", panel.maxX - 22, itemY + 11, 18, true, color) }
                if !item.keyEquivalent.isEmpty {
                    let opt = item.keyEquivalentModifierMask.contains(.option)
                    line(
                        (opt ? "⌥" : "") + "⌘" + item.keyEquivalent.uppercased(), panel.maxX - (opt ? 58 : 42), itemY + 12, 13,
                        false, chosen ? .white : .secondaryLabelColor)
                }
                if i == selected { hoverY = itemY + 12.5 }
                itemY += 25
            }
        }
        if hoverY == 0 { hoverY = menuY + 7 + CGFloat(selected) * 25 + 12.5 }
        if let settings {
            let f = smooth(2.32, 2.59)
            window(settings, at: NSPoint(x: windowOrigin.x, y: windowOrigin.y + 6 * (1 - f)), alpha: f)
            if t >= 3.86 && (t < 5.8 || t >= 275.0 / 30) && (t < 10.6 || Int(t * 2) % 2 == 0) {
                let inTitle = t >= 4.5 && t < 175.0 / 30
                let typed = inTitle ? prefs.titleField.stringValue : prefs.editor.string
                let advance = (typed as NSString).size(withAttributes: [.font: MessageFace.body(15)]).width
                rect(
                    NSRect(
                        x: windowOrigin.x + 96 + advance, y: windowOrigin.y + (inTitle ? 94 : 193),
                        width: 1.15, height: 19), Theme.accent)
            }
        }
        var pointer = NSPoint(x: 220, y: 170)
        func glide(_ to: NSPoint, _ a: CGFloat, _ b: CGFloat, _ arc: CGFloat) {
            let f = smooth(a, b)
            pointer = NSPoint(
                x: pointer.x + (to.x - pointer.x) * f, y: pointer.y + (to.y - pointer.y) * f + arc * 4 * f * (1 - f))
        }
        glide(NSPoint(x: 92, y: 14), 0.14, 0.85, -12)
        glide(NSPoint(x: 108, y: hoverY), 1.26, 1.85, 2)
        glide(
            NSPoint(x: windowOrigin.x + tab.x + 16, y: windowOrigin.y + prefs.window.frame.height - tab.y + 7), 2.66,
            3.59, 13)
        glide(NSPoint(x: windowOrigin.x + 144, y: windowOrigin.y + 102), 4.05, 4.51, -7)
        glide(NSPoint(x: windowOrigin.x + 217, y: windowOrigin.y + 103), 4.61, 5.00, 4)
        func to(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ arc: CGFloat) {
            glide(NSPoint(x: x + windowOrigin.x, y: y + windowOrigin.y), a, b, arc)
        }
        func clickTarget(_ button: NSButton, _ a: CGFloat, _ b: CGFloat, _ arc: CGFloat) {
            let p = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
            to(p.x, prefs.window.frame.height - p.y, a, b, arc)
        }
        clickTarget(prefs.suggestion, 5.21, 5.77, 3)
        clickTarget(prefs.related, 5.98, 6.58, -7)
        clickTarget(prefs.list.calendarChoice, 6.85, 7.42, 5)
        clickTarget(prefs.list.done, 7.63, 8.31, -10)
        to(179, 205, 8.51, 9.1, 9)
        to(318, 235, 9.28, 9.83, 8)
        let cursor: NSCursor = ((4.32..<5.41).contains(t) || t > 8.99) ? .iBeam : .arrow
        for click: CGFloat in [0.94, 2.20, 3.83, 4.52, 5.83, 6.63, 7.5, 8.36, 9.16] {
            let u = (t - click) / 0.39
            if u >= 0 && u < 1 {
                let radius: CGFloat = 5 + 12 * u
                let ring = NSBezierPath(
                    ovalIn: NSRect(
                        x: pointer.x - radius, y: pointer.y - radius, width: 2 * radius, height: 2 * radius))
                Theme.accent.withAlphaComponent(0.8 * (1 - u)).setStroke()
                ring.lineWidth = 1.5
                ring.stroke()
            }
        }
        let size = cursor.image.size
        cursor.image.draw(
            in: NSRect(
                x: pointer.x - cursor.hotSpot.x, y: pointer.y - cursor.hotSpot.y, width: size.width,
                height: size.height), from: .zero, operation: .sourceOver, fraction: 1 - smooth(9.94, 10.33),
            respectFlipped: true, hints: nil)
    }
}
