// Renders the app icon (1024×1024 PNG). Usage: swift scripts/make-icon.swift <out.png>
// An S drawn in one zigzag. Its lower part is a prompt: ❯
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.dropFirst().first ?? "AppIcon-1024.png"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

// macOS icon grid: an 824 pt rounded square centred on the 1024 canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0x000000, 0.3))
ctx.addPath(tilePath)
ctx.setFillColor(rgb(0xFFB224))
ctx.fillPath()
ctx.restoreGState()

ctx.addPath(tilePath)
ctx.clip()
let fill = CGGradient(colorsSpace: space, colors: [rgb(0xFFC44D), rgb(0xF79C00)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(fill, start: CGPoint(x: tile.midX, y: tile.maxY), end: CGPoint(x: tile.midX, y: tile.minY), options: [])

// The zigzag, from the top right to the bottom left.
let left: CGFloat = 356, right: CGFloat = 668, weight: CGFloat = 100, gap: CGFloat = 30
let corners = [CGPoint(x: right, y: 755), CGPoint(x: left, y: 593), CGPoint(x: right, y: 431), CGPoint(x: left, y: 269)]
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
func stroke(_ points: ArraySlice<CGPoint>, width: CGFloat, _ color: CGColor) {
    ctx.addLines(between: Array(points))
    ctx.setLineWidth(width)
    ctx.setStrokeColor(color)
    ctx.strokePath()
}
// The upper stroke is cut along the prompt, so the tile shows between the two.
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
stroke(corners[0...1], width: weight, rgb(0xFFF8E8))
ctx.setBlendMode(.clear)
stroke(corners[1...3], width: weight + gap * 2, rgb(0x000000))
ctx.setBlendMode(.normal)
stroke(corners[1...3], width: weight, rgb(0x1A1203))
ctx.endTransparencyLayer()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
