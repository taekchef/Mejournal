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
        w.title = tr("letter")
        w.isRestorable = false
        w.isReleasedWhenClosed = false
        w.isMovableByWindowBackground = true
        w.hasShadow = true
        w.backgroundColor = Theme.paper
        w.tabbingMode = .disallowed

        let page = w.contentView!
        let inset: CGFloat = 60
        let measure = size.width - 2 * inset
        let letterFont = Face.regular(17)
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 32
        paragraph.maximumLineHeight = 32
        paragraph.paragraphSpacing = 17
        // The translator marks the word in place, so casing and word order may vary.
        let parts = tr("invitation").components(separatedBy: CharacterSet(charactersIn: "[]"))
        let prefix = tr("hello") + "\n" + parts[0]
        let link = parts[1]
        let text = prefix + link + parts[2] + "\n" + tr("closing")
        let body = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: letterFont, .foregroundColor: Theme.ink,
                .paragraphStyle: paragraph, .kern: 0.4,
            ])
        var word = NSRange(location: prefix.utf16.count, length: link.utf16.count)
        body.addAttribute(.foregroundColor, value: Theme.accent, range: word)
        // Balance the visible text and signature together, independently of Start.
        let margin: CGFloat = 70
        let letter = NSTextView(frame: NSRect(x: inset, y: margin + 32, width: measure, height: 244))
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
        var lineRange = NSRange()
        _ = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: word.location),
                                    effectiveRange: &lineRange)
        if NSMaxRange(layout.characterRange(forGlyphRange: lineRange, actualGlyphRange: nil)) < NSMaxRange(word) {
            // A CJK line may wrap inside the link. Keep the entire hit target on one line.
            body.insert(NSAttributedString(string: "\u{2028}", attributes: body.attributes(
                at: word.location - 1, effectiveRange: nil)), at: word.location)
            word.location += 1
            letter.textStorage!.setAttributedString(body)
            layout.ensureLayout(for: container)
        }
        let textHeight = ceil(layout.usedRect(for: container).height)
        let height = max(size.height, textHeight + 166)
        w.setContentSize(NSSize(width: size.width, height: height))
        letter.frame = NSRect(x: inset, y: margin + 32, width: measure, height: textHeight + 2)
        let glyphs = layout.glyphRange(forCharacterRange: word, actualCharacterRange: nil)
        let box = layout.boundingRect(forGlyphRange: glyphs, in: container)
        let line = layout.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let baseline = line.minY + layout.location(forGlyphAt: glyphs.location).y
        let target = NSRect(x: box.minX - 3, y: baseline - 19, width: box.width + 6, height: 26)
        feedback = FeedbackWord(link, page.convert(target, from: letter))
        feedback.setAccessibilityHelp(tr("demoHelp"))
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
        let buttonFont = NSFontManager.shared.convert(letterFont, toSize: 16)
        let buttonWidth = ceil((tr("begin") as NSString).size(withAttributes: [.font: buttonFont]).width) + 28
        start = PlainButton(tr("begin"), NSRect(x: size.width - 18 - buttonWidth, y: 14, width: buttonWidth, height: 40))
        start.font = buttonFont
        start.active = true
        start.keyEquivalent = "\r"
        start.keyEquivalentModifierMask = []
        start.setAccessibilityHelp(tr("writeToday"))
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
