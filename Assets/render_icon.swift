import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: render_icon <output_png_path> <output_icns_path>\n", stderr)
    exit(1)
}
let pngOutPath = CommandLine.arguments[1]
let icnsOutPath = CommandLine.arguments[2]
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

func cgColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(colorSpace: colorSpace, components: [r, g, b, alpha])!
}

/// Apple-style continuous squircle path (superellipse approximation via cubic Beziers)
func makeSquirclePath(in rect: CGRect, radius r: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let minX = rect.minX, maxX = rect.maxX
    let minY = rect.minY, maxY = rect.maxY
    let k: CGFloat = r * 1.18
    let c: CGFloat = r * 0.44

    path.move(to: CGPoint(x: minX + k, y: minY))
    path.addLine(to: CGPoint(x: maxX - k, y: minY))
    path.addCurve(to: CGPoint(x: maxX, y: minY + k),
                  control1: CGPoint(x: maxX - c, y: minY),
                  control2: CGPoint(x: maxX, y: minY + c))
    path.addLine(to: CGPoint(x: maxX, y: maxY - k))
    path.addCurve(to: CGPoint(x: maxX - k, y: maxY),
                  control1: CGPoint(x: maxX, y: maxY - c),
                  control2: CGPoint(x: maxX - c, y: maxY))
    path.addLine(to: CGPoint(x: minX + k, y: maxY))
    path.addCurve(to: CGPoint(x: minX, y: maxY - k),
                  control1: CGPoint(x: minX + c, y: maxY),
                  control2: CGPoint(x: minX, y: maxY - c))
    path.addLine(to: CGPoint(x: minX, y: minY + k))
    path.addCurve(to: CGPoint(x: minX + k, y: minY),
                  control1: CGPoint(x: minX, y: minY + c),
                  control2: CGPoint(x: minX + c, y: minY))
    path.closeSubpath()
    return path
}

/// Exact stadium/capsule path between two points (mathematically smooth semicircles)
func makeCapsulePath(from p1: CGPoint, to p2: CGPoint, width: CGFloat) -> CGPath {
    let r = width * 0.5
    let dx = p2.x - p1.x
    let dy = p2.y - p1.y
    let angle = atan2(dy, dx)
    let path = CGMutablePath()
    path.addArc(center: p1, radius: r, startAngle: angle + .pi / 2, endAngle: angle - .pi / 2, clockwise: false)
    path.addArc(center: p2, radius: r, startAngle: angle - .pi / 2, endAngle: angle + .pi / 2, clockwise: false)
    path.closeSubpath()
    return path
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

    let sqRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let sqRadius: CGFloat = 186
    let sqPath = makeSquirclePath(in: sqRect, radius: sqRadius)

    // 0. Grounded macOS squircle drop shadow (scaled for resolution independence)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18 * scale), blur: 34 * scale, color: cgColor(0x04070D, alpha: 0.40))
    ctx.setFillColor(cgColor(0x0E131D, alpha: 1.0))
    ctx.addPath(sqPath)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -5 * scale), blur: 10 * scale, color: cgColor(0x000000, alpha: 0.25))
    ctx.setFillColor(cgColor(0x0E131D, alpha: 1.0))
    ctx.addPath(sqPath)
    ctx.fillPath()
    ctx.restoreGState()

    // 1. Deep Refined Graphite-Navy Silk Canvas
    ctx.saveGState()
    ctx.addPath(sqPath)
    ctx.clip()

    let bgGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            cgColor(0x2B3447),
            cgColor(0x1C2230),
            cgColor(0x131721)
        ] as CFArray,
        locations: [0.0, 0.50, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: 512, y: 100),
        end: CGPoint(x: 512, y: 924),
        options: []
    )

    // Overhead soft studio skylight
    let studioLight = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            cgColor(0x98C5FF, alpha: 0.22),
            cgColor(0x5A8FFF, alpha: 0.05),
            cgColor(0x5A8FFF, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawRadialGradient(
        studioLight,
        startCenter: CGPoint(x: 512, y: 150),
        startRadius: 0,
        endCenter: CGPoint(x: 512, y: 150),
        endRadius: 580,
        options: [.drawsBeforeStartLocation]
    )

    // Subtle recessed inner optical glass rim
    let trayRect = sqRect.insetBy(dx: 26, dy: 26)
    let trayPath = makeSquirclePath(in: trayRect, radius: 162)
    ctx.saveGState()
    ctx.addPath(trayPath)
    ctx.setFillColor(cgColor(0x0B0F17, alpha: 0.16))
    ctx.fillPath()
    ctx.addPath(trayPath)
    ctx.setStrokeColor(cgColor(0xFFFFFF, alpha: 0.065))
    ctx.setLineWidth(1.5)
    ctx.strokePath()
    ctx.restoreGState()

    // Soft sapphire backlight aura behind the K monogram
    let haloGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            cgColor(0x5EA6FF, alpha: 0.30),
            cgColor(0x4570E8, alpha: 0.10),
            cgColor(0x4570E8, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawRadialGradient(
        haloGrad,
        startCenter: CGPoint(x: 524, y: 512),
        startRadius: 20,
        endCenter: CGPoint(x: 524, y: 512),
        endRadius: 340,
        options: [.drawsBeforeStartLocation]
    )

    // 2. Unified Sculptural Geometric "K" Monogram (3 tactile overlapping planes)
    let strokeW: CGFloat = 104
    let stemTop = CGPoint(x: 344, y: 314)
    let stemBot = CGPoint(x: 344, y: 710)
    let junction = CGPoint(x: 412, y: 518)
    let upperEnd = CGPoint(x: 684, y: 314)
    let lowerStart = CGPoint(x: 468, y: 484)
    let lowerEnd = CGPoint(x: 686, y: 710)

    let stemPath = makeCapsulePath(from: stemTop, to: stemBot, width: strokeW)
    let lowerLegPath = makeCapsulePath(from: lowerStart, to: lowerEnd, width: strokeW)
    let upperArmPath = makeCapsulePath(from: junction, to: upperEnd, width: strokeW)

    // Layer 1 (Back): Lower diagonal leg
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -22 * scale), blur: 38 * scale, color: cgColor(0x040710, alpha: 0.60))
    ctx.setFillColor(cgColor(0x3B72F6, alpha: 1.0))
    ctx.addPath(lowerLegPath)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(lowerLegPath)
    ctx.clip()
    let legGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            cgColor(0x2F66E8),
            cgColor(0x4F84FF),
            cgColor(0x72AAFF)
        ] as CFArray,
        locations: [0.0, 0.50, 1.0]
    )!
    ctx.drawLinearGradient(legGrad, start: CGPoint(x: 440, y: 460), end: CGPoint(x: 720, y: 745), options: [])
    ctx.addPath(lowerLegPath)
    ctx.setStrokeColor(cgColor(0xB8DCFF, alpha: 0.40))
    ctx.setLineWidth(4.5)
    ctx.strokePath()
    ctx.restoreGState()

    // Layer 2 (Middle): Upper diagonal arm (casts crisp soft shadow onto lower leg)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18 * scale), blur: 30 * scale, color: cgColor(0x050C20, alpha: 0.54))
    ctx.setFillColor(cgColor(0x7CC4FF, alpha: 1.0))
    ctx.addPath(upperArmPath)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(upperArmPath)
    ctx.clip()
    let upperGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            cgColor(0xD2EFFF),
            cgColor(0x7EC3FF),
            cgColor(0x4A8DFF)
        ] as CFArray,
        locations: [0.0, 0.48, 1.0]
    )!
    ctx.drawLinearGradient(upperGrad, start: CGPoint(x: 720, y: 270), end: CGPoint(x: 380, y: 565), options: [])
    ctx.addPath(upperArmPath)
    ctx.setStrokeColor(cgColor(0xEFF9FF, alpha: 0.70))
    ctx.setLineWidth(4.5)
    ctx.strokePath()
    ctx.restoreGState()

    // Layer 3 (Front): Left Vertical Stem (Platinum-Pearl Satin Pillar)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 10 * scale, height: -18 * scale), blur: 32 * scale, color: cgColor(0x060C18, alpha: 0.50))
    ctx.setFillColor(cgColor(0xFFFFFF, alpha: 1.0))
    ctx.addPath(stemPath)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(stemPath)
    ctx.clip()
    let pillarGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            cgColor(0xFFFFFF),
            cgColor(0xEFF4FD),
            cgColor(0xCBD7EA)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(pillarGrad, start: CGPoint(x: 295, y: 260), end: CGPoint(x: 395, y: 760), options: [])
    ctx.addPath(stemPath)
    ctx.setStrokeColor(cgColor(0xFFFFFF, alpha: 0.78))
    ctx.setLineWidth(4.5)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState() // end squircle clip

    // 3. Crisp Apple-style top-lit specular inner bevel on the squircle
    let innerRect = sqRect.insetBy(dx: 2.0, dy: 2.0)
    let innerPath = makeSquirclePath(in: innerRect, radius: sqRadius - 2.0)
    ctx.saveGState()
    let stroked = innerPath.copy(strokingWithWidth: 4.0, lineCap: .round, lineJoin: .round, miterLimit: 10)
    ctx.addPath(stroked)
    ctx.clip()
    let rimGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            cgColor(0xFFFFFF, alpha: 0.38),
            cgColor(0xD8E8FF, alpha: 0.152),
            cgColor(0xFFFFFF, alpha: 0.10),
            cgColor(0x88B4FF, alpha: 0.15)
        ] as CFArray,
        locations: [0.0, 0.28, 0.72, 1.0]
    )!
    ctx.drawLinearGradient(
        rimGrad,
        start: CGPoint(x: sqRect.midX, y: sqRect.minY),
        end: CGPoint(x: sqRect.midX, y: sqRect.maxY),
        options: []
    )
    ctx.restoreGState()

    // Outer 1.5px dark hairline for crisp edge separation on light wallpapers
    ctx.saveGState()
    ctx.addPath(makeSquirclePath(in: sqRect.insetBy(dx: 0.75, dy: 0.75), radius: sqRadius - 0.75))
    ctx.setStrokeColor(cgColor(0x060910, alpha: 0.45))
    ctx.setLineWidth(1.5)
    ctx.strokePath()
    ctx.restoreGState()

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
