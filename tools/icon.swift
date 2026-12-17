import AppKit

// Run at the project root. The film's typeface is a build input only, never installed.
// icontool <pixels> <light|dark|tinted> <out.png> [Me|Mejournal|M|mj|mark|signature]
let args = CommandLine.arguments
let pixels = Int(args[1])!
let appearance = args[2]
let out = URL(fileURLWithPath: args[3])
let design = args.count > 4 ? args[4] : "mark"
let dark = appearance == "dark"
let scale = CGFloat(pixels) / 1024
let small = pixels < 90

func color(_ value: UInt32) -> NSColor {
    let c = NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
                    blue: CGFloat(value & 255) / 255, alpha: 1)
    return appearance == "tinted" ? c.usingColorSpace(.genericGray)! : c
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let context = NSGraphicsContext.current!.cgContext
context.scaleBy(x: scale, y: scale)
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 184, yRadius: 184)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -11 * scale), blur: 22 * scale,
                  color: NSColor.black.withAlphaComponent(0.23).cgColor)
color(dark ? 0x182421 : 0xF5F1E6).setFill()
tile.fill()
context.restoreGState()
let paper: [UInt32] = dark ? [0x303D37, 0x202F2A, 0x14201D] : [0xFFFDF7, 0xF5F1E6, 0xEAE4D7]
NSGradient(colors: paper.map(color))!.draw(in: tile, angle: -78)
NSColor.white.withAlphaComponent(dark ? 0.15 : 0.75).setStroke()
tile.lineWidth = 2.5
tile.stroke()
let ink = color(dark ? 0xFBF6EE : 0x182421)

/// The optical centre and the additional weight for tiny sizes are determined in ink bounds.
func lettering(_ text: String, width: CGFloat, centre: CGPoint, spacing: CGFloat = -22.35) {
    let url = URL(fileURLWithPath: "tools/fonts/CormorantGaramond_400Regular.ttf")
    let face = CTFontCreateWithGraphicsFont(CGFont(CGDataProvider(url: url as CFURL)!)!, 1000, nil, nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: face, .kern: spacing]))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let n = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: n)
        var offsets = [CGPoint](repeating: .zero, count: n)
        CTRunGetGlyphs(run, CFRangeMake(0, 0), &glyphs)
        CTRunGetPositions(run, CFRangeMake(0, 0), &offsets)
        for i in glyphs.indices {
            let glyph = CTFontCreatePathForGlyph(face, glyphs[i], nil)!
            path.addPath(glyph, transform: CGAffineTransform(translationX: offsets[i].x, y: offsets[i].y))
        }
    }
    let bounds = path.boundingBoxOfPath
    let factor = width / bounds.width
    context.saveGState()
    context.translateBy(x: centre.x, y: 1024 - centre.y)
    context.scaleBy(x: factor, y: factor)
    context.translateBy(x: -bounds.midX, y: -bounds.midY)
    context.addPath(path)
    context.setFillColor(ink.cgColor)
    context.setStrokeColor(ink.cgColor)
    context.setLineWidth(small ? min(37, 0.65 / (scale * factor)) : 3)
    context.setLineJoin(.round)
    context.drawPath(using: .fillStroke)
    context.restoreGState()
}

func symbol(at centre: CGPoint, width: CGFloat) {
    let rect = NSRect(x: centre.x - width / 2, y: 1024 - centre.y - width / 4, width: width, height: width / 2)
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    NSImage(contentsOfFile: "docs/brand/mark.svg")!.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    ink.setFill()
    rect.fill(using: .sourceIn)
    context.endTransparencyLayer()
}

switch design {
case "Me": lettering("Me", width: small ? 603 : 554, centre: CGPoint(x: 513, y: 514), spacing: -40)
case "Mejournal": lettering("Mejournal", width: small ? 727 : 664, centre: CGPoint(x: 512, y: 529))
case "M": lettering("M", width: small ? 557 : 497, centre: CGPoint(x: 512, y: 511))
case "mj": lettering("mj", width: small ? 535 : 475, centre: CGPoint(x: 510, y: 546), spacing: -23)
case "mark", "signature":
    if small {
        symbol(at: CGPoint(x: 543, y: 525), width: 562)
    } else if design == "mark" {
        symbol(at: CGPoint(x: 544, y: 526), width: 540)
    } else {
        symbol(at: CGPoint(x: 536, y: 421), width: 486)
        lettering("Mejournal", width: 570, centre: CGPoint(x: 512, y: 640))
    }
default: fatalError("Unknown icon design: \(design)")
}
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: out)
