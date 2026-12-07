import AppKit

// Draws the Mejournal icon at one pixel size.
// usage: icontool <pixels> <appearance: light|dark|tinted> <out.png>
//
// The icon is the app: a sheet of paper with square corners, a line of words, and a red seal
// that is trying to look innocent.

let arguments = CommandLine.arguments
let pixels = Int(arguments[1])!
let appearance = arguments[2]
let out = URL(fileURLWithPath: arguments[3])

/// The app's own colours. A tinted icon is recoloured by the system, so it carries only grey.
func ink(_ light: UInt32, _ dark: UInt32) -> NSColor {
    func rgb(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
    let color = rgb(appearance == "dark" ? dark : light)
    guard appearance == "tinted", let c = color.usingColorSpace(.sRGB) else { return color }
    let grey = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
    return NSColor(srgbRed: grey, green: grey, blue: grey, alpha: 1)
}

let page = ink(0xF5F2EB, 0x2A2D27)
let words = ink(0x34352F, 0xE5E2D7)
let muted = ink(0x817F76, 0xA9AA9E)
let red = ink(0xB34236, 0xDD7869)

func typeface(_ size: CGFloat) -> NSFont {
    for name in ["SongtiSC-Regular", "Songti SC", "STSong", "Songti TC"] where NSFont(name: name, size: size) != nil {
        return NSFont(name: name, size: size)!
    }
    return NSFont.systemFont(ofSize: size)
}

func text(_ string: String, _ size: CGFloat, _ color: NSColor) -> NSAttributedString {
    NSAttributedString(string: string, attributes: [.font: typeface(size), .foregroundColor: color])
}

// Everything is laid out from the top left of a 1024-point square, the way a page is.

func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
    NSRect(x: x, y: 1024 - y - height, width: width, height: height)
}

/// Puts a string's top left corner on a point counted from the top of the square.
func write(_ string: NSAttributedString, at x: CGFloat, _ y: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext.current!.cgContext
    context.saveGState()
    context.translateBy(x: 0, y: 1024)
    context.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    string.draw(at: NSPoint(x: x, y: y))
    NSGraphicsContext.restoreGraphicsState()
    context.restoreGState()
}

/// The face in the seal: one eyebrow up, the corner of the mouth higher still.
/// `area` is in the context's coordinates; the face is described from its top left.
func seal(in area: NSRect) {
    let unit = area.width / 168
    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: area.minX + x * unit, y: area.maxY - y * unit) }
    red.setFill()
    area.fill()
    guard area.width >= 20 else { return }
    page.setFill()
    for (x, y) in [(45, 59), (107, 51)] as [(CGFloat, CGFloat)] {
        NSBezierPath(ovalIn: NSRect(origin: point(x, y + 14), size: CGSize(width: 14 * unit, height: 14 * unit))).fill()
    }
    let lines = NSBezierPath()
    lines.move(to: point(94, 36))
    lines.curve(to: point(134, 30), controlPoint1: point(110, 20), controlPoint2: point(126, 20))
    lines.move(to: point(44, 104))
    lines.curve(to: point(124, 92), controlPoint1: point(70, 128), controlPoint2: point(104, 126))
    lines.lineWidth = 9 * unit
    lines.lineCapStyle = .round
    lines.stroke()
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: pixels, height: pixels)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

// The box a system icon fills, with the corners left square on purpose.
let left: CGFloat = 100, top: CGFloat = 100, side: CGFloat = 824
let context = NSGraphicsContext.current!.cgContext
context.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: NSColor.black.withAlphaComponent(appearance == "dark" ? 0.5 : 0.2).cgColor)
page.setFill()
box(left, top, side, side).fill()
context.setShadow(offset: .zero, blur: 0, color: nil)

let sealSide: CGFloat = 196
let sealSpot = box(left + side - 64 - sealSide, top + side - 64 - sealSide, sealSide, sealSide)
// Three sizes of the same idea, each drawn for the size it will be seen at.
if pixels < 48 {
    // Too small for words: the seal alone stands for the page.
    seal(in: box(left + 182, top + 182, 460, 460))
} else if pixels < 128 {
    write(text("今日", 236, words), at: left + 72, top + 132)
    write(text("无事。", 236, words), at: left + 72, top + 364)
    seal(in: sealSpot)
} else {
    write(text("12月7日", 40, muted), at: left + 84, top + 84)
    write(text("今日", 188, words), at: left + 72, top + 146)
    write(text("无事。", 188, words), at: left + 72, top + 356)
    seal(in: sealSpot)
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: out)
