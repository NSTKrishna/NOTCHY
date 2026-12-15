// Draws Perch's app icon: an Aurora orb perched on a line of light, under a black MacBook notch,
// on a midnight squircle washed with northern-lights colour.
//   swift scripts/make-icon.swift <output-dir>
// Writes icon_<size>.png for every size an .icns needs, plus Perch-1024.png.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
}

let violet = hex(0x7C5CFF), teal = hex(0x22D3C5), orchid = hex(0xC86BFF)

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
    hex(0x0B1026).setFill()
    squircle.fill()
    context.restoreGState()

    context.saveGState()
    squircle.addClip()
    // Midnight, a little lighter at the top.
    let sky = NSGradient(colors: [hex(0x1A1F55), hex(0x0B1026), hex(0x060818)], atLocations: [0, 0.55, 1],
                         colorSpace: .sRGB)!
    sky.draw(in: body, angle: -90)
    // The aurora: violet and orchid curtains high up, teal low down.
    radial(context, center: CGPoint(x: 300, y: 330), radius: 430, color: violet.withAlphaComponent(0.62))
    radial(context, center: CGPoint(x: 760, y: 300), radius: 320, color: orchid.withAlphaComponent(0.34))
    radial(context, center: CGPoint(x: 700, y: 820), radius: 430, color: teal.withAlphaComponent(0.5))
    radial(context, center: CGPoint(x: 260, y: 860), radius: 260, color: hex(0x4FB3FF, 0.28))


    // The perch: a line of light, brightest under the orb.
    let perchY: CGFloat = 700
    let line = NSGradient(colors: [teal.withAlphaComponent(0), teal.withAlphaComponent(0.95), violet.withAlphaComponent(0.95),
                                   violet.withAlphaComponent(0)], atLocations: [0, 0.38, 0.62, 1], colorSpace: .sRGB)!
    line.draw(in: NSBezierPath(roundedRect: CGRect(x: 236, y: perchY - 5, width: 552, height: 10), xRadius: 5, yRadius: 5), angle: 0)
    radial(context, center: CGPoint(x: 512, y: perchY), radius: 240, color: hex(0x8FE9FF, 0.22))

    // The orb, perched on the line: the agent, alive.
    let radius: CGFloat = 168
    let orbCenter = CGPoint(x: 512, y: perchY - radius - 6)
    let orbRect = CGRect(x: orbCenter.x - radius, y: orbCenter.y - radius, width: radius * 2, height: radius * 2)
    radial(context, center: orbCenter, radius: radius * 1.9, color: violet.withAlphaComponent(0.45))
    context.saveGState()
    NSBezierPath(ovalIn: orbRect).addClip()
    let orb = NSGradient(colors: [hex(0xB49BFF), violet, hex(0x2BB8E0), teal], atLocations: [0, 0.35, 0.72, 1],
                         colorSpace: .sRGB)!
    orb.draw(in: orbRect, angle: -50)
    // Light from the upper left, and a rim of teal from below.
    radial(context, center: CGPoint(x: orbCenter.x - 58, y: orbCenter.y - 64), radius: 120, color: NSColor.white.withAlphaComponent(0.55))
    radial(context, center: CGPoint(x: orbCenter.x + 40, y: orbCenter.y + 150), radius: 120, color: hex(0x8FFFF0, 0.45))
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
    hex(0x03040B).setFill()
    notch.fill()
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
