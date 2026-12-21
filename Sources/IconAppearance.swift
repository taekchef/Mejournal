import AppKit

/// The Dock can change appearance independently of the app's windows.
struct IconAppearance: Equatable {
    static let styleKeys = ["AppleIconAppearanceTheme", "AppleIconAppearanceTintColor"]
    private let style = styleKeys.map { UserDefaults.standard.object(forKey: $0) as? NSObject }
    private let appearance = NSApp.effectiveAppearance.name
    private let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

    private var lightTint: Bool {
        guard let theme = style.first as? String, theme.hasPrefix("Tinted") else { return false }
        if theme.hasSuffix("Light") { return true }
        if theme.hasSuffix("Dark") { return false }
        return NSAppearance(named: appearance)?.bestMatch(from: [.aqua, .darkAqua]) != .darkAqua
    }

    /// Resolve both scales while the source catalog is still available.
    func resolve(_ source: NSImage) -> NSImage? {
        let result = NSImage(size: NSSize(width: 128, height: 128))
        for scale in [1, 2] {
            let pixels = Int(result.size.width) * scale
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
            rep.size = result.size
            guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            source.draw(in: NSRect(origin: .zero, size: result.size))
            NSGraphicsContext.restoreGraphicsState()
            result.addRepresentation(lightTint ? lightTintedTile(rep) : rep)
        }
        return result
    }

    /// The Dock composites a runtime NSImage as a flat tile. Its light-tinted
    /// catalog preview has an opaque, brighter face than the live primary icon.
    /// Keep the system's lettering and highlights, and let the Dock show through.
    private func lightTintedTile(_ rep: NSBitmapImageRep) -> NSBitmapImageRep {
        let side = rep.pixelsWide, stride = rep.bytesPerRow
        guard let data = rep.bitmapData, let space = CGColorSpace(name: CGColorSpace.displayP3),
              let output = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: stride, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let destination = output.data?.assumingMemoryBound(to: UInt8.self) else { return rep }

        // All six designs leave the centre of the upper margin clear.
        let sample = (side / 5) * stride + (side / 2) * 4
        let base = (0..<3).map { Double(data[sample + $0]) / 255 }
        guard let low = base.min(), let high = base.max(), low < 1,
              let channel = base.firstIndex(of: low) else { return rep }
        // Calibrated against the same design displayed as a primary Dock icon.
        let tint = base.map { max(0, 0.82 * $0 - 0.13 * (high - $0)) }
        let opacity = reduceTransparency ? 1.0 : 0.69
        let radius = Int(CGFloat(side) / rep.size.width)
        for y in radius..<(side - radius) {
            for x in radius..<(side - radius) {
                let i = y * stride + x * 4
                let a = Double(data[i + 3]) / 255
                if a == 0 { continue }
                let ink = max(0, min(1, (Double(data[i + channel]) / (255 * a) - low) / (1 - low)))
                let alpha = a * (opacity + (1 - opacity) * ink)
                // Follow the existing silhouette, including its corners.
                let rim = abs(Double(data[i + 3 - stride * radius]) - Double(data[i + 3 + stride * radius])) / 255
                let bevel = abs(Double(data[i + 3 - 4 * radius]) - Double(data[i + 3 + 4 * radius])) / 255
                for c in 0..<3 {
                    let light = Double(data[i + c]) / (255 * a)
                    let shade = light + (tint[c] - base[c]) * (1 - ink)
                    let value = shade + 0.45 * rim * (1 - shade) - 0.32 * bevel * shade
                    destination[i + c] = UInt8((max(0, min(1, value)) * alpha * 255).rounded())
                }
                destination[i + 3] = UInt8((alpha * 255).rounded())
            }
        }
        guard let face = output.makeImage() else { return rep }
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        output.clear(bounds)
        output.setShadow(offset: .zero, blur: CGFloat(side) * 0.025, color: CGColor(gray: 0, alpha: 0.49))
        output.draw(face, in: bounds)
        guard let image = output.makeImage() else { return rep }
        let result = NSBitmapImageRep(cgImage: image)
        result.size = rep.size
        return result
    }
}

extension AppIcon {
    func image(in appearance: IconAppearance = IconAppearance()) -> NSImage? {
        if self == .primary {
            let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
            return appearance.resolve(icon) ?? icon
        }
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("AppIcons/\(rawValue)") else { return nil }
        if #available(macOS 26, *), let icon = systemImage(for: folder, appearance: appearance) { return icon }
        return NSImage(contentsOf: folder.appendingPathComponent("Resources/\(rawValue).icns"))
    }

    /// NSWorkspace resolves an app icon by its bundle, not by asset name.
    /// Give it a temporary, resource-only bundle view of the compiled artwork.
    /// No executable, service registration or modification of the signed app.
    private func systemImage(for folder: URL, appearance: IconAppearance) -> NSImage? {
        let files = FileManager.default
        let url = files.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xpc", isDirectory: true)
        do {
            try files.createDirectory(at: url, withIntermediateDirectories: false)
            defer { try? files.removeItem(at: url) }
            try files.createSymbolicLink(at: url.appendingPathComponent("Contents"), withDestinationURL: folder)
            return appearance.resolve(NSWorkspace.shared.icon(forFile: url.path))
        } catch {
            NSLog("Mejournal could not resolve the layered app icon (%ld)", (error as NSError).code)
            return nil
        }
    }
}
