// Renders the app icon at every size macOS wants. Usage: swift scripts/make-icon.swift <out.iconset>
// A folder that is also a magnifier: its hole is the lens, the handle grows out of its corner.
import AppKit

// Edges sit on multiples of 64, which are whole pixels at 16 px (the tile follows the macOS icon grid instead).
let svg = """
<svg xmlns='http://www.w3.org/2000/svg' width='1024' height='1024' viewBox='0 0 1024 1024'>
  <defs>
    <linearGradient id='tile' x1='0' y1='0' x2='0' y2='1'><stop offset='0' stop-color='#303237'/><stop offset='1' stop-color='#151618'/></linearGradient>
    <linearGradient id='amber' x1='0' y1='0' x2='0' y2='1'><stop offset='0' stop-color='#FFC24A'/><stop offset='1' stop-color='#FFA50F'/></linearGradient>
  </defs>
  <rect x='100' y='100' width='824' height='824' rx='185' fill='url(#tile)'/>
  <path d='M716 652L792 728' stroke='#FFA50F' stroke-width='116' stroke-linecap='round'/>
  <path fill='url(#amber)' fill-rule='evenodd' d='M240 192H396Q418 192 433 208L481 256H720Q768 256 768 304V656Q768 704 720 704H240Q192 704 192 656V240Q192 192 240 192ZM480 384A120 120 0 1 0 480 624A120 120 0 1 0 480 384Z'/>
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
