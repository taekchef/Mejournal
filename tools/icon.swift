import AppKit

// Draw just the foreground, in the original 1024-point design coordinates.
// Icon Composer supplies the tile, optics and system appearance variants.
let design = CommandLine.arguments[1]
let document = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let assets = document.appendingPathComponent("Assets", isDirectory: true)
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
let pixels = 1024
let ink = NSColor(srgbRed: 24/255, green: 36/255, blue: 33/255, alpha: 1)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let context = NSGraphicsContext.current!.cgContext
// The outer padding is supplied by macOS. Keep the artwork in the same
// position relative to the original 824-point tile, including A1's optical offset.
context.scaleBy(x: 1024 / 824, y: 1024 / 824)
context.translateBy(x: -100, y: -100)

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
    // The wordmark's hairlines need a wider core between the refracting
    // edges when the whole name is reduced to Dock size.
    context.setLineWidth(max(3, (text == "Mejournal" ? 3.5 : 2.5) / factor))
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

let template = try Data(contentsOf: URL(fileURLWithPath: "tools/icon.json"))
var icon = try JSONSerialization.jsonObject(with: template) as! [String: Any]
var groups = icon["groups"] as! [[String: Any]]
let inkLayer = (groups[0]["layers"] as! [[String: Any]])[0]
var layers: [[String: Any]] = []
func saveLayer(_ name: String) throws {
    var layer = inkLayer
    layer["name"] = name
    layer["image-name"] = name + ".png"
    layers.append(layer)
    try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: assets.appendingPathComponent(name + ".png"))
    context.clear(CGRect(x: 100, y: 100, width: 824, height: 824))
}

switch design {
case "Me": lettering("Me", width: 554, centre: CGPoint(x: 513, y: 514), spacing: -40)
case "Mejournal": lettering("Mejournal", width: 664, centre: CGPoint(x: 512, y: 529))
case "M": lettering("M", width: 497, centre: CGPoint(x: 512, y: 511))
case "mj": lettering("mj", width: 475, centre: CGPoint(x: 510, y: 546), spacing: -23)
case "mark": symbol(at: CGPoint(x: 544, y: 526), width: 540)
case "signature":
    symbol(at: CGPoint(x: 536, y: 421), width: 486)
    try saveLayer("Mark")
    lettering("Mejournal", width: 570, centre: CGPoint(x: 512, y: 640))
default: fatalError("Unknown icon design: \(design)")
}
let fullName = design == "signature" || design == "Mejournal"
try saveLayer(fullName ? "Wordmark" : "Ink")
NSGraphicsContext.restoreGraphicsState()
groups[0]["layers"] = layers
if design != "mark" {
    // Let light pass through broad strokes. Keep the finer, full-name
    // lettering more opaque so the counters stay readable.
    groups[0]["translucency"] = ["enabled": true, "value": fullName ? 0.3 : 0.5]
}
icon["groups"] = groups
try JSONSerialization.data(withJSONObject: icon, options: [.prettyPrinted, .sortedKeys])
    .write(to: document.appendingPathComponent("icon.json"))
