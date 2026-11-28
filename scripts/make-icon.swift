// Draws the 0tab app icon and writes every size the asset catalog needs.
//
//   swift scripts/make-icon.swift 0tab/Assets.xcassets/AppIcon.appiconset
//
// The icon is the disk itself: a ring (which doubles as the zero in the name) with one
// highlighted slice and a dot for each app.

import AppKit
import CoreGraphics

let canvas: CGFloat = 1024

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// A point on a circle around the canvas centre, with the angle clockwise from 12 o'clock.
func point(_ angle: CGFloat, _ radius: CGFloat) -> CGPoint {
    CGPoint(x: canvas / 2 + radius * sin(angle), y: canvas / 2 + radius * cos(angle))
}

func drawIcon(in context: CGContext) {
    let space = CGColorSpaceCreateDeviceRGB()
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

    // Tile with a soft drop shadow.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    context.addPath(tilePath)
    context.setFillColor(color(0x15172A))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tilePath)
    context.clip()
    let background = CGGradient(
        colorsSpace: space, colors: [color(0x343A6B), color(0x1B1D3A), color(0x0E0F1F)] as CFArray,
        locations: [0, 0.55, 1])!
    context.drawLinearGradient(
        background, start: CGPoint(x: 512, y: tile.maxY), end: CGPoint(x: 512, y: tile.minY), options: [])
    // A glow behind the ring so it reads as lit glass.
    let glow = CGGradient(
        colorsSpace: space, colors: [color(0x6B7CFF, 0.5), color(0x6B7CFF, 0)] as CFArray, locations: [0, 1])!
    context.drawRadialGradient(
        glow, startCenter: CGPoint(x: 512, y: 600), startRadius: 0, endCenter: CGPoint(x: 512, y: 600),
        endRadius: 520, options: [])
    context.restoreGState()

    let outer: CGFloat = 318
    let inner: CGFloat = 128
    let middle = (outer + inner) / 2
    let center = CGPoint(x: canvas / 2, y: canvas / 2)

    // Ring.
    let ring = CGMutablePath()
    ring.addEllipse(in: CGRect(x: center.x - outer, y: center.y - outer, width: outer * 2, height: outer * 2))
    ring.addEllipse(in: CGRect(x: center.x - inner, y: center.y - inner, width: inner * 2, height: inner * 2))
    context.saveGState()
    context.addPath(ring)
    context.clip(using: .evenOdd)
    let glass = CGGradient(
        colorsSpace: space, colors: [color(0xFFFFFF, 0.30), color(0xFFFFFF, 0.13)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(
        glass, start: CGPoint(x: 512, y: center.y + outer), end: CGPoint(x: 512, y: center.y - outer),
        options: [])
    context.restoreGState()

    context.setStrokeColor(color(0xFFFFFF, 0.38))
    context.setLineWidth(5)
    context.strokeEllipse(in: CGRect(x: center.x - outer, y: center.y - outer, width: outer * 2, height: outer * 2))
    context.strokeEllipse(in: CGRect(x: center.x - inner, y: center.y - inner, width: inner * 2, height: inner * 2))

    // Highlighted slice, one step clockwise from the top: the app ⌘Tab lands on.
    let slots = 8
    let step = 2 * CGFloat.pi / CGFloat(slots)
    let selected = 1
    let corner: CGFloat = 34
    let wedgeInner = inner + 16 + corner
    let wedgeOuter = outer - 16 + -corner
    let half = step / 2 - 0.035
    let wedge = CGMutablePath()
    let segments = 48
    for i in 0...segments {
        let t = CGFloat(i) / CGFloat(segments)
        let spread = half - asin(corner / wedgeOuter)
        let p = point(step * CGFloat(selected) - spread + 2 * spread * t, wedgeOuter)
        if i == 0 { wedge.move(to: p) } else { wedge.addLine(to: p) }
    }
    for i in 0...segments {
        let t = CGFloat(i) / CGFloat(segments)
        let spread = half - asin(corner / wedgeInner)
        wedge.addLine(to: point(step * CGFloat(selected) + spread - 2 * spread * t, wedgeInner))
    }
    wedge.closeSubpath()
    let roundedWedge = wedge.copy(
        strokingWithWidth: corner * 2, lineCap: .round, lineJoin: .round, miterLimit: 10
    ).union(wedge)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -6), blur: 24, color: color(0x3B5BFF, 0.7))
    context.addPath(roundedWedge)
    context.setFillColor(color(0x4F7BFF))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(roundedWedge)
    context.clip()
    let accent = CGGradient(
        colorsSpace: space, colors: [color(0x7FB2FF), color(0x3D6BFF), color(0x6A4DFF)] as CFArray,
        locations: [0, 0.5, 1])!
    context.drawLinearGradient(
        accent, start: point(step * CGFloat(selected) - half, outer),
        end: point(step * CGFloat(selected) + half, inner), options: [])
    context.restoreGState()

    // One dot per app.
    for slot in 0..<slots {
        let p = point(step * CGFloat(slot), middle)
        let radius: CGFloat = slot == selected ? 40 : 34
        context.setFillColor(color(0xFFFFFF, slot == selected ? 1 : 0.82))
        context.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
    }
}

func render(pixels: Int) -> Data {
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)
    drawIcon(in: context)
    let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
    return bitmap.representation(using: .png, properties: [:])!
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <AppIcon.appiconset>\n".utf8))
    exit(1)
}
let directory = URL(fileURLWithPath: CommandLine.arguments[1])

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try render(pixels: points * scale).write(to: directory.appendingPathComponent(name))
        images.append([
            "filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)",
        ])
    }
}

let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: directory.appendingPathComponent("Contents.json"))
print("Wrote \(images.count) icons to \(directory.path)")
