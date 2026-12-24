import AppKit
import ExtensionKit

/// Tinycast draws PNG but not SVG, so each logo becomes a PNG in the data folder.
struct Thumbnails: Sendable {
    private static let side = 256

    let folder: URL

    /// The PNG's path in the data folder.
    func path(for file: URL) async -> String? {
        let name = file.deletingPathExtension().lastPathComponent
        guard file.scheme == "https", name.wholeMatch(of: /[A-Za-z0-9_][A-Za-z0-9._-]*/) != nil else { return nil }
        let path = "logo-\(name).png"
        let destination = folder.appending(path: path)
        if FileManager.default.fileExists(atPath: destination.path) { return path }
        guard let svg = try? await Web.data(from: file), let png = await Self.png(from: svg) else { return nil }
        do {
            try png.write(to: destination, options: .atomic)
            return path
        } catch {
            return nil
        }
    }

    @MainActor static func png(from svg: Data) -> Data? {
        guard let image = NSImage(data: svg), image.size.width > 0, image.size.height > 0,
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { return nil }
        let scale = CGFloat(side) / max(image.size.width, image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(
            in: NSRect(
                x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2,
                width: size.width, height: size.height))
        context.flushGraphics()
        return bitmap.representation(using: .png, properties: [:])
    }
}
