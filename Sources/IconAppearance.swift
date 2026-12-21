import AppKit

/// The Dock can change appearance independently of the app's windows.
/// These settings invalidate cached artwork. macOS chooses the actual colors.
struct IconAppearance: Equatable {
    static let styleKeys = ["AppleIconAppearanceTheme", "AppleIconAppearanceTintColor"]
    private let style = styleKeys.map { UserDefaults.standard.object(forKey: $0) as? NSObject }
    private let appearance = NSApp.effectiveAppearance.name
    private let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
}

extension AppIcon {
    func image() -> NSImage? {
        if self == .mark { return NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath) }
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("AppIcons/\(rawValue)") else { return nil }
        if #available(macOS 26, *), let icon = systemImage(for: folder) { return icon }
        return NSImage(contentsOf: folder.appendingPathComponent("Resources/\(rawValue).icns"))
    }

    /// NSWorkspace resolves an app icon by its bundle, not by asset name.
    /// Give it a temporary, resource-only bundle view of the compiled artwork.
    /// No executable, service registration or modification of the signed app.
    private func systemImage(for folder: URL) -> NSImage? {
        let files = FileManager.default
        let url = files.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xpc", isDirectory: true)
        do {
            try files.createDirectory(at: url, withIntermediateDirectories: false)
            defer { try? files.removeItem(at: url) }
            try files.createSymbolicLink(at: url.appendingPathComponent("Contents"), withDestinationURL: folder)
            let source = NSWorkspace.shared.icon(forFile: url.path)

            // The workspace image reads its catalog lazily. Resolve both Dock
            // scales while the resource bundle still exists.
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
                result.addRepresentation(rep)
            }
            return result
        } catch {
            NSLog("Mejournal could not resolve the layered app icon (%ld)", (error as NSError).code)
            return nil
        }
    }
}
