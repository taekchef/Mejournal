import AppKit
import ImageIO

/// A diary body is stored as a deliberately small slice of HTML: paragraphs, line breaks,
/// bold, italic, underline, strikethrough, red ink and images. This is the only place that
/// turns that HTML into rich text and back again, so the file on disk and the page on screen
/// cannot drift apart.
enum RichText {
    enum Run {
        case text(String, InlineStyle)
        case image(src: String)
    }

    struct Line {
        var runs: [Run]
        /// False when the line ended with `<br>`: the next line follows without a paragraph gap.
        var gapAfter = true

        var text: String {
            runs.map { run in
                if case .text(let string, _) = run { return string }
                return RichText.objectReplacement
            }.joined()
        }
    }

    /// Stands in for an image wherever text is addressed by position (search, note anchors).
    static let objectReplacement = "\u{FFFC}"

    // MARK: - Reading

    static func parse(_ html: String) -> [Line] {
        var parser = Parser()
        var rest = Substring(html)
        while let opening = rest.firstIndex(of: "<") {
            if opening > rest.startIndex { parser.text(String(rest[rest.startIndex..<opening])) }
            rest = rest[opening...]
            guard let end = rest.firstIndex(of: ">") else { break }
            let inner = rest[rest.index(after: rest.startIndex)..<end]
            if inner.hasPrefix("!--") {
                guard let done = rest.range(of: "-->") else { break }
                rest = rest[done.upperBound...]
                continue
            }
            if parser.hidesContent(of: inner) {
                let name = inner.trimmingCharacters(in: .whitespaces).prefix { $0.isLetter }
                guard let done = rest.range(of: "</\(name)", options: .caseInsensitive) else { break }
                rest = rest[done.lowerBound...]
                continue
            }
            parser.tag(inner)
            rest = rest[end...].dropFirst()
        }
        if !rest.isEmpty { parser.text(String(rest)) }
        return parser.finish()
    }

    /// One paragraph of HTML is one line. A `<br>` ends the line it follows, so `<p>a<br><br>b</p>`
    /// is three lines and a `<br>` at the very end of a block adds nothing, exactly as a browser
    /// shows it. An empty block (`<p><br></p>`) is one empty line.
    private struct Parser {
        var lines: [Line] = []
        var runs: [Run] = []
        var style = InlineStyle()
        var outerStyles: [InlineStyle] = []
        var open = false
        var trailingBreak = false

        private static let blocks: Set<String> = [
            "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "blockquote", "pre", "section",
            "article", "table", "tr", "td", "th", "ul", "ol", "dl", "dt", "dd", "hr", "header",
            "footer", "aside", "main", "figure", "figcaption", "body", "html", "title", "summary", "details",
        ]

        func hidesContent(of inner: Substring) -> Bool {
            let tag = inner.trimmingCharacters(in: .whitespaces).lowercased()
            return !tag.hasPrefix("/") && (tag.hasPrefix("script") || tag.hasPrefix("style"))
        }

        mutating func text(_ raw: String) {
            // Whitespace that only keeps hand-formatted blocks apart is not content.
            if raw.allSatisfy(\.isWhitespace), raw.contains("\n") || !open { return }
            let decoded = RichText.decode(raw)
            guard !decoded.isEmpty else { return }
            // An image always gets a line of its own, so words force it closed first.
            if case .image = runs.first { close(gap: false) }
            runs.append(.text(decoded, style))
            open = true
            trailingBreak = false
        }

        mutating func finish() -> [Line] {
            if open || !runs.isEmpty { close(gap: true) }
            return lines
        }

        private mutating func close(gap: Bool) {
            lines.append(Line(runs: runs, gapAfter: gap))
            runs = []
            open = false
        }

        /// Inline styles nest, so an opening tag remembers what was in force before it.
        private mutating func restyle(_ closing: Bool, _ change: (inout InlineStyle) -> Void) {
            if closing {
                if let outer = outerStyles.popLast() { style = outer }
            } else {
                outerStyles.append(style)
                change(&style)
            }
        }

        mutating func tag(_ inner: Substring) {
            var body = inner.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return }
            var closing = false
            if body.hasPrefix("/") {
                closing = true
                body = String(body.dropFirst())
            }
            let nameEnd = body.firstIndex(where: { !($0.isLetter || $0.isNumber) }) ?? body.endIndex
            let name = String(body[..<nameEnd]).lowercased()
            let attributes = RichText.attributes(String(body[nameEnd...]))

            switch name {
            case "br":
                close(gap: false)
                trailingBreak = true
            case "img":
                if !runs.isEmpty { close(gap: false) }
                if let src = attributes["src"], !src.isEmpty {
                    runs.append(.image(src: src))
                    open = true
                    trailingBreak = false
                }
            case "strong", "b":
                restyle(closing) { $0.bold = true }
            case "em", "i":
                restyle(closing) { $0.italic = true }
            case "u":
                restyle(closing) { $0.underline = true }
            case "s", "strike", "del":
                restyle(closing) { $0.strike = true }
            case "span", "font":
                let ink = attributes["data-ink"].map { $0.lowercased() == "red" }
                restyle(closing) { $0.red = ink ?? $0.red }
            default:
                guard Parser.blocks.contains(name) else { return }
                if !runs.isEmpty {
                    close(gap: true)
                } else if trailingBreak, !lines.isEmpty {
                    // A `<br>` right before the edge of its block is filler, not a line break.
                    lines[lines.count - 1].gapAfter = true
                }
                trailingBreak = false
                open = !closing
            }
        }
    }

    private static let attributePattern = try! NSRegularExpression(
        pattern: #"([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#)

    static func attributes(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        let ns = text as NSString
        for match in attributePattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let key = ns.substring(with: match.range(at: 1)).lowercased()
            for group in 2...4 where match.range(at: group).location != NSNotFound {
                result[key] = decode(ns.substring(with: match.range(at: group)))
            }
        }
        return result
    }

    static func decode(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[rest.startIndex..<amp]
            rest = rest[amp...]
            let after = rest.index(after: rest.startIndex)
            let far = rest.index(after, offsetBy: 10, limitedBy: rest.endIndex) ?? rest.endIndex
            guard after < far, let semi = rest[after..<far].firstIndex(of: ";"),
                  let scalar = entity(String(rest[after..<semi])) else {
                out += "&"
                rest = rest[after...]
                continue
            }
            out.unicodeScalars.append(scalar)
            rest = rest[rest.index(after: semi)...]
        }
        out += rest
        return out
    }

    private static let entities: [String: Unicode.Scalar] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "ensp": " ", "emsp": " ", "thinsp": " ", "copy": "©", "mdash": "—", "ndash": "–",
        "hellip": "…", "middot": "·", "laquo": "«", "raquo": "»", "ldquo": "“", "rdquo": "”",
        "lsquo": "‘", "rsquo": "’",
    ]

    private static func entity(_ name: String) -> Unicode.Scalar? {
        if let scalar = entities[name] { return scalar }
        guard name.hasPrefix("#"), name.count > 1 else { return nil }
        let body = name.dropFirst()
        let hex = body.hasPrefix("x") || body.hasPrefix("X")
        guard let value = Int(hex ? body.dropFirst() : body, radix: hex ? 16 : 10) else { return nil }
        return Unicode.Scalar(value)
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: - HTML → rich text

    static func attributed(_ html: String, image: (String) -> ImageCell?) -> NSAttributedString {
        var lines = parse(html)
        if lines.isEmpty { lines = [Line(runs: [])] }
        let out = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            var lineAttributes: [NSAttributedString.Key: Any]
            if line.runs.count == 1, case .image(let src) = line.runs[0], let cell = image(src) {
                lineAttributes = [.font: Face.regular(Face.bodySize), .paragraphStyle: Paragraph.image(gapAfter: line.gapAfter)]
                out.append(attachment(cell, with: lineAttributes))
            } else {
                let paragraph = Paragraph.body(gapAfter: line.gapAfter)
                lineAttributes = attributes(InlineStyle(), paragraph: paragraph)
                for run in line.runs {
                    switch run {
                    case .text(let string, let style):
                        out.append(NSAttributedString(string: string, attributes: attributes(style, paragraph: paragraph)))
                    case .image(let src):
                        if let cell = image(src) { out.append(attachment(cell, with: lineAttributes)) }
                    }
                }
            }
            if index < lines.count - 1 { out.append(NSAttributedString(string: "\n", attributes: lineAttributes)) }
        }
        return out
    }

    static func attachment(_ cell: ImageCell, with attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let attachment = NSTextAttachment(data: nil, ofType: nil)
        attachment.attachmentCell = cell
        var run = attributes
        run[.attachment] = attachment
        return NSAttributedString(string: objectReplacement, attributes: run)
    }

    static func attributes(_ style: InlineStyle, paragraph: NSParagraphStyle) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: style.font(),
            .foregroundColor: style.color,
            .paragraphStyle: paragraph,
            .kern: Face.kern(0.015, of: Face.bodySize),
        ]
        if style.underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if style.strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return attributes
    }

    // MARK: - Rich text → HTML

    /// The HTML plus every image path it references, in document order.
    static func html(of text: NSAttributedString) -> (html: String, images: [String]) {
        let string = text.string as NSString
        var pieces: [(content: String, gapAfter: Bool)] = []
        var images: [String] = []
        var location = 0
        while true {
            let newline = string.range(of: "\n", range: NSRange(location: location, length: string.length - location))
            let end = newline.location == NSNotFound ? string.length : newline.location
            let content = paragraphHTML(text, in: NSRange(location: location, length: end - location), images: &images)
            pieces.append((content, gapAfter: hasGapAfter(text, at: newline.location)))
            if newline.location == NSNotFound { break }
            location = newline.location + 1
        }
        var html = "<p>"
        for (index, piece) in pieces.enumerated() {
            if index > 0 { html += pieces[index - 1].gapAfter ? "</p><p>" : "<br>" }
            if !piece.content.isEmpty {
                html += piece.content
            } else {
                // An empty line is kept alive by the `<br>` that ends it; as the last line of a
                // block it needs a filler of its own.
                let endedByBreak = index < pieces.count - 1 && !piece.gapAfter
                if !endedByBreak { html += "<br>" }
            }
        }
        return (html + "</p>", images)
    }

    private static func hasGapAfter(_ text: NSAttributedString, at newline: Int) -> Bool {
        guard newline != NSNotFound else { return false }
        let spacing = (text.attribute(.paragraphStyle, at: newline, effectiveRange: nil) as? NSParagraphStyle)?.paragraphSpacing ?? 0
        return spacing > 0
    }

    private static func paragraphHTML(_ text: NSAttributedString, in range: NSRange, images: inout [String]) -> String {
        var html = ""
        var segments: [(style: InlineStyle, string: String)] = []

        func flush() {
            if let last = segments.last, !last.string.isEmpty { html += wrap(last.string, last.style) }
            segments.removeAll()
        }

        text.enumerateAttributes(in: range) { attrs, runRange, _ in
            if let path = (attrs[.attachment] as? NSTextAttachment)?.imagePath {
                flush()
                images.append(path)
                html += "<img src=\"\(escape(path))\">"
                return
            }
            let string = text.attributedSubstring(from: runRange).string
            let style = InlineStyle(attrs)
            if let last = segments.last, last.style == style {
                segments[segments.count - 1].string += string
            } else {
                flush()
                segments.append((style, string))
            }
        }
        flush()
        return html
    }

    private static func wrap(_ text: String, _ style: InlineStyle) -> String {
        var out = escape(text)
        if style.red { out = "<span data-ink=\"red\">\(out)</span>" }
        if style.strike { out = "<s>\(out)</s>" }
        if style.underline { out = "<u>\(out)</u>" }
        if style.italic { out = "<em>\(out)</em>" }
        if style.bold { out = "<strong>\(out)</strong>" }
        return out
    }

    // MARK: - Plain text

    /// Same characters at the same offsets as the rich text on screen: paragraphs joined by
    /// newlines, images kept as an object-replacement character.
    static func plainText(_ html: String) -> String {
        parse(html).map(\.text).joined(separator: "\n")
    }

    /// An entry with nothing but whitespace has no content and is never written to disk.
    static func isEmpty(_ text: NSAttributedString) -> Bool {
        if text.containsAttachments { return false }
        return text.string.allSatisfy { $0.isWhitespace }
    }

    static func isEmpty(_ html: String) -> Bool {
        parse(html).allSatisfy { line in
            line.runs.allSatisfy { run in
                if case .text(let string, _) = run { return string.allSatisfy(\.isWhitespace) }
                return false
            }
        }
    }
}

extension InlineStyle {
    init(_ attributes: [NSAttributedString.Key: Any]) {
        let font = attributes[.font] as? NSFont
        bold = font.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false
        italic = font.map { $0.matrix[2] != 0 } ?? false
        underline = ((attributes[.underlineStyle] as? NSNumber)?.intValue ?? 0) != 0
        strike = ((attributes[.strikethroughStyle] as? NSNumber)?.intValue ?? 0) != 0
        red = (attributes[.foregroundColor] as? NSColor).map(Theme.isRed) ?? false
    }
}

extension NSTextAttachment {
    /// Where the image file lives, relative to the journal's image folder.
    var imagePath: String? {
        (attachmentCell as? ImageCell)?.imagePath ?? fileWrapper?.preferredFilename
    }
}

/// Fit each picture to its current line, independent of the previously opened day.
final class ImageCell: NSTextAttachmentCell {
    var displaySize = NSSize.zero
    var imagePath: String? = nil

    weak var column: NSTextContainer?

    override func cellSize() -> NSSize {
        guard let width = column?.size.width, width > 0, width < displaySize.width else { return displaySize }
        return NSSize(width: width, height: (displaySize.height * width / displaySize.width).rounded())
    }

    override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView?) {
        super.highlight(flag, withFrame: cellFrame, in: controlView)
        controlView?.needsDisplay = true
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        image?.draw(in: cellFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        if isHighlighted {
            Theme.accent.setStroke()
            NSBezierPath(rect: cellFrame.insetBy(dx: -3, dy: -3)).stroke()
        }
    }
}

/// Keeps pasted images small in memory: they are decoded at screen resolution, never in full.
enum Images {
    static func load(fileURL: URL, path: String, columnWidth: CGFloat) -> ImageCell? {
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else { return nil }
        let longestSide = columnWidth * 2 * 3
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(longestSide),
        ]
        guard let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              bitmap.width > 0, bitmap.height > 0 else { return nil }
        // Points, not pixels: two image pixels make one point, the way a Retina screen shows them.
        var size = CGSize(width: CGFloat(bitmap.width) / 2, height: CGFloat(bitmap.height) / 2)
        if size.width > columnWidth {
            size = CGSize(width: columnWidth, height: size.height * columnWidth / size.width)
        }
        let cell = ImageCell(imageCell: NSImage(cgImage: bitmap, size: size))
        cell.displaySize = size
        cell.imagePath = path
        return cell
    }
}
