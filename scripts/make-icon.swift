// Renders the app icon at every size macOS wants. Usage: swift scripts/make-icon.swift <out.iconset>
// A folder that is also a magnifier: its hole is the lens, the handle grows out of its corner.
import AppKit

// Edges sit on multiples of 64, which are whole pixels at 16 px (the tile follows the macOS icon grid instead).
let svg = """
<svg xmlns='http://www.w3.org/2000/svg' width='1024' height='1024' viewBox='0 0 1024 1024'>
  <defs>
    <linearGradient id='tile' x1='0' y1='0' x2='0' y2='1'><stop offset='0' stop-color='#41444C'/><stop offset='1' stop-color='#0E0F11'/></linearGradient>
    <linearGradient id='amber' gradientUnits='userSpaceOnUse' x1='300' y1='256' x2='700' y2='750'><stop offset='0' stop-color='#FFD978'/><stop offset='0.5' stop-color='#FFB224'/><stop offset='1' stop-color='#F78A00'/></linearGradient>
  </defs>
  <rect x='100' y='100' width='824' height='824' rx='185' fill='url(#tile)'/>
  <path d='M660 620L744 704' stroke='url(#amber)' stroke-width='92' stroke-linecap='round'/>
  <path fill='url(#amber)' fill-rule='evenodd' d='M294 256H416Q434 256 446 268L498 320H666Q704 320 704 358V602Q704 640 666 640H294Q256 640 256 602V294Q256 256 294 256ZM480 386A94 94 0 1 0 480 574A94 94 0 1 0 480 386Z'/>
</svg>
"""
let icon = NSImage(data: Data(svg.utf8))!
let folder = CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset"
try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

// Every size is drawn from the vector, so small ones stay sharp.
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            .retagging(with: .sRGB)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let shadow = NSShadow(), unit = CGFloat(pixels) / 1024
        shadow.shadowColor = NSColor(white: 0, alpha: 0.3)
        shadow.shadowOffset = NSSize(width: 0, height: -10 * unit)
        shadow.shadowBlurRadius = 24 * unit
        shadow.set()
        icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.current?.flushGraphics()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }
}
print("wrote \(folder)")
