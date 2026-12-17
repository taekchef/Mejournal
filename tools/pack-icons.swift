import AppKit

// Icon Composer exports 16-bit artwork. Do the same conversion to 8-bit sRGB
// used by IconAppearance.render once when building, keeping every pixel and alpha.
for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    let source = NSImage(contentsOf: url)!
    let image = source.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    let rgba = CGContext(data: nil, width: image.width, height: image.height,
                         bitsPerComponent: 8, bytesPerRow: image.width * 4,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    rgba.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let rep = NSBitmapImageRep(cgImage: rgba.makeImage()!)
    try rep.representation(using: .png, properties: [:])!.write(to: url, options: .atomic)
}
