import AppKit

/// Sieve's own icons, as SVG on a 16-unit grid. They are drawn like the characters of the typeface next to them:
/// one line weight close to its stems, square ends and sharp corners. No symbol fonts, no shading.
enum Icons {
    /// SVG content without the surrounding tag. Paths are stroked unless they say otherwise.
    private static let shapes: [String: String] = [
        // Files by kind. The names of the kinds are `FileCategory` raw values.
        "folder": "<path \(tint) d='M1.5 3.5H6L7.5 5.5H14.5V13H1.5Z'/><path d='M1.5 3.5H6L7.5 5.5H14.5V13H1.5Z'/>",
        "file": page,
        "document": page + "<path d='M6 8H10M6 11H10'/>",
        "pdf": page + "<path \(solid) d='M3.5 9H12.5V14.5H3.5Z'/>",
        "image": "<path d='M1.5 2.5H14.5V13.5H1.5ZM2 12L6 7.5L9 11L11 9L14 12'/><path \(solid) d='M10 4.75H12V6.75H10Z'/>",
        "video": "<path d='M1.5 2.5H14.5V13.5H1.5Z'/><path \(solid) d='M6.25 5L11 8L6.25 11Z'/>",
        "audio": "<path d='M2 7V9M5 4.5V11.5M8 2.5V13.5M11 5V11M14 7V9'/>",
        "archive": "<path d='M1.5 2.5H14.5V6H1.5ZM2.5 6V13.5H13.5V6M6.5 9H9.5'/>",
        "code": "<path d='M5 4L1.5 8L5 12M11 4L14.5 8L11 12M9 3L7 13'/>",
        "app": "<path d='M1.5 2.5H14.5V13.5H1.5ZM1.5 5.5H14.5'/>",
        "stack": "<path d='M4.5 1.5H14.5V11.5H4.5ZM4.5 4.5H1.5V14.5H11.5V11.5'/>",
        // Places
        "home": "<path d='M1.5 8L8 2L14.5 8M3.5 6.5V13.5H6.5V9.5H9.5V13.5H12.5V6.5'/>",
        "desktop": "<path d='M1.5 2.5H14.5V10.5H1.5ZM8 10.5V13.5M5 13.5H11'/>",
        "downloads": "<path d='M8 2V9.5M4.5 6.5L8 10L11.5 6.5M2 10.5V13.5H14V10.5'/>",
        "apps": "<path d='M2.5 2.5H6.5V6.5H2.5ZM9.5 2.5H13.5V6.5H9.5ZM2.5 9.5H6.5V13.5H2.5ZM9.5 9.5H13.5V13.5H9.5Z'/>",
        "drive": "<path d='M3.5 3.5H12.5L14.5 9V13H1.5V9ZM1.5 9H14.5M11 11H12'/>",
        // Controls
        "back": "<path d='M13.5 8H3M7 3.5L2.5 8L7 12.5'/>",
        "forward": "<path d='M2.5 8H13M9 3.5L13.5 8L9 12.5'/>",
        "chevron": "<path d='M6 3.5L10.5 8L6 12.5'/>",
        "sift": "<path d='M2 4H14M4.5 8H11.5M7 12H9'/>",
        "plus": "<path d='M8 3V13M3 8H13'/>",
        "close": "<path d='M4 4L12 12M12 4L4 12'/>",
        "find": "<circle cx='6.75' cy='6.75' r='4.5'/><path d='M10.25 10.25L13.75 13.75'/>",
        "pin": "<path d='M5 2.5H11M6 2.5V7L4 9.5H12L10 7V2.5M8 9.5V13.5'/>",
        "columns": "<path d='M1.5 2.5H14.5V13.5H1.5ZM5.5 2.5V13.5M10 2.5V13.5'/>",
        "list": "<path d='M6 4H14M6 8H14M6 12H14M2 4H2.5M2 8H2.5M2 12H2.5'/>",
    ]
    private static let solid = "fill='#000' stroke='none'", tint = "fill='#000' fill-opacity='.22' stroke='none'"
    private static let page = "<path d='M3.5 1.5H9.5L12.5 4.5V14.5H3.5ZM9 2V5H12'/>"

    private static var cache: [String: NSImage] = [:]

    /// `name` in a square of `points`, as a template to be tinted. The line keeps its weight at every size.
    /// `ink` is the version for amber selections, in fixed ink: AppKit paints templates white on selected rows.
    static func image(_ name: String, points: CGFloat = 16, ink: Bool = false) -> NSImage {
        let key = "\(name)/\(points)/\(ink)"
        if let hit = cache[key] { return hit }
        let line = (points > 24 ? 1.75 : 1.25) * 16 / points
        let svg = """
        <svg xmlns='http://www.w3.org/2000/svg' width='16' height='16' viewBox='0 0 16 16'>\
        <g fill='none' stroke='#000' stroke-width='\(line)' stroke-linecap='square' stroke-linejoin='miter'>\(shapes[name] ?? page)</g></svg>
        """
        let vector = NSImage(data: Data(svg.utf8)) ?? NSImage()
        let image = IconProvider.bitmap(vector, points: points, tint: ink ? Theme.onSelection : nil)
        image.isTemplate = !ink
        cache[key] = image
        return image
    }

    /// Draws an icon in a colour, for views that paint their own content.
    static func draw(_ name: String, in rect: NSRect, color: NSColor) {
        let icon = image(name, points: rect.width)
        NSImage(size: rect.size, flipped: false) { bounds in
            icon.draw(in: bounds)
            color.set()
            bounds.fill(using: .sourceIn)
            return true
        }.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// The icon of a place in the sidebar: the well-known folders have their own.
    static func name(forPlace path: String) -> String {
        if path == "/" || (path as NSString).deletingLastPathComponent == "/Volumes" { return "drive" }
        if path == "/Applications" { return "apps" }
        let home = NSHomeDirectory()
        return ["": "home", "/Desktop": "desktop", "/Documents": "document", "/Downloads": "downloads", "/Pictures": "image",
                "/Movies": "video", "/Music": "audio", "/Applications": "apps"].first { home + $0.key == path }?.value ?? "folder"
    }
}
