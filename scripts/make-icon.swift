import AppKit

let canvas: CGFloat = 1024

func drawIcon(in ctx: CGContext) {
    let inset: CGFloat = 100
    let tile = CGRect(x: inset, y: inset, width: canvas - 2 * inset, height: canvas - 2 * inset)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.16, blue: 0.32, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let background = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [
            CGColor(srgbRed: 0.16, green: 0.33, blue: 0.62, alpha: 1),
            CGColor(srgbRed: 0.09, green: 0.15, blue: 0.33, alpha: 1),
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(background, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    ctx.restoreGState()

    drawBook(in: ctx)
    drawArrow(in: ctx)
}

func drawBook(in ctx: CGContext) {
    let spineX: CGFloat = 512
    let bottom: CGFloat = 250
    let top: CGFloat = 560
    let outer: CGFloat = 230
    let sag: CGFloat = 36

    func page(direction: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: spineX, y: bottom))
        path.addQuadCurve(
            to: CGPoint(x: spineX + direction * outer, y: bottom + sag),
            control: CGPoint(x: spineX + direction * outer * 0.5, y: bottom - sag * 0.6)
        )
        path.addLine(to: CGPoint(x: spineX + direction * outer, y: top + sag))
        path.addQuadCurve(
            to: CGPoint(x: spineX, y: top),
            control: CGPoint(x: spineX + direction * outer * 0.5, y: top - sag * 0.6)
        )
        path.closeSubpath()
        return path
    }

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: CGColor(gray: 0, alpha: 0.3))
    ctx.setFillColor(CGColor(srgbRed: 0.97, green: 0.95, blue: 0.90, alpha: 1))
    ctx.addPath(page(direction: -1))
    ctx.addPath(page(direction: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.setStrokeColor(CGColor(srgbRed: 0.72, green: 0.70, blue: 0.66, alpha: 1))
    ctx.setLineWidth(10)
    ctx.setLineCap(.round)
    for direction: CGFloat in [-1, 1] {
        for index in 0..<4 {
            let y = bottom + 70 + CGFloat(index) * 52
            let start = CGPoint(x: spineX + direction * 50, y: y)
            let end = CGPoint(x: spineX + direction * (outer - 45), y: y + sag * 0.75)
            ctx.move(to: start)
            ctx.addQuadCurve(to: end, control: CGPoint(x: spineX + direction * outer * 0.5, y: y - sag * 0.35))
        }
    }
    ctx.strokePath()

    ctx.setStrokeColor(CGColor(srgbRed: 0.62, green: 0.60, blue: 0.56, alpha: 1))
    ctx.setLineWidth(6)
    ctx.move(to: CGPoint(x: spineX, y: bottom))
    ctx.addLine(to: CGPoint(x: spineX, y: top))
    ctx.strokePath()
}

func drawArrow(in ctx: CGContext) {
    let path = CGMutablePath()
    let centerX: CGFloat = 512
    let headTip: CGFloat = 610
    let headBase: CGFloat = 720
    let headHalfWidth: CGFloat = 105
    let shaftHalfWidth: CGFloat = 42
    let shaftTop: CGFloat = 840

    path.move(to: CGPoint(x: centerX, y: headTip))
    path.addLine(to: CGPoint(x: centerX + headHalfWidth, y: headBase))
    path.addLine(to: CGPoint(x: centerX + shaftHalfWidth, y: headBase))
    path.addLine(to: CGPoint(x: centerX + shaftHalfWidth, y: shaftTop))
    path.addLine(to: CGPoint(x: centerX - shaftHalfWidth, y: shaftTop))
    path.addLine(to: CGPoint(x: centerX - shaftHalfWidth, y: headBase))
    path.addLine(to: CGPoint(x: centerX - headHalfWidth, y: headBase))
    path.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: CGColor(gray: 0, alpha: 0.3))
    ctx.addPath(path)
    ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.62, blue: 0.22, alpha: 1))
    ctx.fillPath()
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
