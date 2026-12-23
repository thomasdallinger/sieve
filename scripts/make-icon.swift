// Renders the app icon (1024×1024 PNG). Usage: swift scripts/make-icon.swift <out.png>
// The holes of a sieve, seen straight on. The ones that let something through are lit, and they spell a prompt: ❯_
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.dropFirst().first ?? "AppIcon-1024.png"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func gradient(_ top: CGColor, _ bottom: CGColor) -> CGGradient { CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])! }

// macOS icon grid: an 824 pt rounded square centred on the 1024 canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0x000000, 0.35))
ctx.addPath(tilePath)
ctx.setFillColor(rgb(0x101113))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
ctx.drawLinearGradient(gradient(rgb(0x25282D), rgb(0x0D0E10)), start: CGPoint(x: tile.midX, y: tile.maxY), end: CGPoint(x: tile.midX, y: tile.minY), options: [])

// 7×7 holes. "#" is lit; the cursor's dots merge into one bar.
let rows = [
    ".......",
    ".#.....",
    "..#....",
    "...#...",
    "..#....",
    ".#..===",
    ".......",
]
let pitch: CGFloat = 100, radius: CGFloat = 33
let origin = CGPoint(x: tile.midX - pitch * 3, y: tile.midY + pitch * 3)
func center(_ column: Int, _ row: Int) -> CGPoint { CGPoint(x: origin.x + CGFloat(column) * pitch, y: origin.y - CGFloat(row) * pitch) }

func lit(_ path: CGPath) {
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 44, color: rgb(0xFF9D00, 0.75))
    ctx.addPath(path)
    ctx.setFillColor(rgb(0xFFB224))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let box = path.boundingBox
    ctx.drawLinearGradient(gradient(rgb(0xFFD27A), rgb(0xFFA40D)), start: CGPoint(x: box.midX, y: box.maxY), end: CGPoint(x: box.midX, y: box.minY), options: [])
    ctx.restoreGState()
}

for (r, line) in rows.enumerated() {
    for (c, mark) in line.enumerated() {
        let p = center(c, r)
        let hole = CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
        switch mark {
        case "#": lit(CGPath(ellipseIn: hole.insetBy(dx: -7, dy: -7), transform: nil))
        case "=": break
        default:
            // A punched hole: dark, with light catching the lower lip.
            ctx.setFillColor(rgb(0xFFFFFF, 0.1))
            ctx.fillEllipse(in: hole.offsetBy(dx: 0, dy: -4))
            ctx.setFillColor(rgb(0x050506))
            ctx.fillEllipse(in: hole)
        }
    }
}
let first = center(4, 5), last = center(6, 5)
lit(CGPath(roundedRect: CGRect(x: first.x - radius - 7, y: first.y - radius - 7, width: last.x - first.x + (radius + 7) * 2, height: (radius + 7) * 2),
           cornerWidth: radius + 7, cornerHeight: radius + 7, transform: nil))

ctx.setStrokeColor(rgb(0xFFFFFF, 0.13))
ctx.setLineWidth(6)
ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 3, dy: 3), cornerWidth: 182, cornerHeight: 182, transform: nil))
ctx.strokePath()
ctx.restoreGState()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
