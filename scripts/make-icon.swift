import AppKit

let canvas: CGFloat = 1024

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func withShadow(_ ctx: CGContext, blur: CGFloat = 18, _ draw: () -> Void) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: blur, color: rgb(0, 0, 0, 0.3))
    draw()
    ctx.restoreGState()
}

func drawIcon(in ctx: CGContext) {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.35))
    ctx.addPath(tilePath)
    ctx.setFillColor(rgb(0.13, 0.42, 0.80))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let background = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [rgb(0.36, 0.70, 0.95), rgb(0.13, 0.42, 0.80)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(background, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    ctx.restoreGState()

    drawBook(in: ctx)
    drawTrail(in: ctx)
    drawPlane(in: ctx)
}

func drawBook(in ctx: CGContext) {
    let spineX: CGFloat = 512
    let outer: CGFloat = 322
    let bottom: CGFloat = 200
    let top: CGFloat = 520
    let sag: CGFloat = 36

    func page(direction: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: spineX, y: bottom))
        path.addQuadCurve(
            to: CGPoint(x: spineX + direction * outer, y: bottom + sag),
            control: CGPoint(x: spineX + direction * outer * 0.5, y: bottom - sag)
        )
        path.addLine(to: CGPoint(x: spineX + direction * outer, y: top + sag))
        path.addQuadCurve(
            to: CGPoint(x: spineX, y: top),
            control: CGPoint(x: spineX + direction * outer * 0.5, y: top - sag)
        )
        path.closeSubpath()
        return path
    }

    withShadow(ctx) {
        ctx.setFillColor(rgb(0.98, 0.96, 0.91))
        ctx.addPath(page(direction: -1))
        ctx.addPath(page(direction: 1))
        ctx.fillPath()
    }

    ctx.setStrokeColor(rgb(0.74, 0.72, 0.68))
    ctx.setLineWidth(12)
    ctx.setLineCap(.round)
    for direction: CGFloat in [-1, 1] {
        for index in 0..<4 {
            let y = bottom + 80 + CGFloat(index) * 58
            ctx.move(to: CGPoint(x: spineX + direction * 60, y: y))
            ctx.addQuadCurve(
                to: CGPoint(x: spineX + direction * (outer - 55), y: y + sag * 0.8),
                control: CGPoint(x: spineX + direction * outer * 0.5, y: y - sag * 0.45)
            )
        }
    }
    ctx.strokePath()

    ctx.setStrokeColor(rgb(0.66, 0.64, 0.60))
    ctx.setLineWidth(7)
    ctx.move(to: CGPoint(x: spineX, y: bottom))
    ctx.addLine(to: CGPoint(x: spineX, y: top))
    ctx.strokePath()
}

let planeCenter = CGPoint(x: 705, y: 720)
let planeHeading: CGFloat = 25 * .pi / 180
let planeScale: CGFloat = 0.85

func drawTrail(in ctx: CGContext) {
    let direction = CGPoint(x: cos(planeHeading), y: sin(planeHeading))
    let tailOffset = -60 * planeScale - 42
    let end = CGPoint(x: planeCenter.x + direction.x * tailOffset, y: planeCenter.y + direction.y * tailOffset)
    let start = CGPoint(x: 290, y: 590)

    ctx.saveGState()
    ctx.setStrokeColor(rgb(1, 1, 1, 0.6))
    ctx.setLineWidth(12)
    ctx.setLineCap(.round)
    ctx.setLineDash(phase: 0, lengths: [2, 32])
    ctx.move(to: start)
    ctx.addCurve(
        to: end,
        control1: CGPoint(x: start.x, y: start.y + 150),
        control2: CGPoint(x: end.x - direction.x * 160, y: end.y - direction.y * 160)
    )
    ctx.strokePath()
    ctx.restoreGState()
}

func drawPlane(in ctx: CGContext) {
    let nose = CGPoint(x: 120, y: 0)
    let wingTail = CGPoint(x: -120, y: 70)
    let notch = CGPoint(x: -60, y: 0)
    let keelTail = CGPoint(x: -90, y: -55)

    let wing = CGMutablePath()
    wing.move(to: nose)
    wing.addLine(to: wingTail)
    wing.addLine(to: notch)
    wing.closeSubpath()

    let keel = CGMutablePath()
    keel.move(to: nose)
    keel.addLine(to: notch)
    keel.addLine(to: keelTail)
    keel.closeSubpath()

    ctx.saveGState()
    ctx.translateBy(x: planeCenter.x, y: planeCenter.y)
    ctx.rotate(by: planeHeading)
    ctx.scaleBy(x: planeScale, y: planeScale)
    withShadow(ctx, blur: 14) {
        ctx.addPath(keel)
        ctx.setFillColor(rgb(0.80, 0.86, 0.94))
        ctx.fillPath()
    }
    withShadow(ctx, blur: 14) {
        ctx.addPath(wing)
        ctx.setFillColor(rgb(1, 1, 1))
        ctx.fillPath()
    }
    ctx.restoreGState()
}

func renderPNG(size: Int, to url: URL) throws {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { throw CocoaError(.fileWriteUnknown) }
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(size) / canvas, y: CGFloat(size) / canvas)
    drawIcon(in: ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    try renderPNG(size: points, to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try renderPNG(size: points * 2, to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { exit(iconutil.terminationStatus) }
print(output.path)
