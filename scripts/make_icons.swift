// Draws the toolbar and extension icons: a rounded square holding three small dots.
import CoreGraphics
import Foundation
import ImageIO

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])

for size in [16, 19, 32, 38, 48, 64, 96, 128, 256, 512] {
    let s = CGFloat(size)
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let inset = s * 0.06
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: s * 0.22, cornerHeight: s * 0.22, transform: nil))
    ctx.setFillColor(CGColor(red: 0.13, green: 0.45, blue: 0.42, alpha: 1))
    ctx.fillPath()
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    for (x, r) in [(0.28, 0.06), (0.47, 0.09), (0.70, 0.13)] {
        ctx.fillEllipse(in: CGRect(x: s * (x - r), y: s * (0.5 - r), width: s * r * 2, height: s * r * 2))
    }
    let url = outDir.appendingPathComponent("icon-\(size).png")
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
}
