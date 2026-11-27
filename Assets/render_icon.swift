import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: render_icon <output_png_path> <output_icns_path>\n", stderr)
    exit(1)
}
let pngOutPath = CommandLine.arguments[1]
let icnsOutPath = CommandLine.arguments[2]
let colorSpace = CGColorSpaceCreateDeviceRGB()

func cgColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(colorSpace: colorSpace, components: [r, g, b, alpha])!
}

func renderPNGData(size: Int) -> Data {
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fputs("Failed to create CGContext\n", stderr)
        exit(1)
    }

    let scale = CGFloat(size) / 1024.0
    ctx.translateBy(x: 0, y: CGFloat(size))
    ctx.scaleBy(x: scale, y: -scale)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    let squircleRect = CGRect(x: 88, y: 88, width: 848, height: 848)
    let squirclePath = CGPath(roundedRect: squircleRect, cornerWidth: 190, cornerHeight: 190, transform: nil)

    // 1. Background gradient inside squircle
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    let bgGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [cgColor(0x31394A), cgColor(0x242A36), cgColor(0x1A1F29)] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 88, y: 88), end: CGPoint(x: 936, y: 936), options: [])

    // 2. Silky top-left radial glow (startRadius = 0 so no center artifact)
    let glowGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [cgColor(0x6FA6FF, alpha: 0.22), cgColor(0x6FA6FF, alpha: 0.05), cgColor(0x6FA6FF, alpha: 0.0)] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: 320, y: 220),
        startRadius: 0,
        endCenter: CGPoint(x: 320, y: 220),
        endRadius: 560,
        options: [.drawsBeforeStartLocation]
    )

    // 3. Subtle split-preview right pane highlight
    let paneGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [cgColor(0xFFFFFF, alpha: 0.055), cgColor(0xFFFFFF, alpha: 0.015)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 512, y: 88, width: 424, height: 848))
    ctx.drawLinearGradient(paneGrad, start: CGPoint(x: 512, y: 88), end: CGPoint(x: 512, y: 936), options: [])
    ctx.restoreGState()

    ctx.setStrokeColor(cgColor(0xFFFFFF, alpha: 0.06))
    ctx.setLineWidth(2)
    ctx.move(to: CGPoint(x: 512, y: 156))
    ctx.addLine(to: CGPoint(x: 512, y: 868))
    ctx.strokePath()
    ctx.restoreGState()

    // 4. Inner rim highlight
    ctx.saveGState()
    let rimPath = CGPath(roundedRect: CGRect(x: 90, y: 90, width: 844, height: 844), cornerWidth: 188, cornerHeight: 188, transform: nil)
    ctx.addPath(rimPath)
    ctx.setStrokeColor(cgColor(0xFFFFFF, alpha: 0.16))
    ctx.setLineWidth(3.5)
    ctx.strokePath()
    ctx.restoreGState()

    // 5. Geometric K — Left vertical stem
    ctx.saveGState()
    let stemPath = CGPath(roundedRect: CGRect(x: 296, y: 274, width: 94, height: 476), cornerWidth: 47, cornerHeight: 47, transform: nil)
    ctx.addPath(stemPath)
    ctx.clip()
    let stemGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [cgColor(0xF7F9FF), cgColor(0xCBD5EA)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(stemGrad, start: CGPoint(x: 296, y: 274), end: CGPoint(x: 296, y: 750), options: [])
    ctx.restoreGState()

    // 6. Geometric K — Right precision chevron arms
    ctx.saveGState()
    let wingPath = CGMutablePath()
    wingPath.move(to: CGPoint(x: 656, y: 290))
    wingPath.addCurve(to: CGPoint(x: 723, y: 289), control1: CGPoint(x: 674, y: 271), control2: CGPoint(x: 704, y: 271))
    wingPath.addCurve(to: CGPoint(x: 724, y: 357), control1: CGPoint(x: 742, y: 308), control2: CGPoint(x: 742, y: 338))
    wingPath.addLine(to: CGPoint(x: 560, y: 512))
    wingPath.addLine(to: CGPoint(x: 724, y: 667))
    wingPath.addCurve(to: CGPoint(x: 723, y: 735), control1: CGPoint(x: 742, y: 686), control2: CGPoint(x: 742, y: 716))
    wingPath.addCurve(to: CGPoint(x: 656, y: 734), control1: CGPoint(x: 704, y: 753), control2: CGPoint(x: 674, y: 753))
    wingPath.addLine(to: CGPoint(x: 463, y: 548))
    wingPath.addCurve(to: CGPoint(x: 463, y: 476), control1: CGPoint(x: 443, y: 528), control2: CGPoint(x: 443, y: 496))
    wingPath.closeSubpath()

    ctx.addPath(wingPath)
    ctx.clip()
    let wingGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [cgColor(0x88C0FF), cgColor(0x639BFF), cgColor(0x8B7BFF)] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(wingGrad, start: CGPoint(x: 450, y: 280), end: CGPoint(x: 740, y: 745), options: [])
    ctx.restoreGState()

    // 7. Subtle focal dot
    ctx.setFillColor(cgColor(0xEAF2FF, alpha: 0.35))
    ctx.fillEllipse(in: CGRect(x: 498, y: 498, width: 28, height: 28))

    guard let cgImage = ctx.makeImage() else {
        fputs("Failed to create CGImage\n", stderr)
        exit(1)
    }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode PNG\n", stderr)
        exit(1)
    }
    return data
}

func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

// Write 1024x1024 PNG preview
let png1024 = renderPNGData(size: 1024)
try png1024.write(to: URL(fileURLWithPath: pngOutPath))

// Assemble standard macOS ICNS with PNG-encoded multi-resolution chunks
let entries: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("ic11", 32),
    ("icp6", 64),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024)
]

var cache: [Int: Data] = [1024: png1024]
var body = Data()
for (ostype, px) in entries {
    let imgData: Data
    if let cached = cache[px] {
        imgData = cached
    } else {
        let rendered = renderPNGData(size: px)
        cache[px] = rendered
        imgData = rendered
    }
    body.append(contentsOf: ostype.utf8)
    appendUInt32BE(&body, UInt32(imgData.count + 8))
    body.append(imgData)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
appendUInt32BE(&icns, UInt32(body.count + 8))
icns.append(body)
try icns.write(to: URL(fileURLWithPath: icnsOutPath))
