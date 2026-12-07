import AppKit

struct Failure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// A short message at the bottom of the window when something could not be done.
final class NoticeView: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")
    private var timer: Timer?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 320, height: 44))
        isHidden = true
        label.font = Face.regular(12)
        label.textColor = Theme.ink
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ message: String) {
        label.stringValue = message
        let measured = NSAttributedString(string: message, attributes: [.font: Face.regular(12)])
        let height = ceil(measured.boundingRect(with: NSSize(width: 290, height: 10_000), options: [.usesLineFragmentOrigin]).height)
        frame.size = NSSize(width: 320, height: height + 20)
        label.frame = NSRect(x: 15, y: 10, width: 290, height: height)
        reposition()
        isHidden = false
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in self?.isHidden = true }
    }

    func reposition() {
        guard let parent = superview, !isHidden else { return }
        frame.origin = NSPoint(x: parent.bounds.width - frame.width - 20, y: parent.bounds.height - frame.height - 20)
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.sheet.setFill()
        bounds.fill()
        Draw.frame(bounds, color: Theme.line, scale: window?.backingScaleFactor ?? 2)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
