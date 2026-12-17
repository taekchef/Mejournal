import AppKit

/// The Dock has its own appearance, independent of light or dark windows.
/// A running app can supply an NSImage, not an Icon Composer document.
struct IconAppearance: Equatable {
    enum Surface: String, CaseIterable {
        case light = "Default", dark = "Dark", clearLight = "ClearLight", clearDark = "ClearDark"
    }

    let surface: Surface
    let tint: NSColor?
    var reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

    static func current() -> IconAppearance {
        let settings = UserDefaults.standard
        let theme = settings.string(forKey: "AppleIconAppearanceTheme") ?? ""
        let followsDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let dark = theme.hasSuffix("Dark") || (!theme.hasSuffix("Light") && theme != "Default" && followsDark)
        let tinted = theme.hasPrefix("Tinted")
        let glass = tinted || theme.hasPrefix("Clear")
        return IconAppearance(surface: glass ? (dark ? .clearDark : .clearLight) : (dark ? .dark : .light),
                              tint: tinted ? systemTint(dark: dark) : nil)
    }

    /// Use the hue macOS actually rendered for the original icon, including
    /// custom tints. The running application's override never changes that file.
    private static func systemTint(dark: Bool) -> NSColor {
        let image = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        // Render a thumbnail in a known colour space. The TIFF representation
        // includes all sizes and the brightest pixels are specular highlights.
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32,
                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return .controlAccentColor }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        image.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
        NSGraphicsContext.restoreGraphicsState()
        // In light tint the surface is coloured. In dark tint the ink is.
        guard let surface = rep.colorAt(x: 16, y: 8)?.usingColorSpace(.sRGB) else { return .controlAccentColor }
        guard dark else { return surface }
        var ink = surface
        for y in 10..<22 {
            for x in 8..<24 {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if c.saturationComponent * c.brightnessComponent > ink.saturationComponent * ink.brightnessComponent {
                    ink = c
                }
            }
        }
        return ink
    }

    func render(_ source: NSImage) -> NSImage? {
        // The compiler exports a full-bleed tile. Match the native icon's
        // 824/1024 footprint, without drawing a second rounded mask.
        let side = 256
        guard let image = source.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 4 * side,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 25, y: 25, width: 206, height: 206))
        if surface == .clearLight || surface == .clearDark {
            // Clear exports include an opaque neutral backdrop. Remove that matte
            // while keeping the highlights, letterforms and shadows at full contrast.
            let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
            let middle = Double(bytes[4 * (side * 48 + 128)])
            let dark = surface == .clearDark
            let neutral = NSColor(white: middle / 255, alpha: 1)
            let color = (tint ?? neutral).usingColorSpace(.sRGB)!
            let rgb = [color.redComponent, color.greenComponent, color.blueComponent].map(Double.init)
            let baseAlpha = reduceTransparency ? 1.0 : (dark || tint != nil ? 0.75 : 0.55)
            for i in stride(from: 0, to: side * side * 4, by: 4) where bytes[i + 3] != 0 {
                let coverage = Double(bytes[i + 3]) / 255
                let value = Double(bytes[i]) / coverage
                let lit = value >= middle
                let relief = min(1, abs(value - middle) / max(1, lit ? 255 - middle : middle))
                let backing = (1 - relief) * baseAlpha
                for channel in 0..<3 {
                    let base = dark ? middle / 255 : rgb[channel]
                    let ink = lit ? (dark && tint != nil ? rgb[channel] : 1.0) : 0
                    bytes[i + channel] = UInt8(clamping: Int(((backing * base + relief * ink) * coverage * 255).rounded()))
                }
                bytes[i + 3] = UInt8(clamping: Int(((backing + relief) * coverage * 255).rounded()))
            }
        }
        guard let result = context.makeImage() else { return nil }
        return NSImage(cgImage: result, size: NSSize(width: 128, height: 128))
    }
}
