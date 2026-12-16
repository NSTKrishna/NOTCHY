// Draws Perch's app icon, in the app's black look: a pearl-white orb perched on a line of light,
// under a black MacBook notch, on a graphite-black squircle.
//   swift scripts/make-icon.swift <output-dir>
// Writes icon_<size>.png for every size an .icns needs, plus Perch-1024.png.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
}

let white = NSColor.white

/// The notch: flat top, flared top corners, round bottom corners (as in the app).
func notchPath(_ rect: CGRect, top: CGFloat, bottom: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    // Flipped coordinates: y grows downwards.
    path.move(to: CGPoint(x: rect.minX, y: rect.minY))
    path.curve(to: CGPoint(x: rect.minX + top, y: rect.minY + top),
               controlPoint1: CGPoint(x: rect.minX + top * 0.6, y: rect.minY),
               controlPoint2: CGPoint(x: rect.minX + top, y: rect.minY + top * 0.4))
    path.line(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))
    path.curve(to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY),
               controlPoint1: CGPoint(x: rect.minX + top, y: rect.maxY - bottom * 0.45),
               controlPoint2: CGPoint(x: rect.minX + top + bottom * 0.45, y: rect.maxY))
    path.line(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))
    path.curve(to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom),
               controlPoint1: CGPoint(x: rect.maxX - top - bottom * 0.45, y: rect.maxY),
               controlPoint2: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom * 0.45))
    path.line(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))
    path.curve(to: CGPoint(x: rect.maxX, y: rect.minY),
               controlPoint1: CGPoint(x: rect.maxX - top, y: rect.minY + top * 0.4),
               controlPoint2: CGPoint(x: rect.maxX - top * 0.6, y: rect.minY))
    path.close()
    return path
}

func radial(_ context: CGContext, center: CGPoint, radius: CGFloat, color: NSColor) {
    let colors = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1])!
    context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}

func drawIcon(size: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let graphics = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = graphics
    let context = graphics.cgContext
    // Work on a 1024 canvas, top-left origin.
    let scale = CGFloat(size) / 1024
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: scale, y: -scale)

    // The squircle, on Apple's icon grid (824 pt body in a 1024 canvas), with a soft drop shadow.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 14), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    hex(0x111113).setFill()
    squircle.fill()
    context.restoreGState()

    context.saveGState()
    squircle.addClip()
    // Graphite, a little lighter at the top, as the notch's black is against the menu bar.
    let sky = NSGradient(colors: [hex(0x2A2A2E), hex(0x141416), hex(0x08080A)], atLocations: [0, 0.5, 1],
                         colorSpace: .sRGB)!
    sky.draw(in: body, angle: -90)
    // A soft sheen high on the left, as on glass.
    radial(context, center: CGPoint(x: 330, y: 300), radius: 480, color: white.withAlphaComponent(0.07))


    // The perch: a line of light, brightest under the orb.
    let perchY: CGFloat = 700
    let line = NSGradient(colors: [white.withAlphaComponent(0), white.withAlphaComponent(0.9), white.withAlphaComponent(0.9),
                                   white.withAlphaComponent(0)], atLocations: [0, 0.38, 0.62, 1], colorSpace: .sRGB)!
    line.draw(in: NSBezierPath(roundedRect: CGRect(x: 236, y: perchY - 5, width: 552, height: 10), xRadius: 5, yRadius: 5), angle: 0)
    radial(context, center: CGPoint(x: 512, y: perchY), radius: 240, color: white.withAlphaComponent(0.1))

    // The orb, perched on the line: the agent, alive.
    let radius: CGFloat = 168
    let orbCenter = CGPoint(x: 512, y: perchY - radius - 6)
    let orbRect = CGRect(x: orbCenter.x - radius, y: orbCenter.y - radius, width: radius * 2, height: radius * 2)
    radial(context, center: orbCenter, radius: radius * 1.9, color: white.withAlphaComponent(0.14))
    context.saveGState()
    NSBezierPath(ovalIn: orbRect).addClip()
    // Pearl: bright at the top left, falling to soft grey.
    let orb = NSGradient(colors: [hex(0xFFFFFF), hex(0xE9E9EC), hex(0xB7B7BE), hex(0x8E8E96)], atLocations: [0, 0.35, 0.75, 1],
                         colorSpace: .sRGB)!
    orb.draw(in: orbRect, angle: -50)
    // Light from the upper left, and a faint bounce of light from below.
    radial(context, center: CGPoint(x: orbCenter.x - 58, y: orbCenter.y - 64), radius: 120, color: NSColor.white.withAlphaComponent(0.55))
    radial(context, center: CGPoint(x: orbCenter.x + 40, y: orbCenter.y + 150), radius: 120, color: white.withAlphaComponent(0.3))
    context.restoreGState()
    NSColor.white.withAlphaComponent(0.25).setStroke()
    let rim = NSBezierPath(ovalIn: orbRect.insetBy(dx: 2, dy: 2))
    rim.lineWidth = 3
    rim.stroke()
    context.restoreGState()

    // A fine highlight on the squircle's edge, as on glass.
    let edge = NSBezierPath(roundedRect: body.insetBy(dx: 1.5, dy: 1.5), xRadius: 185, yRadius: 185)
    edge.lineWidth = 3
    NSColor.white.withAlphaComponent(0.12).setStroke()
    edge.stroke()

    // The notch, hanging from the top edge, drawn last so it cuts the edge cleanly.
    context.saveGState()
    squircle.addClip()
    let notch = notchPath(CGRect(x: 318, y: 96, width: 388, height: 156), top: 26, bottom: 62)
    hex(0x000000).setFill()
    notch.fill()
    // A hairline rim, so the black notch still reads against the black squircle.
    NSColor.white.withAlphaComponent(0.1).setStroke()
    notch.lineWidth = 2
    notch.stroke()
    context.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for size in [16, 32, 64, 128, 256, 512, 1024] {
    let png = drawIcon(size: size).representation(using: .png, properties: [:])!
    try png.write(to: out.appendingPathComponent("icon_\(size).png"))
}
try drawIcon(size: 1024).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("Perch-1024.png"))
print("Wrote icons to \(out.path)")
