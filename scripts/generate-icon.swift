#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let fileManager = FileManager.default
let tempRoot = fileManager.temporaryDirectory.appendingPathComponent(
    "petitmac-icon-\(UUID().uuidString)",
    isDirectory: true
)
let iconsetURL = tempRoot.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: tempRoot) }

func srgb(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

func renderIcon(pixelSize: Int) -> Data {
    let size = CGFloat(pixelSize)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)

    // macOS squircle inset (~10% padding)
    let inset = size * 0.08
    let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(
        roundedRect: cardRect,
        cornerWidth: cornerRadius,
        cornerHeight: cornerRadius,
        transform: nil
    )

    // Background celestial gradient
    context.saveGState()
    context.addPath(cardPath)
    context.clip()

    let bgGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [srgb(0x1E2847), srgb(0x13192B), srgb(0x0B0F1A)] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    context.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: cardRect.minX, y: cardRect.maxY),
        end: CGPoint(x: cardRect.maxX, y: cardRect.minY),
        options: []
    )

    // Subtle atmospheric glows
    let blueGlow = CGGradient(
        colorsSpace: colorSpace,
        colors: [srgb(0x84BCFF, alpha: 0.30), srgb(0x84BCFF, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    context.drawRadialGradient(
        blueGlow,
        startCenter: CGPoint(x: cardRect.maxX * 0.82, y: cardRect.maxY * 0.82),
        startRadius: 0,
        endCenter: CGPoint(x: cardRect.maxX * 0.82, y: cardRect.maxY * 0.82),
        endRadius: cardRect.width * 0.65,
        options: []
    )

    let goldGlow = CGGradient(
        colorsSpace: colorSpace,
        colors: [srgb(0xF7D768, alpha: 0.26), srgb(0xF7D768, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    let center = CGPoint(x: size * 0.5, y: size * 0.5)
    context.drawRadialGradient(
        goldGlow,
        startCenter: center,
        startRadius: 0,
        endCenter: center,
        endRadius: cardRect.width * 0.48,
        options: []
    )

    // Background stars
    let stars: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (0.24, 0.78, 0.014, 0.65),
        (0.76, 0.80, 0.018, 0.75),
        (0.22, 0.28, 0.012, 0.45),
        (0.80, 0.30, 0.013, 0.50),
        (0.35, 0.86, 0.010, 0.40),
    ]
    for (sx, sy, sr, alpha) in stars {
        let r = cardRect.width * sr
        let cx = cardRect.minX + cardRect.width * sx
        let cy = cardRect.minY + cardRect.height * sy
        context.setFillColor(srgb(0xFFE9A8, alpha: alpha))
        context.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
    }

    // Back orbital ring arc
    let ringWidth = cardRect.width * 0.72
    let ringHeight = cardRect.width * 0.24
    let ringStroke = max(2.0, size * 0.036)

    func drawRingArc(front: Bool) {
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: 22.0 * .pi / 180.0)
        let path = CGMutablePath()
        let startAngle: CGFloat = front ? .pi : 0
        let endAngle: CGFloat = front ? (.pi * 2.0) : .pi
        let steps = 48
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let angle = startAngle + (endAngle - startAngle) * t
            let pt = CGPoint(x: cos(angle) * ringWidth * 0.5, y: sin(angle) * ringHeight * 0.5)
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        context.addPath(path)
        context.setLineWidth(ringStroke)
        context.setLineCap(.round)
        context.setStrokeColor(front ? srgb(0x94C7FF, alpha: 0.94) : srgb(0x84BCFF, alpha: 0.45))
        context.strokePath()
        context.restoreGState()
    }

    drawRingArc(front: false)

    // Planet sphere
    let planetRadius = cardRect.width * 0.245
    let planetRect = CGRect(
        x: center.x - planetRadius,
        y: center.y - planetRadius,
        width: planetRadius * 2,
        height: planetRadius * 2
    )
    context.saveGState()
    context.addEllipse(in: planetRect)
    context.clip()
    let planetGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [srgb(0xFFF0B8), srgb(0xF7D768), srgb(0xE09C44)] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    context.drawLinearGradient(
        planetGradient,
        start: CGPoint(x: planetRect.minX, y: planetRect.maxY),
        end: CGPoint(x: planetRect.maxX, y: planetRect.minY),
        options: []
    )
    let highlight = CGGradient(
        colorsSpace: colorSpace,
        colors: [srgb(0xFFFFFF, alpha: 0.55), srgb(0xFFFFFF, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    let highlightCenter = CGPoint(
        x: center.x - planetRadius * 0.34,
        y: center.y + planetRadius * 0.34
    )
    context.drawRadialGradient(
        highlight,
        startCenter: highlightCenter,
        startRadius: 0,
        endCenter: highlightCenter,
        endRadius: planetRadius * 0.85,
        options: []
    )
    context.restoreGState()

    drawRingArc(front: true)

    // 4-point sparkle star in upper-right
    let spX = center.x + cardRect.width * 0.27
    let spY = center.y + cardRect.width * 0.24
    let spR = cardRect.width * 0.085
    let spInner = spR * 0.28
    let sparkle = CGMutablePath()
    sparkle.move(to: CGPoint(x: spX, y: spY + spR))
    sparkle.addLine(to: CGPoint(x: spX + spInner, y: spY + spInner))
    sparkle.addLine(to: CGPoint(x: spX + spR, y: spY))
    sparkle.addLine(to: CGPoint(x: spX + spInner, y: spY - spInner))
    sparkle.addLine(to: CGPoint(x: spX, y: spY - spR))
    sparkle.addLine(to: CGPoint(x: spX - spInner, y: spY - spInner))
    sparkle.addLine(to: CGPoint(x: spX - spR, y: spY))
    sparkle.addLine(to: CGPoint(x: spX - spInner, y: spY + spInner))
    sparkle.closeSubpath()
    context.addPath(sparkle)
    context.setFillColor(srgb(0xFFE9A8, alpha: 0.98))
    context.fillPath()

    context.restoreGState()

    // Specular border around icon card
    context.addPath(cardPath)
    context.setLineWidth(max(1.0, size * 0.012))
    context.setStrokeColor(srgb(0x7A8EC2, alpha: 0.45))
    context.strokePath()

    let image = context.makeImage()!
    let rep = NSBitmapImageRep(cgImage: image)
    return rep.representation(using: .png, properties: [:])!
}

let variants: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, px) in variants {
    let pngData = renderIcon(pixelSize: px)
    try pngData.write(to: iconsetURL.appendingPathComponent(filename))
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else {
    fputs("iconutil failed with exit code \(process.terminationStatus)\n", stderr)
    exit(process.terminationStatus)
}
