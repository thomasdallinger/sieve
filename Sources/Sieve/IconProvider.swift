import AppKit
import SieveCore
import UniformTypeIdentifiers

/// Folders and files are drawn as one-colour glyphs by kind; apps, packages and drives keep their own icon, since
/// that is how people recognise them. Per-file icons load off the main thread.
final class IconProvider {
    static let shared = IconProvider()
    static let didLoad = Notification.Name("SieveIconDidLoad")

    private var byType: [String: NSImage] = [:]
    private let byPath = NSCache<NSString, NSImage>()
    /// Full-resolution icons for the preview pane and path bar.
    private let fullByPath = NSCache<NSString, NSImage>()
    private var pending = Set<String>()
    private let queue = DispatchQueue(label: "sieve.icons", qos: .userInitiated, attributes: .concurrent)

    private init() {
        byPath.countLimit = 2000
    }

    /// Icon for a row. Glyphs are templates: the row tints them (amber folders, grey files, ink on the selection).
    func icon(for item: FileItem, ink: Bool = false) -> NSImage {
        if item.parentPath == "/Volumes" || (item.isPackage && !item.isContainer) || item.ext == "app" { return perFile(item) }
        return Self.glyph(Self.symbol(for: item), ink: ink)
    }

    static func symbol(for item: FileItem) -> String {
        if item.isContainer { return "folder.fill" }
        if item.ext == "app" { return "app.dashed" }
        // The most specific kind decides: a PDF is also a document, an .svg is also code.
        for category in [FileCategory.pdf, .image, .video, .audio, .archive, .code, .document] where item.categories.contains(category) { return category.symbol }
        return "doc"
    }

    static func symbol(forFileAt path: String) -> String { FileItem.at(path: path).map(symbol(for:)) ?? "doc" }

    private static var glyphs: [String: NSImage] = [:]
    /// `ink` is the version for amber selections, in fixed ink: AppKit paints templates white on selected rows.
    static func glyph(_ symbol: String, points: CGFloat = 12, ink: Bool = false) -> NSImage {
        let key = "\(symbol)/\(points)/\(ink)"
        if let hit = glyphs[key] { return hit }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: points, weight: .regular)) ?? NSImage()
        image.isTemplate = !ink
        let result = ink ? image.withSymbolConfiguration(.init(paletteColors: [Theme.onSelection])) ?? image : image
        glyphs[key] = result
        return result
    }

    private func perFile(_ item: FileItem) -> NSImage {
        let key = item.path as NSString
        if let hit = byPath.object(forKey: key) { return hit }
        if !pending.contains(item.path) {
            pending.insert(item.path)
            let path = item.path
            queue.async { [weak self] in
                let icon = NSWorkspace.shared.icon(forFile: path)
                DispatchQueue.main.async {
                    let image = Self.rowBitmap(icon)
                    guard let self else { return }
                    self.byPath.setObject(image, forKey: key)
                    self.pending.remove(path)
                    NotificationCenter.default.post(name: Self.didLoad, object: path)
                }
            }
        }
        let placeholderKey = item.ext == "app" ? "/app" : "/package"
        if let hit = byType[placeholderKey] { return hit }
        let placeholder = Self.rowBitmap(NSWorkspace.shared.icon(for: item.ext == "app" ? .applicationBundle : .package))
        byType[placeholderKey] = placeholder
        return placeholder
    }

    /// Workspace icons are multi-resolution "icon family" images; handing one to an image view makes AppKit
    /// resolve and composite it on every assignment. Rendering once into a small bitmap (row size at 1× and 2×)
    /// keeps scrolling through 20,000 rows smooth.
    static func rowBitmap(_ icon: NSImage, points: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: points, height: points))
        for scale in [1, 2] as [CGFloat] {
            let pixels = Int(points * scale)
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                             bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            rep.size = image.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            icon.draw(in: NSRect(origin: .zero, size: image.size), from: .zero, operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        return image
    }

    func icon(forPath path: String) -> NSImage {
        if let hit = fullByPath.object(forKey: path as NSString) { return hit }
        let image = NSWorkspace.shared.icon(forFile: path)
        fullByPath.setObject(image, forKey: path as NSString)
        return image
    }
}
