import AppKit

// Draws the picture shown beside a link to the site: 1200 by 630 points, at twice the size.
// usage: swift tools/og.swift <icon.png> <out.png>

let arguments = CommandLine.arguments
let icon = NSImage(contentsOfFile: arguments[1])!
let out = URL(fileURLWithPath: arguments[2])

func rgb(_ value: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
}
func typeface(_ size: CGFloat) -> NSFont {
    for name in ["Songti SC", "STSong", "Songti TC"] where NSFont(name: name, size: size) != nil {
        return NSFont(name: name, size: size)!
    }
    return NSFont.systemFont(ofSize: size)
}
func text(_ string: String, _ size: CGFloat, _ color: NSColor, kern: CGFloat = 0) -> NSAttributedString {
    NSAttributedString(string: string, attributes: [.font: typeface(size), .foregroundColor: color, .kern: kern])
}

let width: CGFloat = 1200, height: CGFloat = 630, scale: CGFloat = 2   // points, and pixels per point
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: width, height: height)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Everything is laid out from the top left of the picture, the way a page is.
func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
    NSRect(x: x, y: height - y - h, width: w, height: h)
}

/// Puts a string's top left corner on a point counted from the top of the picture.
func write(_ string: NSAttributedString, at x: CGFloat, _ y: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext.current!.cgContext
    context.saveGState()
    context.translateBy(x: 0, y: height)
    context.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    string.draw(at: NSPoint(x: x, y: y))
    NSGraphicsContext.restoreGraphicsState()
    context.restoreGState()
}

rgb(0xF5F2EB).setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()

// Icon Composer exports the tile edge to edge, without the Dock's outer margin.
let side: CGFloat = 196 * 824 / 1024
icon.draw(in: box(208 - side / 2, (height - side) / 2, side, side), from: .zero, operation: .sourceOver, fraction: 1)
let wordmark = NSImage(contentsOfFile: "docs/brand/wordmark.svg")!
wordmark.draw(in: box(372, 150, 211, 65), from: .zero, operation: .sourceOver, fraction: 1)
write(text("一张纸的日记。", 76, rgb(0x182421), kern: 1.5), at: 368, 228)
write(text("给 macOS。没有账号，不联网，一天一页。", 24, rgb(0x6B736C)), at: 376, 366)

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: out)
print("wrote \(arguments[2])")
