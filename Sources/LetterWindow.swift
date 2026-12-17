import AppKit

final class LetterFrame: NSWindow {
    var dismissGuide: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismissGuide?() }
}

final class LetterWindow: NSObject, NSWindowDelegate {
    let window: LetterFrame
    let start: PlainButton
    let feedback: FeedbackWord
    let guide: FeedbackGuide
    let letter: NSTextView
    var onWrite: (() -> Void)?

    override init() {
        let size = NSSize(width: 552, height: 328)
        let w = LetterFrame(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: .borderless, backing: .buffered, defer: false)
        window = w
        w.title = "欢迎信"
        w.isRestorable = false
        w.isReleasedWhenClosed = false
        w.isMovableByWindowBackground = true
        w.hasShadow = true
        w.backgroundColor = Theme.paper
        w.tabbingMode = .disallowed

        let page = w.contentView!
        let inset: CGFloat = 60
        let measure = size.width - 2 * inset
        let letterFont = NSFont(name: "SongtiSC-Regular", size: 17) ?? Face.regular(17)
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 32
        paragraph.maximumLineHeight = 32
        paragraph.paragraphSpacing = 17
        let text = """
            你好，感谢你使用 Mejournal。
            如果在使用过程中遇到了任何问题，或是有各种建议，\u{2028}欢迎随时在设置里向我们反馈。
            希望你喜欢。
            """
        let body = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: letterFont, .foregroundColor: Theme.ink,
                .paragraphStyle: paragraph, .kern: 0.4,
            ])
        let word = (text as NSString).range(of: "反馈")
        body.addAttribute(.foregroundColor, value: Theme.accent, range: word)
        // Balance the visible text and signature together, independently of Start.
        let margin: CGFloat = 70
        let letter = NSTextView(frame: NSRect(x: inset, y: margin + 32, width: measure, height: 168))
        self.letter = letter
        letter.isEditable = false
        letter.isSelectable = false
        letter.drawsBackground = false
        letter.textContainerInset = .zero
        letter.textContainer!.lineFragmentPadding = 0
        letter.textStorage!.setAttributedString(body)
        page.addSubview(letter)

        // Keep the hover area and the marker aligned with the typeset glyphs.
        let layout = letter.layoutManager!
        let container = letter.textContainer!
        layout.ensureLayout(for: container)
        let glyphs = layout.glyphRange(forCharacterRange: word, actualCharacterRange: nil)
        let box = layout.boundingRect(forGlyphRange: glyphs, in: container)
        let line = layout.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let baseline = line.minY + layout.location(forGlyphAt: glyphs.location).y
        let target = NSRect(x: box.minX - 3, y: baseline - 19, width: box.width + 6, height: 26)
        feedback = FeedbackWord("反馈", page.convert(target, from: letter))
        feedback.setAccessibilityHelp("停留或点按观看演示。在 Mejournal 菜单打开设置，选择反馈。")
        page.addSubview(feedback)
        guide = FeedbackGuide(anchor: feedback)

        if let url = Bundle.main.url(forResource: "wordmark", withExtension: "svg"),
            let image = NSImage(contentsOf: url)
        {
            image.isTemplate = true
            let sign = NSImageView(frame: NSRect(x: size.width - inset - 78, y: margin, width: 78, height: 24))
            sign.imageScaling = .scaleProportionallyUpOrDown
            sign.contentTintColor = Theme.ink
            sign.image = image
            sign.setAccessibilityLabel("Mejournal")
            page.addSubview(sign)
        }
        start = PlainButton("开始", NSRect(x: size.width - 78, y: 14, width: 60, height: 40))
        start.font = NSFontManager.shared.convert(letterFont, toSize: 16)
        start.active = true
        start.keyEquivalent = "\r"
        start.keyEquivalentModifierMask = []
        start.setAccessibilityHelp("写今天的日记")
        page.addSubview(start)
        super.init()
        w.delegate = self
        w.dismissGuide = { [weak self] in self?.guide.hide() }
        start.onTap = { [weak self] in
            self?.guide.hide()
            self?.window.orderOut(nil)
            self?.onWrite?()
        }
    }

    func windowDidResignKey(_ notification: Notification) { guide.hide() }
    func windowDidMove(_ notification: Notification) { guide.reposition() }
}
