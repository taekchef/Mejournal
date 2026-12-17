import AppKit

enum AppIcon: String, CaseIterable {
    case mark, signature, me = "Me", wordmark = "Mejournal", initial = "M", initials = "mj"

    var title: String {
        switch self {
        case .mark: return "飞页（默认）"
        case .signature: return "飞页与字标"
        default: return rawValue
        }
    }

    func image(in appearance: IconAppearance) -> NSImage? {
        guard let url = Bundle.main.url(forResource: "\(rawValue)-\(appearance.surface.rawValue)",
                                        withExtension: "png", subdirectory: "AppIcons"),
              let image = NSImage(contentsOf: url) else { return nil }
        return appearance.render(image)
    }
}

/// The running app owns the Dock image. Leave Finder's copy of the signed bundle intact.
final class IconPicker: NSObject {
    private let defaults: UserDefaults
    private let key = "MejournalAppIcon"
    private var observation: NSKeyValueObservation?
    private static let styleKeys = ["AppleIconAppearanceTheme", "AppleIconAppearanceTintColor"]
    private var appearance: IconAppearance?
    private var buttons: [AppIconButton] = []
    private(set) var selected: AppIcon = .mark
    private(set) lazy var panel = makePanel()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        observation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            self?.refreshAppearance()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(refreshAppearance),
                                               name: NSApplication.didBecomeActiveNotification, object: NSApp)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshAppearance),
                                               name: NSColor.systemColorsDidChangeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refreshAppearance),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        for key in Self.styleKeys {
            UserDefaults.standard.addObserver(self, forKeyPath: key, options: [], context: nil)
        }
    }

    deinit {
        for key in Self.styleKeys { UserDefaults.standard.removeObserver(self, forKeyPath: key) }
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                               change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        DispatchQueue.main.async { [weak self] in self?.refreshAppearance() }
    }

    func restore() {
        if let name = defaults.string(forKey: key), let icon = AppIcon(rawValue: name), icon != .mark {
            selected = icon
            refreshAppearance()
        }
    }

    @objc private func refreshAppearance() {
        guard selected != .mark || !buttons.isEmpty else { return }
        let current = IconAppearance.current()
        guard appearance != current else { return }
        appearance = current
        if selected != .mark {
            let image = selected.image(in: current)
            NSApp.applicationIconImage = image
            if image == nil { selected = .mark }
        }
        refreshButtons()
    }

    private func refreshButtons() {
        let current = appearance ?? IconAppearance.current()
        appearance = current
        for button in buttons {
            button.image = button.icon.image(in: current)
            button.isEnabled = button.image != nil || button.icon == .mark
            button.state = button.icon == selected ? .on : .off
        }
    }

    @objc func show(_ sender: Any?) {
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func choose(_ button: AppIconButton) {
        selected = button.icon
        if selected == .mark {
            defaults.removeObject(forKey: key)
            NSApp.applicationIconImage = nil
        } else {
            defaults.set(selected.rawValue, forKey: key)
            NSApp.applicationIconImage = button.image
        }
        for choice in buttons { choice.state = choice.icon == selected ? .on : .off }
    }

    private func makePanel() -> NSPanel {
        let frame = NSRect(x: 0, y: 0, width: 438, height: 360)
        let panel = NSPanel(contentRect: frame, styleMask: [.titled, .closable, .fullSizeContentView],
                            backing: .buffered, defer: false)
        panel.title = "应用图标"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.backgroundColor = Theme.paper
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.tabbingMode = .disallowed
        let close = panel.standardWindowButton(.closeButton)
        close?.keyEquivalent = "w"
        close?.keyEquivalentModifierMask = .command
        let content = panel.contentView!
        let heading = NSTextField(labelWithString: panel.title)
        heading.font = Face.bold(18)
        heading.textColor = Theme.ink
        heading.alignment = .center
        heading.frame = NSRect(x: 0, y: 308, width: frame.width, height: 30)
        content.addSubview(heading)

        for (index, icon) in AppIcon.allCases.enumerated() {
            let button = AppIconButton(icon)
            button.frame = NSRect(x: 24 + index % 3 * 132, y: 176 - index / 3 * 128, width: 126, height: 120)
            button.target = self
            button.action = #selector(choose(_:))
            content.addSubview(button)
            buttons.append(button)
        }
        let caption = NSTextField(labelWithString: "打开 Mejournal 时，程序坞会显示所选图标。访达保持不变。")
        caption.font = .systemFont(ofSize: 12)
        caption.textColor = Theme.muted
        caption.alignment = .center
        caption.frame = NSRect(x: 0, y: 17, width: frame.width, height: 18)
        content.addSubview(caption)
        refreshButtons()
        panel.center()
        return panel
    }
}

private final class AppIconButton: NSButton {
    let icon: AppIcon
    private var hovering = false { didSet { needsDisplay = true } }

    init(_ icon: AppIcon) {
        self.icon = icon
        super.init(frame: .zero)
        title = icon.title
        setButtonType(.radio)
        setAccessibilityRole(.radioButton)
        isBordered = false
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let selected = state == .on
        if selected || hovering || isHighlighted {
            (selected || isHighlighted ? Theme.wash : Theme.sheet).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 15, yRadius: 15).fill()
        }
        let artwork = NSRect(x: bounds.midX - 47, y: 1, width: 94, height: 94)
        image?.draw(in: artwork, from: .zero, operation: .sourceOver, fraction: isHighlighted ? 0.75 : 1,
                    respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        let label = Draw.text(title, size: 13, color: isEnabled ? Theme.ink : Theme.faint, bold: selected)
        Draw.draw(label, centeredIn: NSRect(x: 0, y: 90, width: bounds.width, height: 22))
        if selected {
            let badge = NSRect(x: artwork.maxX - 21, y: artwork.maxY - 25, width: 18, height: 18)
            Theme.accent.setFill()
            NSBezierPath(ovalIn: badge).fill()
            let tick = NSBezierPath()
            tick.move(to: NSPoint(x: badge.minX + 5, y: badge.minY + 9))
            tick.line(to: NSPoint(x: badge.minX + 8, y: badge.minY + 12))
            tick.line(to: NSPoint(x: badge.minX + 13, y: badge.minY + 6))
            tick.lineWidth = 1.8
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            Theme.paper.setStroke()
            tick.stroke()
        }
    }
}
