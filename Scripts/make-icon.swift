// Draws the app icon and writes it as an .icns file.
// Usage: swift Scripts/make-icon.swift Resources/AppIcon.icns
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"

/// Draws the icon on a 1024×1024 grid, scaled to `size` pixels.
func drawIcon(in ctx: CGContext, size: CGFloat) {
    ctx.saveGState()
    ctx.scaleBy(x: size / 1024, y: size / 1024)

    // macOS icon grid: an 824-pt rounded tile centred on the 1024 canvas, leaving room for the shadow.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.3))
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Green-to-teal background with a soft highlight at the top.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let background = CGGradient(colorsSpace: srgb, colors: [
        CGColor(srgbRed: 0.36, green: 0.87, blue: 0.56, alpha: 1),
        CGColor(srgbRed: 0.02, green: 0.50, blue: 0.47, alpha: 1),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(background, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    let highlight = CGGradient(colorsSpace: srgb, colors: [
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.18),
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(highlight, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 560), options: [])
    ctx.restoreGState()

    // Phone outline.
    let center = CGPoint(x: 512, y: 512)
    let phone = CGRect(x: center.x - 140, y: center.y - 250, width: 280, height: 500)
    let phonePath = CGPath(roundedRect: phone, cornerWidth: 62, cornerHeight: 62, transform: nil)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.addPath(phonePath)
    ctx.setFillColor(CGColor(gray: 1, alpha: 0.16))
    ctx.fillPath()
    ctx.addPath(phonePath)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
    ctx.setLineWidth(34)
    ctx.strokePath()

    // Speaker slot.
    ctx.move(to: CGPoint(x: center.x - 44, y: phone.maxY - 66))
    ctx.addLine(to: CGPoint(x: center.x + 44, y: phone.maxY - 66))
    ctx.setLineWidth(24)
    ctx.strokePath()

    // Radio waves on both sides, the outer pair a little fainter.
    let halfSpan = CGFloat.pi / 5.5
    for (radius, alpha) in [(CGFloat(235), CGFloat(1)), (320, 0.72)] {
        ctx.setStrokeColor(CGColor(gray: 1, alpha: alpha))
        ctx.setLineWidth(34)
        for direction in [CGFloat(0), .pi] {
            ctx.addArc(center: center, radius: radius,
                       startAngle: direction - halfSpan, endAngle: direction + halfSpan, clockwise: false)
            ctx.strokePath()
        }
    }
    ctx.restoreGState()
}

func pngData(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    drawIcon(in: NSGraphicsContext.current!.cgContext, size: CGFloat(size))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try pngData(size: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try pngData(size: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output]
try iconutil.run()
iconutil.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
print("Wrote \(output)")
