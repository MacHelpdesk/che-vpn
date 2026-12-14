// Produce the local app's icon at native macOS sizes without downloading any assets.
import CoreGraphics
import Foundation
import ImageIO

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ rgb: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: space,
        components: [
            CGFloat((rgb >> 16) & 255) / 255, CGFloat((rgb >> 8) & 255) / 255, CGFloat(rgb & 255) / 255, alpha,
        ])!
}
func draw(size: Int, destination: URL) {
    let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let tile = CGPath(
        roundedRect: CGRect(x: 96, y: 96, width: 832, height: 832),
        cornerWidth: 190, cornerHeight: 190, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 22, color: color(0x01152D, 0.3))
    ctx.addPath(tile)
    ctx.setFillColor(color(0x14304A))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(tile)
    ctx.clip()
    let gradient = CGGradient(
        colorsSpace: space, colors: [color(0x246481), color(0x103454), color(0x071933)] as CFArray,
        locations: [0, 0.47, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 180, y: 960), end: CGPoint(x: 790, y: 70), options: [])
    ctx.setLineWidth(8)
    ctx.setStrokeColor(color(0xD6FBFF, 0.19))
    ctx.addPath(tile)
    ctx.strokePath()

    // An open circular C with a high-contrast check mark.
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(100)
    ctx.setStrokeColor(color(0xEBF8FF))
    ctx.addArc(
        center: CGPoint(x: 498, y: 512), radius: 246, startAngle: .pi * 0.28,
        endAngle: .pi * 1.77, clockwise: false)
    ctx.strokePath()
    ctx.setLineWidth(86)
    ctx.move(to: CGPoint(x: 425, y: 526))
    ctx.addLine(to: CGPoint(x: 524, y: 428))
    ctx.addLine(to: CGPoint(x: 787, y: 685))
    ctx.setStrokeColor(color(0x5EECC5))
    ctx.strokePath()
    let out = CGImageDestinationCreateWithURL(destination as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(out, ctx.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(out))
}
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 1 ? "" : "@2x"
        draw(
            size: size * scale,
            destination: directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
