import AVFoundation
import AppKit

/// The word itself is part of the letter. Only its highlight is drawn here.
final class FeedbackWord: PlainButton {
    var onHover: ((Bool) -> Void)?
    override var over: Bool { didSet { onHover?(over) } }
    override func draw(_ dirtyRect: NSRect) {
        let hot = over || active || isHighlighted
        let height: CGFloat = hot ? 9 : 7
        let y = isFlipped ? bounds.maxY - 3 - height : 3
        Theme.accent.withAlphaComponent(hot ? 0.33 : 0.22).setFill()
        NSRect(x: 3, y: y, width: bounds.width - 6, height: height).fill()
        if window?.firstResponder === self && window?.isKeyWindow == true {
            Draw.frame(bounds, color: Theme.thread, scale: window?.backingScaleFactor ?? 2)
        }
    }
}

private final class MovieView: HoverView {
    let video = AVPlayerLayer()
    var replay: (() -> Void)?
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        video.videoGravity = .resizeAspect
        layer?.addSublayer(video)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        video.frame = bounds.insetBy(dx: 1, dy: 1)
    }
    override func draw(_ dirtyRect: NSRect) {
        Draw.frame(bounds, color: Theme.line, scale: window?.backingScaleFactor ?? 2)
    }
    override func mouseDown(with event: NSEvent) { replay?() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

final class FeedbackGuide {
    private let word: FeedbackWord
    private let surface = MovieView(frame: NSRect(x: 0, y: 0, width: 410, height: 291))
    private var pending: Timer?
    private var source: URL?
    private(set) var panel: NSPanel?
    var visible: Bool { panel?.isVisible == true }
    var ready: Bool { surface.video.isReadyForDisplay }
    var playhead: Double { surface.video.player?.currentTime().seconds ?? 0 }

    init(anchor: FeedbackWord) {
        word = anchor
        word.onHover = { [weak self] inside in self?.hover(inside) }
        word.onTap = { [weak self] in self?.show(manual: true) }
        surface.onHover = { [weak self] inside in self?.hover(inside) }
        surface.replay = { [weak self] in self?.show(manual: true) }
    }

    private func hover(_ inside: Bool) {
        pending?.invalidate()
        if inside && visible { return }
        pending = Timer.scheduledTimer(withTimeInterval: inside ? 0.18 : 0.26, repeats: false) { [weak self] _ in
            guard let self else { return }
            if inside {
                self.show(manual: false)
            } else if !self.word.over && !self.surface.isHovering {
                if self.crossingToPanel { self.hover(false) } else { self.hide() }
            }
        }
    }

    private var crossingToPanel: Bool {
        guard visible, let window = word.window, let panel else { return false }
        let anchor = window.convertToScreen(word.convert(word.bounds, to: nil))
        let point = NSEvent.mouseLocation
        let edge = panel.frame.midX > anchor.midX ? panel.frame.minX : panel.frame.maxX
        return abs(point.y - anchor.midY) <= 16 && (min(anchor.midX, edge)...max(anchor.midX, edge)).contains(point.x)
    }

    private func show(manual: Bool) {
        pending?.invalidate()
        guard let window = word.window, window.isVisible, window.isKeyWindow else { return }
        let dark = window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let name = dark ? "guide-dark" : "guide-light"
        guard let url = Bundle.main.url(forResource: name, withExtension: "mp4") else { return }
        if panel == nil {
            let p = NSPanel(
                contentRect: surface.frame, styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false)
            p.isReleasedWhenClosed = false
            p.isRestorable = false
            p.hidesOnDeactivate = true
            p.hasShadow = true
            p.backgroundColor = Theme.paper
            p.contentView = surface
            panel = p
        }
        guard let panel else { return }
        if source != url {
            let player = AVPlayer(url: url)
            player.isMuted = true
            player.actionAtItemEnd = .pause
            surface.video.player = player
            source = url
        }
        if !visible {
            panel.appearance = window.effectiveAppearance
            place(panel, beside: window)
            window.addChildWindow(panel, ordered: .above)
            panel.orderFront(nil)
        }
        word.active = true
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !manual
        let player = surface.video.player
        player?.pause()
        player?.seek(
            to: CMTime(seconds: still ? 5 : 0, preferredTimescale: 600),
            toleranceBefore: .zero, toleranceAfter: .zero)
        if !still { player?.play() }
    }

    func reposition() {
        guard visible, let panel, let window = word.window else { return }
        place(panel, beside: window)
    }

    private func place(_ panel: NSPanel, beside window: NSWindow) {
        guard let screen = window.screen ?? NSScreen.main else { return }
        let space = screen.visibleFrame.insetBy(dx: 12, dy: 12)
        let anchor = window.convertToScreen(word.convert(word.bounds, to: nil))
        panel.setFrame(Self.frame(in: space, paper: window.frame, anchor: anchor), display: true)
    }

    static func frame(in space: NSRect, paper: NSRect, anchor: NSRect) -> NSRect {
        let gap: CGFloat = 10
        let right = space.maxX - paper.maxX - gap
        let left = paper.minX - space.minX - gap
        // Keep the signature and Start visible, even when the letter is near a screen edge.
        let available: CGFloat
        let edge: CGFloat
        if right >= 320 {
            available = right
            edge = paper.maxX + gap
        } else if left >= 320 {
            available = left
            edge = paper.minX - gap
        } else {
            available = anchor.minX - space.minX - gap
            edge = anchor.minX - gap
        }
        let width = min(410, available)
        let height = ((width - 2) * 450 / 636).rounded() + 2
        let x = right >= 320 ? edge : edge - width
        let y = max(space.minY, min(space.maxY - height, anchor.midY - height / 2))
        return NSRect(x: x, y: y, width: width, height: height)
    }

    func hide() {
        pending?.invalidate()
        word.active = false
        surface.video.player?.pause()
        if let p = panel {
            p.parent?.removeChildWindow(p)
            p.orderOut(nil)
        }
        surface.isHovering = false
        pending?.invalidate()
    }
}
