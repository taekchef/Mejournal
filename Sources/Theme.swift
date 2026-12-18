import AppKit

/// Paper, ink and one accent. Every color follows the system appearance.
enum Theme {
    private static func color(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark) : rgb(light)
        }
    }

    private static func rgb(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1)
    }

    static let paper = color(0xF5F2EB, 0x252823)
    static let sheet = color(0xFAF8F2, 0x2A2D27)
    static let ink = color(0x182421, 0xEEECDF)
    static let muted = color(0x6B736C, 0xBDB7A6)
    /// For words that stand in for the reader's own: a grey that is plainly not ink.
    static let faint = color(0xABAAA4, 0x787A75)
    static let line = color(0xDCD7CB, 0x41453D)
    static let accent = color(0x3D6256, 0xBCD0BE)
    static let wash = color(0xE6E7DF, 0x3C443A)
    static let mark = color(0xE9E0B9, 0x5C583D)
    static let noteMark = color(0xE1E6DA, 0x4A4C3E)
    static let thread = color(0x8E9C8C, 0x999D89)
    static let red = color(0xB34236, 0xDD7869)

    /// Compares colors as they are actually drawn, dynamic colors included.
    static func isRed(_ color: NSColor) -> Bool {
        guard let mine = components(red), let theirs = components(color) else { return false }
        return abs(mine.0 - theirs.0) < 0.01 && abs(mine.1 - theirs.1) < 0.01 && abs(mine.2 - theirs.2) < 0.01
    }

    private static func components(_ color: NSColor) -> (CGFloat, CGFloat, CGFloat)? {
        var result: (CGFloat, CGFloat, CGFloat)?
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            if let c = color.usingColorSpace(.sRGB) { result = (c.redComponent, c.greenComponent, c.blueComponent) }
        }
        return result
    }
}

enum Face {
    /// The one typeface family the whole app is set in, with graceful fallbacks.
    static let family: String = {
        let preferred: [String]
        switch LocalizedDate.language {
        case "zh-Hans": preferred = []
        case "zh-Hant": preferred = ["Songti TC"]
        case "ja": preferred = ["Hiragino Mincho ProN"]
        case "ko": preferred = ["AppleMyungjo"]
        default: preferred = ["Georgia", "Times New Roman"]
        }
        for name in preferred + ["Noto Serif CJK SC", "Source Han Serif SC", "Songti SC", "STSong", "Songti TC", "Kaiti SC", "Songti JP"] where NSFont(name: name, size: 16) != nil {
            return name
        }
        return ""
    }()

    static let bodySize: CGFloat = 16
    static let lineHeight: CGFloat = 33
    static let paragraphGap: CGFloat = 17

    private static var regularName: String {
        guard !family.isEmpty, let font = NSFont(name: family, size: 16) else { return "" }
        return font.fontName
    }

    private static var boldName: String {
        guard let font = NSFont(name: regularName, size: 16) else { return "" }
        // AppleMyungjo has no bold weight. Use a real bold face for rich-text round trips.
        if font.fontName == "AppleMyungjo" { return "AppleSDGothicNeo-Bold" }
        let candidate = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        return NSFontManager.shared.traits(of: candidate).contains(.boldFontMask) ? candidate.fontName : ""
    }

    static func regular(_ size: CGFloat) -> NSFont {
        NSFont(name: regularName, size: size) ?? NSFont.systemFont(ofSize: size)
    }

    static func bold(_ size: CGFloat) -> NSFont {
        NSFont(name: boldName, size: size) ?? NSFont.boldSystemFont(ofSize: size)
    }

    /// The family ships no italic face, so one is slanted from the upright font.
    static func italic(_ size: CGFloat, bold: Bool = false) -> NSFont {
        let base = bold ? Face.bold(size) : regular(size)
        var matrix = AffineTransform()
        matrix.m21 = 0.22
        return NSFont(descriptor: base.fontDescriptor.withMatrix(matrix), size: size) ?? base
    }

    static func font(_ size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
        if italic { return Face.italic(size, bold: bold) }
        return bold ? Face.bold(size) : regular(size)
    }

    /// Letter-spacing in points, given as a fraction of the font size.
    static func kern(_ fraction: CGFloat, of size: CGFloat) -> CGFloat { fraction * size }
}

/// The inline styles a diary body can carry. Nothing else survives the trip through a file.
struct InlineStyle: Equatable {
    var bold = false
    var italic = false
    var underline = false
    var strike = false
    var red = false

    var isPlain: Bool { self == InlineStyle() }

    func font(size: CGFloat = Face.bodySize) -> NSFont {
        Face.font(size, bold: bold, italic: italic)
    }

    var color: NSColor { red ? Theme.red : Theme.ink }
}

enum Paragraph {
    /// `minimumLineHeight` is read back by `InkLayoutManager` as the height of the line box.
    static func body(gapAfter: Bool = true) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = Face.lineHeight
        style.paragraphSpacing = gapAfter ? Face.paragraphGap : 0
        return style
    }

    /// Images get their own centered paragraph and size their line box naturally.
    static func image(gapAfter: Bool = true) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.paragraphSpacingBefore = gapAfter ? 5 : 0
        style.paragraphSpacing = gapAfter ? 22 : 0
        return style
    }
}
