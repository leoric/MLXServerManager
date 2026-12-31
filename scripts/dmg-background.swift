// Draws the DMG window background: background.png and background@2x.png.
// Run by build-installer.sh:
//   swift dmg-background.swift <image> <outdir> <app name> <blur %> <width> <height> <icon y> <app x> <link x>

import AppKit
import CoreImage
import ImageIO

let args = CommandLine.arguments
let source = args[1], outDir = args[2], appName = args[3]
let blurPercent = Double(args[4])!
let width = CGFloat(Double(args[5])!), height = CGFloat(Double(args[6])!)
let iconY = CGFloat(Double(args[7])!)
let appX = CGFloat(Double(args[8])!), linkX = CGFloat(Double(args[9])!)

guard let input = CGImageSourceCreateWithURL(URL(fileURLWithPath: source) as CFURL, nil),
      let photo = CGImageSourceCreateImageAtIndex(input, 0, nil) else {
    fatalError("Cannot read \(source)")
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ciContext = CIContext()

// Layout is measured from the top, like Finder; CoreGraphics measures from the bottom
func rect(_ x: CGFloat, _ top: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: height - top - h, width: w, height: h)
}
func point(_ x: CGFloat, _ top: CGFloat) -> CGPoint { CGPoint(x: x, y: height - top) }
func white(_ alpha: CGFloat) -> CGColor { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha) }
func black(_ alpha: CGFloat) -> CGColor { CGColor(srgbRed: 0, green: 0, blue: 0, alpha: alpha) }

func makeContext(_ scale: CGFloat) -> CGContext {
    CGContext(data: nil, width: Int(width * scale), height: Int(height * scale),
              bitsPerComponent: 8, bytesPerRow: 0, space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func blurred(_ image: CGImage, radius: Double) -> CGImage {
    let ci = CIImage(cgImage: image)
    let result = ci.clampedToExtent()
        .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
        .cropped(to: ci.extent)
    return ciContext.createCGImage(result, from: ci.extent)!
}

func drawText(_ text: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, centerY: CGFloat) {
    let string = NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(white: 1, alpha: alpha),
    ])
    let bounds = string.size()
    string.draw(at: CGPoint(x: (width - bounds.width) / 2, y: height - centerY - bounds.height / 2))
}

func render(_ scale: CGFloat, to name: String) {
    let full = CGRect(x: 0, y: 0, width: width, height: height)

    // Screenshot: fill the window, centered horizontally, aligned to the top
    let base = makeContext(scale)
    base.scaleBy(x: scale, y: scale)
    base.setFillColor(white(1))
    base.fill(full)
    base.interpolationQuality = .high
    let fill = max(width / CGFloat(photo.width), height / CGFloat(photo.height))
    let w = CGFloat(photo.width) * fill, h = CGFloat(photo.height) * fill
    base.draw(photo, in: rect((width - w) / 2, 0, w, h))
    let sharp = base.makeImage()!

    let radius = blurPercent / 100 * 30 * Double(scale)
    let context = makeContext(scale)
    context.scaleBy(x: scale, y: scale)
    context.draw(blurred(sharp, radius: radius), in: full)

    // Darken the lower part so the white instructions stay readable
    let shade = CGGradient(colorsSpace: space,
                           colors: [black(0), black(0.7), black(0.8)] as CFArray,
                           locations: [0, 0.35, 1])!
    context.drawLinearGradient(shade, start: point(0, 385), end: point(0, height),
                               options: [.drawsAfterEndLocation])

    // Frosted panel. Finder draws black icon labels, so it has to stay light.
    let panel = rect(40, iconY - 80, width - 80, 200)
    let shape = CGPath(roundedRect: panel, cornerWidth: 36, cornerHeight: 36, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -8 * scale), blur: 24 * scale, color: black(0.3))
    context.addPath(shape)
    context.setFillColor(white(1))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(shape)
    context.clip()
    context.draw(blurred(sharp, radius: radius * 6), in: full)
    context.setFillColor(white(0.55))
    context.fill(panel)
    context.restoreGState()

    context.addPath(shape)
    context.setStrokeColor(white(0.7))
    context.setLineWidth(1)
    context.strokePath()

    // Arrow from the app to Applications, with a soft shadow to lift it
    let mid = (appX + linkX) / 2, arrowY = iconY + 16
    context.saveGState()
    context.setShadow(offset: .zero, blur: 4 * scale, color: black(0.35))
    context.setStrokeColor(white(0.95))
    context.setLineWidth(4)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.move(to: point(mid - 40, arrowY))
    context.addLine(to: point(mid + 40, arrowY))
    context.move(to: point(mid + 18, arrowY - 13))
    context.addLine(to: point(mid + 40, arrowY))
    context.addLine(to: point(mid + 18, arrowY + 13))
    context.strokePath()
    context.restoreGState()

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    drawText("To install \(appName),", size: 20, weight: .bold, alpha: 1, centerY: 448)
    drawText("drag the icon into the Applications folder", size: 13, weight: .regular,
             alpha: 0.7, centerY: 476)
    NSGraphicsContext.restoreGraphicsState()

    let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
    let output = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    let dpi = 72 * Double(scale)
    CGImageDestinationAddImage(output, context.makeImage()!, [
        kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi,
    ] as CFDictionary)
    guard CGImageDestinationFinalize(output) else { fatalError("Cannot write \(name)") }
}

render(1, to: "background.png")
render(2, to: "background@2x.png")
