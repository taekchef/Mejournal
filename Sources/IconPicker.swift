import AppKit

enum AppIcon: String, CaseIterable {
    case mark, signature, me = "Me", wordmark = "Mejournal", initial = "M", initials = "mj"

    /// Leaving the bundle's own icon alone lets the Dock draw its layers.
    static let primary: AppIcon = {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") as? String
        return name.flatMap(AppIcon.init(rawValue:)) ?? .mark
    }()

    var title: String {
        switch self {
        case .mark: return tr("mark")
        case .signature: return tr("signature")
        default: return rawValue
        }
    }
}

/// The running app owns the Dock image. Leave Finder's copy of the signed bundle intact.
final class IconPicker: NSObject {
    private let defaults: UserDefaults
    private let key = "MejournalAppIcon"
    private var observation: NSKeyValueObservation?
    private var artwork: [AppIcon: NSImage] = [:]
    private var appearance: IconAppearance?
    private var buttons: [AppIconButton] = []
    private(set) var selected: AppIcon = .primary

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
        for key in IconAppearance.styleKeys {
            UserDefaults.standard.addObserver(self, forKeyPath: key, options: [], context: nil)
        }
    }

    deinit {
        for key in IconAppearance.styleKeys { UserDefaults.standard.removeObserver(self, forKeyPath: key) }
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                               change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        DispatchQueue.main.async { [weak self] in self?.refreshAppearance() }
    }

    func restore() {
        if let name = defaults.string(forKey: key), let icon = AppIcon(rawValue: name), icon != .primary {
            selected = icon
            refreshAppearance()
        }
    }

    @objc private func refreshAppearance() {
        guard selected != .primary || !buttons.isEmpty else { return }
        let current = IconAppearance()
        guard appearance != current else { return }
        appearance = current
        artwork.removeAll()
        if selected != .primary {
            let image = image(for: selected)
            applyDockImage(image)
            if image == nil { selected = .primary }
        }
        refreshButtons()
    }

    /// Reusing an existing tile view washes out the next icon on a tinted
    /// Dock. Recreate the view on both selection and appearance changes.
    private func applyDockImage(_ image: NSImage?) {
        NSApp.dockTile.contentView = nil
        NSApp.applicationIconImage = image
    }

    private func image(for icon: AppIcon) -> NSImage? {
        if let value = artwork[icon] { return value }
        artwork[icon] = icon.image(in: appearance ?? IconAppearance())
        return artwork[icon]
    }

    private func refreshButtons() {
        for button in buttons {
            button.image = image(for: button.icon)
            button.isEnabled = button.image != nil || button.icon == .primary
            button.state = button.icon == selected ? .on : .off
        }
    }

    @objc private func choose(_ button: AppIconButton) {
        selected = button.icon
        if selected == .primary {
            defaults.removeObject(forKey: key)
            applyDockImage(nil)
        } else {
            defaults.set(selected.rawValue, forKey: key)
            applyDockImage(button.image)
        }
        for choice in buttons { choice.state = choice.icon == selected ? .on : .off }
    }

    func populate(_ content: NSView) {
        for (index, icon) in AppIcon.allCases.enumerated() {
            let button = AppIconButton(icon)
            button.frame = NSRect(x: 26 + index % 3 * 132, y: 155 - index / 3 * 122, width: 126, height: 116)
            button.target = self
            button.action = #selector(choose(_:))
            content.addSubview(button)
            buttons.append(button)
        }
        let caption = NSTextField(wrappingLabelWithString: tr("dockInfo"))
        caption.font = .systemFont(ofSize: 12)
        caption.textColor = Theme.muted
        caption.alignment = .center
        caption.frame = NSRect(x: 16, y: 0, width: 410, height: 30)
        content.addSubview(caption)
        if appearance == nil { refreshAppearance() }
        else { refreshButtons() }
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
