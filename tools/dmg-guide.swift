import AppKit

// Render the text and arrow only. Finder supplies the real, draggable items.
let resource = URL(fileURLWithPath: CommandLine.arguments[1])
let strings = try PropertyListSerialization.propertyList(from: Data(contentsOf: resource), format: nil) as! [String: String]
let window = NSSize(width: 600, height: 378)
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
app.appearance = NSAppearance(named: .aqua)

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

let paper = color(0xF5F2EB)
let ink = color(0x182421)
let green = color(0x365E50)
let muted = color(0x53635B)

func serif(_ size: CGFloat, bold: Bool = false) -> NSFont {
    if !resource.lastPathComponent.hasPrefix("zh") {
        return NSFont(name: bold ? "Georgia-Bold" : "Georgia", size: size) ?? .systemFont(ofSize: size)
    }
    return NSFont(name: bold ? "STSongti-SC-Bold" : "STSongti-SC-Regular", size: size) ?? .systemFont(ofSize: size)
}

func line(_ text: String, y: CGFloat, font: NSFont, tint: NSColor = ink, highlight: String? = nil) {
    let string = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: tint])
    if let highlight {
        string.addAttributes([.foregroundColor: green, .font: NSFont.systemFont(ofSize: font.pointSize, weight: .medium)],
                             range: (text as NSString).range(of: highlight))
    }
    let size = string.size()
    precondition(size.width <= window.width - 32, "Too wide: " + text)
    string.draw(at: NSPoint(x: ((window.width - size.width) / 2).rounded(), y: (y - size.height / 2).rounded()))
}

func drawGuide() {
    paper.setFill()
    NSRect(origin: .zero, size: window).fill()

    let x = window.width / 2
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: x - 33, y: 74))
    arrow.line(to: NSPoint(x: x + 33, y: 74))
    arrow.move(to: NSPoint(x: x + 24, y: 68))
    arrow.line(to: NSPoint(x: x + 33, y: 74))
    arrow.line(to: NSPoint(x: x + 24, y: 80))
    arrow.lineWidth = 1.4
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    green.setStroke()
    arrow.stroke()

    line(strings["drag"]!, y: 169, font: serif(17))
    line(strings["blocked"]!, y: 226, font: serif(18, bold: true))
    line(strings["trust"]!, y: 257, font: .systemFont(ofSize: 14), tint: muted)
    line("  →  " + strings["path"]!, y: 290, font: .systemFont(ofSize: 16, weight: .medium), tint: green)
    let button = strings["openAnyway"]!
    line(String(format: strings["action"]!, button), y: 324, font: .systemFont(ofSize: 15), highlight: button)
}

for scale in 1...2 {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(window.width) * scale,
                                  pixelsHigh: Int(window.height) * scale, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    let cg = context.cgContext
    cg.translateBy(x: 0, y: CGFloat(bitmap.pixelsHigh))
    cg.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    drawGuide()
    NSGraphicsContext.restoreGraphicsState()
    bitmap.size = window
    let out = URL(fileURLWithPath: "guide-\(scale).tiff")
    try bitmap.tiffRepresentation(using: .lzw, factor: 1)!.write(to: out)
}
