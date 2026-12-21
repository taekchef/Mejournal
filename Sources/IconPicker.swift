import AppKit

enum AppIcon: String, CaseIterable {
    case mark, signature, me = "Me", wordmark = "Mejournal", initial = "M", initials = "mj"

    /// Leaving the bundle's own icon alone lets the Dock draw its layers.
    static let primary: AppIcon = {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") as? String
        return name.flatMap(AppIcon.init(rawValue:)) ?? .mark
    }()

    var preview: NSImage? {
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "icns", subdirectory: "AppIcons")
        else { return nil }
        return NSImage(contentsOf: url)
    }

    var title: String {
        switch self {
        case .mark: return tr("mark")
        case .signature: return tr("signature")
        default: return rawValue
        }
    }
}

/// The checkmark always describes the running bundle. Only a successful
/// restart can select a different icon.
final class IconPicker: NSObject {
    private var buttons: [AppIconButton] = []
    private let caption = NSTextField(wrappingLabelWithString: tr("dockInfo"))
    var request: ((AppIcon) -> Void)?
    var preparing = false {
        didSet {
            caption.stringValue = tr(preparing ? "iconPreparing" : "dockInfo")
            for button in buttons { button.isEnabled = !preparing && button.image != nil }
        }
    }

    @objc private func choose(_ button: AppIconButton) {
        for choice in buttons { choice.state = choice.icon == .primary ? .on : .off }
        guard !preparing, button.icon != .primary else { return }
        request?(button.icon)
    }

    func populate(_ content: NSView) {
        for (index, icon) in AppIcon.allCases.enumerated() {
            let button = AppIconButton(icon)
            button.frame = NSRect(x: 26 + index % 3 * 132, y: 155 - index / 3 * 122, width: 126, height: 116)
            button.image = icon.preview
            button.isEnabled = button.image != nil
            button.state = icon == .primary ? .on : .off
            button.target = self
            button.action = #selector(choose(_:))
            content.addSubview(button)
            buttons.append(button)
        }
        caption.font = .systemFont(ofSize: 12)
        caption.textColor = Theme.muted
        caption.alignment = .center
        caption.frame = NSRect(x: 16, y: 0, width: 410, height: 30)
        content.addSubview(caption)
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
