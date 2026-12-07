import AppKit

/// Gives every text line a fixed-height box and stands the glyphs in the middle of it,
/// the way `line-height` does on a web page. The box is the paragraph's `minimumLineHeight`.
final class InkLayoutManager: NSLayoutManager {
    /// How much taller the line box is than the glyphs in it.
    private func slack(forGlyphAt location: Int) -> CGFloat {
        guard let storage = textStorage, location < numberOfGlyphs else { return 0 }
        let index = characterIndexForGlyph(at: location)
        guard let font = storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont,
              let style = storage.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle else { return 0 }
        return max(0, style.minimumLineHeight - (font.ascender - font.descender + font.leading))
    }

    /// The caret and selection follow the used rect, so it is stretched to the whole box.
    override func setLineFragmentRect(_ fragmentRect: NSRect, forGlyphRange glyphRange: NSRange, usedRect: NSRect) {
        var used = usedRect
        used.size.height += slack(forGlyphAt: glyphRange.location)
        super.setLineFragmentRect(fragmentRect, forGlyphRange: glyphRange, usedRect: used)
    }

    override func setLocation(_ location: NSPoint, forStartOfGlyphRange glyphRange: NSRange) {
        var point = location
        point.y -= slack(forGlyphAt: glyphRange.location) / 2
        super.setLocation(point, forStartOfGlyphRange: glyphRange)
    }
}

/// The words an empty page shows. It is a separate view that only paints: the words are never in
/// the editor, so they can never be typed over, selected or saved.
final class PlaceholderView: TextBlock {
    /// The one on an empty page, in the page's own voice but quieter: a grey that is plainly
    /// not ink, so that it is never taken for something that was written.
    static var page: PlaceholderView { PlaceholderView() }

    override init() { super.init() }

    private static var voice: [NSAttributedString.Key: Any] {
        var attributes = RichText.attributes(InlineStyle(), paragraph: Paragraph.body())
        attributes[.foregroundColor] = Theme.faint
        return attributes
    }

    /// Says what the day has to say for itself.
    func say(_ words: String) {
        text = NSAttributedString(string: words, attributes: PlaceholderView.voice)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The page's text view. It only ever holds the styles RichText knows how to store.
final class Editor: NSTextView {
    var onContentChange: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    /// The paragraph under the pointer on a read-only page, or nil when the pointer leaves.
    var onHoverParagraph: ((Int?) -> Void)?
    var onImage: ((_ data: Data, _ ext: String) -> Void)?
    var onCancel: (() -> Bool)?

    private var mouseArea: NSTrackingArea?

    convenience init(width: CGFloat) {
        let storage = NSTextStorage()
        let manager = InkLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: width, height: 2_000_000))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        container.heightTracksTextView = false
        manager.addTextContainer(container)
        self.init(frame: NSRect(x: 0, y: 0, width: width, height: 0), textContainer: container)

        isRichText = true
        importsGraphics = true
        allowsImageEditing = false
        allowsUndo = true
        drawsBackground = false
        textContainerInset = NSSize(width: 0, height: 0)
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        minSize = NSSize(width: 0, height: 0)
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        insertionPointColor = Theme.ink
        typingAttributes = RichText.attributes(InlineStyle(), paragraph: Paragraph.body())

        // A diary is typed, not corrected: no smart quotes, no red underlines, no link detection.
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        usesFindPanel = false
        isIncrementalSearchingEnabled = false

        registerForDraggedTypes([.fileURL] + Editor.boardTypes.map(\.type))
        setAccessibilityElement(true)
        setAccessibilityRole(.textArea)
    }

    // MARK: - Read-only pages

    override var isEditable: Bool {
        didSet {
            needsDisplay = true
            resetCursorRects()
            updateTrackingAreas()
        }
    }

    override var isOpaque: Bool { false }

    override func resetCursorRects() {
        isEditable ? super.resetCursorRects() : addCursorRect(visibleRect, cursor: .arrow)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let mouseArea = mouseArea { removeTrackingArea(mouseArea) }
        mouseArea = nil
        guard !isEditable else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        mouseArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard !isEditable, onHoverParagraph != nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard 0 <= point.y, point.y <= bounds.height else {
            onHoverParagraph?(nil)
            return
        }
        onHoverParagraph?(paragraphIndex(at: characterIndexForInsertion(at: point)))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if !isEditable { onHoverParagraph?(nil) }
    }

    override func cancelOperation(_ sender: Any?) {
        if onCancel?() != true { super.cancelOperation(sender) }
    }

    // MARK: - Paste and drop

    /// Image files that can be stored as they are.
    static let imageExtensions = ["png", "jpg", "jpeg", "gif", "webp"]
    private static let boardTypes: [(type: NSPasteboard.PasteboardType, ext: String)] = [
        (.png, "png"),
        (NSPasteboard.PasteboardType("public.jpeg"), "jpg"),
        (NSPasteboard.PasteboardType("org.webmproject.webp"), "webp"),
        (NSPasteboard.PasteboardType("com.compuserve.gif"), "gif"),
    ]

    static func image(on board: NSPasteboard) -> (Data, String)? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL] {
            for url in urls where imageExtensions.contains(url.pathExtension.lowercased()) {
                if let data = try? Data(contentsOf: url) { return (data, url.pathExtension.lowercased()) }
            }
        }
        for (type, ext) in boardTypes {
            if let data = board.data(forType: type) { return (data, ext) }
        }
        return nil
    }

    static func imageURLs(on board: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = (board.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
        return urls.filter { imageExtensions.contains($0.pathExtension.lowercased()) }
    }

    override func paste(_ sender: Any?) {
        guard isEditable else { return }
        let board = NSPasteboard.general
        if let (data, ext) = Editor.image(on: board) {
            onImage?(data, ext)
        } else if let text = board.string(forType: .string) {
            insertText(text, replacementRange: selectedRange())
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isEditable, !Editor.imageURLs(on: sender.draggingPasteboard).isEmpty { return .copy }
        return super.draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let board = sender.draggingPasteboard
        if isEditable {
            let files = Editor.imageURLs(on: board)
            if !files.isEmpty {
                for url in files {
                    if let data = try? Data(contentsOf: url) { onImage?(data, url.pathExtension.lowercased()) }
                }
                return true
            }
            if let text = board.string(forType: .string) {
                let range = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
                insertText(text, replacementRange: NSRange(location: range, length: 0))
                return true
            }
        }
        return super.performDragOperation(sender)
    }

    // MARK: - Pictures on their own lines

    /// Paragraphs that hold a picture. Text never mixes into them.
    func imageParagraphs() -> [NSRange] {
        var ranges: [NSRange] = []
        var start = 0
        let ns = string as NSString
        while start < ns.length {
            let found = ns.range(of: RichText.objectReplacement, range: NSRange(location: start, length: ns.length - start))
            guard found.location != NSNotFound else { break }
            let paragraph = ns.paragraphRange(for: found)
            if ranges.last != paragraph { ranges.append(paragraph) }
            start = NSMaxRange(paragraph)
        }
        return ranges
    }

    private func caretOutsideImages(_ location: Int) -> Int {
        for image in imageParagraphs() {
            if location == image.location + 1 { return NSMaxRange(image) }
            if location == image.location, image.location > 0 { return image.location - 1 }
        }
        return location
    }

    override func selectionRange(forProposedRange proposedRange: NSRange, granularity: NSSelectionGranularity) -> NSRange {
        var range = super.selectionRange(forProposedRange: proposedRange, granularity: granularity)
        if range.length == 0 { range.location = caretOutsideImages(range.location) }
        return range
    }

    func setCaret(at location: Int) {
        setSelectedRange(NSRange(location: caretOutsideImages(location), length: 0))
    }

    func caretAtEnd() {
        setCaret(at: string.utf16.count)
    }

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard isEditable else { return false }
        var range = affectedCharRange
        let deleting = (replacementString ?? "").isEmpty
        for image in imageParagraphs() {
            // Never cut into a picture's paragraph: take the whole line or leave it.
            if NSIntersectionRange(range, image).length > 0, !NSEqualRanges(NSUnionRange(range, image), range) {
                range = NSUnionRange(range, image)
            } else if deleting, range.length > 0, NSMaxRange(range) == image.location {
                range = NSUnionRange(range, image)
            }
        }
        if range.length == 0, range.location == 0, let first = imageParagraphs().first, first.location == 0, !(replacementString ?? "").isEmpty {
            // Typing in front of a picture that opens the page: give the words a line of their own first.
            insertNewlineBeforeFirstParagraph()
        }
        if !NSEqualRanges(range, affectedCharRange) {
            return replaceWithUndo(range, by: replacementString ?? "")
        }
        return super.shouldChangeText(in: range, replacementString: replacementString)
    }

    private func insertNewlineBeforeFirstParagraph() {
        let newline = NSAttributedString(string: "\n", attributes: RichText.attributes(InlineStyle(), paragraph: Paragraph.body()))
        if shouldChangeText(in: NSRange(location: 0, length: 0), replacementString: "\n") {
            textStorage?.insert(newline, at: 0)
            didChangeText()
            setSelectedRange(NSRange(location: 0, length: 0))
            typingAttributes = RichText.attributes(InlineStyle(), paragraph: Paragraph.body())
        }
    }

    /// Applies an edit that had to grow past what the user asked for, and still records one undo step.
    private func replaceWithUndo(_ range: NSRange, by replacement: String) -> Bool {
        let before = (string as NSString).substring(with: range)
        guard super.shouldChangeText(in: range, replacementString: before) else { return false }
        textStorage?.replaceCharacters(in: range, with: NSAttributedString(string: replacement, attributes: typingAttributes))
        didChangeText()
        setSelectedRange(NSRange(location: range.location, length: 0))
        return false
    }

    /// Puts a picture on its own paragraph and leaves the caret on the empty line after it.
    func insertImage(_ cell: ImageCell) {
        guard isEditable else { return }
        let body = RichText.attributes(InlineStyle(), paragraph: Paragraph.body())
        let picture = RichText.attachment(cell, with: [.font: Face.regular(Face.bodySize), .paragraphStyle: Paragraph.image()])
        let pictureLine = NSMutableAttributedString(attributedString: picture)
        pictureLine.append(NSAttributedString(string: "\n", attributes: [.font: Face.regular(Face.bodySize), .paragraphStyle: Paragraph.image()]))
        let blankLine = NSAttributedString(string: "\n", attributes: body)

        let paragraph = (string as NSString).paragraphRange(for: selectedRange())
        let text = (string as NSString).substring(with: paragraph)
        let isBlank = text.allSatisfy(\.isWhitespace)
        let endsWithNewline = text.hasSuffix("\n")
        let insertion: NSAttributedString
        var caret: Int
        if isBlank {
            let page = NSMutableAttributedString(attributedString: pictureLine)
            if !endsWithNewline { page.append(blankLine) }
            insertion = page
            caret = paragraph.location + 2
        } else {
            let after = NSMaxRange(paragraph)
            let extra = NSMutableAttributedString(attributedString: pictureLine)
            if !endsWithNewline { extra.append(blankLine) }
            insertion = extra
            caret = after + 2
        }
        if shouldChangeText(in: isBlank ? paragraph : NSRange(location: NSMaxRange(paragraph), length: 0), replacementString: insertion.string) {
            textStorage?.replaceCharacters(in: isBlank ? paragraph : NSRange(location: NSMaxRange(paragraph), length: 0), with: insertion)
            didChangeText()
            typingAttributes = body
            setCaret(at: caret)
        }
    }

    // MARK: - Inline styles

    /// The style in force at the caret, or across the start of a selection.
    func currentStyle() -> InlineStyle {
        let range = selectedRange()
        return InlineStyle(range.length == 0 ? typingAttributes : textStorage?.attributes(at: range.location, effectiveRange: nil) ?? [:])
    }

    /// Turns one style on or off for the selection, or for whatever is typed next at a caret.
    func toggle(_ property: WritableKeyPath<InlineStyle, Bool>) {
        guard isEditable else { return }
        let range = selectedRange()
        var target = currentStyle()
        target[keyPath: property].toggle()
        if range.length == 0 {
            typingAttributes = restyled(target, from: typingAttributes, at: range.location)
            return
        }
        guard let text = textStorage, shouldChangeText(in: range, replacementString: (string as NSString).substring(with: range)) else { return }
        var runs: [(NSRange, InlineStyle)] = []
        text.enumerateAttributes(in: range) { attributes, runRange, _ in
            var style = InlineStyle(attributes)
            style[keyPath: property] = target[keyPath: property]
            runs.append((runRange, style))
        }
        text.beginEditing()
        for (runRange, style) in runs {
            text.setAttributes(restyled(style, from: nil, at: runRange.location), range: runRange)
        }
        text.endEditing()
        didChangeText()
        setSelectedRange(range)
    }

    /// Everything that is not an inline style, such as the paragraph and a search highlight, survives a restyle.
    private func restyled(_ style: InlineStyle, from base: [NSAttributedString.Key: Any]?, at location: Int) -> [NSAttributedString.Key: Any] {
        let source = base ?? textStorage?.attributes(at: location, effectiveRange: nil) ?? [:]
        var attributes = RichText.attributes(style, paragraph: source[.paragraphStyle] as? NSParagraphStyle ?? Paragraph.body())
        if let background = source[.backgroundColor] { attributes[.backgroundColor] = background }
        return attributes
    }

    func setInk(red: Bool) {
        guard isEditable else { return }
        let range = selectedRange()
        if range.length == 0 {
            typingAttributes[.foregroundColor] = red ? Theme.red : Theme.ink
            return
        }
        guard let text = textStorage, shouldChangeText(in: range, replacementString: (string as NSString).substring(with: range)) else { return }
        text.beginEditing()
        text.enumerateAttribute(.foregroundColor, in: range) { _, runRange, _ in
            text.addAttribute(.foregroundColor, value: red ? Theme.red : Theme.ink, range: runRange)
        }
        text.endEditing()
        didChangeText()
        setSelectedRange(range)
    }

    // MARK: - Positions

    func paragraphIndex(at location: Int) -> Int? {
        guard location >= 0, location <= string.utf16.count else { return nil }
        return (string as NSString).substring(to: location).components(separatedBy: "\n").count - 1
    }

    /// The line a character is on, in the coordinates of this view. With no inset on the text
    /// container, what the layout manager reports is already in them.
    func lineRect(forCharacterAt location: Int) -> NSRect? {
        guard let manager = layoutManager, (0..<string.utf16.count).contains(location) else { return nil }
        let glyph = manager.glyphIndexForCharacter(at: location)
        let rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        return rect.isEmpty ? nil : rect
    }

    /// The paragraph a note hangs on, in the coordinates of this view.
    func rect(paragraph index: Int, start: Int? = nil, end: Int? = nil) -> NSRect? {
        let ns = string as NSString
        var location = 0
        var current = 0
        while current < index, location < ns.length {
            location = NSMaxRange(ns.paragraphRange(for: NSRange(location: location, length: 0)))
            current += 1
        }
        guard current == index, location <= ns.length else { return nil }
        let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
        let range = NSIntersectionRange(NSRange(location: paragraph.location + (start ?? 0), length: (end ?? paragraph.length) - (start ?? 0)), paragraph)
        guard range.length > 0, let manager = layoutManager, let container = textContainer else { return nil }
        manager.ensureLayout(forCharacterRange: paragraph)
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let fragment = manager.boundingRect(forGlyphRange: glyphs, in: container)
        return fragment.isEmpty ? nil : fragment
    }

    /// Scrolls so the line holding `range` sits in the middle of the window.
    func reveal(_ range: NSRange) {
        guard let manager = layoutManager, range.location < string.utf16.count,
              let scroll = enclosingScrollView, let document = scroll.documentView else { return }
        manager.ensureLayout(forCharacterRange: range)
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let line = convert(manager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil), to: document)
        let visible = scroll.contentView.bounds.height
        let lowest = max(0, document.frame.height - visible)
        scroll.contentView.setBoundsOrigin(NSPoint(x: 0, y: min(lowest, max(0, line.midY - visible / 2))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}
