#!/usr/bin/env swift
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Pure Apple macOS Liquid Glass icon: machined neutral titanium/silver-glass squircle
/// with two clean refracted optical plates. Zero neon glow, zero AI sparkles.
func drawRefractIcon(size: Int, roundedMask: Bool = true) -> CGImage? {
    let w = CGFloat(size)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let inset = roundedMask ? w * 0.085 : 0
    let box = CGRect(x: inset, y: inset, width: w - inset * 2, height: w - inset * 2)
    let cornerR = box.width * 0.225
    let platePath = CGPath(roundedRect: box, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)

    // Subtle Apple icon shadow
    if roundedMask {
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -w * 0.018),
            blur: w * 0.036,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.28)
        )
        ctx.setFillColor(CGColor(red: 0.12, green: 0.12, blue: 0.13, alpha: 1.0))
        ctx.addPath(platePath)
        ctx.fillPath()
        ctx.restoreGState()
    }

    ctx.saveGState()
    ctx.addPath(platePath)
    ctx.clip()

    // 1. Neutral Apple Space Black / Anodized Graphite vertical gradient (like Pro Apps / System Settings)
    let bgColors = [
        CGColor(red: 0.20, green: 0.205, blue: 0.22, alpha: 1.0),
        CGColor(red: 0.11, green: 0.115, blue: 0.125, alpha: 1.0),
        CGColor(red: 0.075, green: 0.078, blue: 0.085, alpha: 1.0)
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: box.midX, y: box.maxY),
            end: CGPoint(x: box.midX, y: box.minY),
            options: []
        )
    }

    // Subtle neutral studio top light sheen (zero color cast)
    if let topLight = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.12),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    ) {
        ctx.drawRadialGradient(
            topLight,
            startCenter: CGPoint(x: box.midX, y: box.maxY * 0.92),
            startRadius: 0,
            endCenter: CGPoint(x: box.midX, y: box.maxY * 0.92),
            endRadius: box.width * 0.72,
            options: []
        )
    }

    // 2. Two clean, crisp overlapping optical glass plates (pure frosted neutral glass)
    let cx = box.midX
    let cy = box.midY
    let plateSize = box.width * 0.44
    let plateR = plateSize * 0.24

    let drawGlassPlate: (CGPoint, CGFloat, CGFloat, CGFloat) -> Void = { center, s, fillTopAlpha, rimAlpha in
        let rect = CGRect(x: center.x - s / 2, y: center.y - s / 2, width: s, height: s)
        let path = CGPath(roundedRect: rect, cornerWidth: plateR, cornerHeight: plateR, transform: nil)

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.06),
            blur: s * 0.14,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.36)
        )
        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.06))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        if let g = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(red: 1, green: 1, blue: 1, alpha: fillTopAlpha),
                CGColor(red: 0.92, green: 0.93, blue: 0.95, alpha: fillTopAlpha * 0.38),
                CGColor(red: 1, green: 1, blue: 1, alpha: fillTopAlpha * 0.56)
            ] as CFArray,
            locations: [0.0, 0.55, 1.0]
        ) {
            ctx.drawLinearGradient(
                g,
                start: CGPoint(x: rect.minX, y: rect.maxY),
                end: CGPoint(x: rect.maxX, y: rect.minY),
                options: []
            )
        }
        ctx.restoreGState()

        ctx.addPath(path)
        ctx.setLineWidth(max(1.0, w * 0.012))
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: rimAlpha))
        ctx.strokePath()
    }

    // Back plate (subtly offset right-down — represents original frame)
    drawGlassPlate(
        CGPoint(x: cx + box.width * 0.085, y: cy - box.height * 0.085),
        plateSize,
        0.24,
        0.34
    )

    // Front plate (offset left-up — represents refracted pure glass copy)
    drawGlassPlate(
        CGPoint(x: cx - box.width * 0.085, y: cy + box.height * 0.085),
        plateSize,
        0.64,
        0.82
    )

    // Clean top edge hairline highlight on outer squircle
    ctx.addPath(platePath)
    ctx.setLineWidth(max(1.0, w * 0.010))
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
    ctx.strokePath()

    ctx.restoreGState()
    return ctx.makeImage()
}

func savePNG(_ image: CGImage, to url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "IconGen", code: 2)
    }
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconsetDir = root.appendingPathComponent("build/Refract.iconset", isDirectory: true)
let chromeIconsDir = root.appendingPathComponent("ChromeExtension/public/icons", isDirectory: true)

try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: chromeIconsDir, withIntermediateDirectories: true)

let macSpecs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in macSpecs {
    if let img = drawRefractIcon(size: px, roundedMask: true) {
        try savePNG(img, to: iconsetDir.appendingPathComponent(filename))
    }
}

for px in [16, 32, 48, 128] {
    if let img = drawRefractIcon(size: px, roundedMask: true) {
        try savePNG(img, to: chromeIconsDir.appendingPathComponent("icon-\(px).png"))
    }
}

print("Generated neutral Apple Liquid Glass icons.")
