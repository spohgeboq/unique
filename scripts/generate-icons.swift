#!/usr/bin/env swift
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

func drawRefractIcon(size: Int, roundedMask: Bool = true) -> CGImage? {
    let w = CGFloat(size)
    let h = CGFloat(size)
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

    // macOS Tahoe squircle inset
    let inset = roundedMask ? w * 0.085 : 0
    let box = CGRect(x: inset, y: inset, width: w - inset * 2, height: h - inset * 2)
    let cornerR = box.width * 0.225

    // Drop shadow behind macOS icon plate
    if roundedMask {
        ctx.saveGState()
        let shadowPath = CGPath(roundedRect: box, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)
        ctx.setShadow(offset: CGSize(width: 0, height: -w * 0.022), blur: w * 0.045, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.42))
        ctx.setFillColor(CGColor(red: 0.05, green: 0.07, blue: 0.13, alpha: 1.0))
        ctx.addPath(shadowPath)
        ctx.fillPath()
        ctx.restoreGState()
    }

    // Clip to continuous rounded rect
    let platePath = CGPath(roundedRect: box, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)
    ctx.saveGState()
    ctx.addPath(platePath)
    ctx.clip()

    // 1. Deep optical obsidian-slate base gradient
    let bgColors = [
        CGColor(red: 0.055, green: 0.075, blue: 0.145, alpha: 1.0),
        CGColor(red: 0.085, green: 0.115, blue: 0.220, alpha: 1.0),
        CGColor(red: 0.045, green: 0.060, blue: 0.115, alpha: 1.0)
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 0.52, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: box.minX, y: box.maxY),
            end: CGPoint(x: box.maxX, y: box.minY),
            options: []
        )
    }

    // 2. Ambient caustic glow orbs (Liquid Glass refraction energy)
    let drawOrb: (CGPoint, CGFloat, CGColor, CGColor) -> Void = { center, radius, inner, outer in
        if let g = CGGradient(colorsSpace: cs, colors: [inner, outer] as CFArray, locations: [0.0, 1.0]) {
            ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        }
    }
    drawOrb(
        CGPoint(x: box.minX + box.width * 0.28, y: box.minY + box.height * 0.72),
        box.width * 0.58,
        CGColor(red: 0.25, green: 0.72, blue: 1.0, alpha: 0.42),
        CGColor(red: 0.25, green: 0.72, blue: 1.0, alpha: 0.0)
    )
    drawOrb(
        CGPoint(x: box.minX + box.width * 0.75, y: box.minY + box.height * 0.30),
        box.width * 0.56,
        CGColor(red: 0.62, green: 0.44, blue: 1.0, alpha: 0.38),
        CGColor(red: 0.62, green: 0.44, blue: 1.0, alpha: 0.0)
    )
    drawOrb(
        CGPoint(x: box.midX, y: box.minY + box.height * 0.18),
        box.width * 0.42,
        CGColor(red: 0.32, green: 0.92, blue: 0.85, alpha: 0.22),
        CGColor(red: 0.32, green: 0.92, blue: 0.85, alpha: 0.0)
    )

    // 3. Back refracted crystal shard (offset glass layer representing the "unique copy")
    let cx = box.midX
    let cy = box.midY
    let shardSize = box.width * 0.44
    let shardRadius = shardSize * 0.26

    let drawGlassLens: (CGPoint, CGFloat, CGFloat, CGFloat, [CGColor]) -> Void = { center, s, angleDeg, alpha, tintColors in
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angleDeg * .pi / 180.0)
        let rect = CGRect(x: -s / 2, y: -s / 2, width: s, height: s)
        let rPath = CGPath(roundedRect: rect, cornerWidth: shardRadius, cornerHeight: shardRadius, transform: nil)

        // Soft ambient drop shadow
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.06), blur: s * 0.16, color: CGColor(red: 0.0, green: 0.02, blue: 0.08, alpha: 0.42))
        ctx.addPath(rPath)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.08 * alpha))
        ctx.fillPath()
        ctx.restoreGState()

        // Glass body gradient
        ctx.saveGState()
        ctx.addPath(rPath)
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: tintColors as CFArray, locations: [0.0, 0.55, 1.0]) {
            ctx.drawLinearGradient(
                g,
                start: CGPoint(x: rect.minX, y: rect.maxY),
                end: CGPoint(x: rect.maxX, y: rect.minY),
                options: []
            )
        }
        // Top-left Liquid Glass specular sheen band
        let sheenRect = CGRect(x: rect.minX - s * 0.1, y: rect.midY + s * 0.05, width: s * 1.2, height: s * 0.55)
        if let sheen = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(red: 1, green: 1, blue: 1, alpha: 0.46 * alpha),
                CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
            ] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(
                sheen,
                start: CGPoint(x: sheenRect.midX, y: sheenRect.maxY),
                end: CGPoint(x: sheenRect.midX, y: sheenRect.minY),
                options: []
            )
        }
        ctx.restoreGState()

        // Specular rim stroke (double-bezel Apple Liquid Glass edge)
        ctx.addPath(rPath)
        ctx.setLineWidth(max(1.0, w * 0.011))
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.62 * alpha))
        ctx.strokePath()

        ctx.restoreGState()
    }

    // Back refracted layer (cool violet-blue tint)
    drawGlassLens(
        CGPoint(x: cx + box.width * 0.085, y: cy - box.height * 0.055),
        shardSize * 0.94,
        16.0,
        0.78,
        [
            CGColor(red: 0.68, green: 0.56, blue: 1.0, alpha: 0.48),
            CGColor(red: 0.35, green: 0.52, blue: 0.98, alpha: 0.24),
            CGColor(red: 0.20, green: 0.85, blue: 0.95, alpha: 0.32)
        ]
    )

    // Front primary Liquid Glass lens (pure luminous sapphire-pearl glass)
    drawGlassLens(
        CGPoint(x: cx - box.width * 0.055, y: cy + box.height * 0.045),
        shardSize * 1.04,
        -12.0,
        1.0,
        [
            CGColor(red: 0.94, green: 0.98, blue: 1.0, alpha: 0.52),
            CGColor(red: 0.55, green: 0.82, blue: 1.0, alpha: 0.28),
            CGColor(red: 0.78, green: 0.86, blue: 1.0, alpha: 0.36)
        ]
    )

    // Center specular diamond sparkle (optical focal point)
    let starR = box.width * 0.115
    ctx.saveGState()
    ctx.translateBy(x: cx - box.width * 0.055, y: cy + box.height * 0.045)
    let star = CGMutablePath()
    star.move(to: CGPoint(x: 0, y: starR))
    star.addQuadCurve(to: CGPoint(x: starR, y: 0), control: CGPoint(x: starR * 0.18, y: starR * 0.18))
    star.addQuadCurve(to: CGPoint(x: 0, y: -starR), control: CGPoint(x: starR * 0.18, y: -starR * 0.18))
    star.addQuadCurve(to: CGPoint(x: -starR, y: 0), control: CGPoint(x: -starR * 0.18, y: -starR * 0.18))
    star.addQuadCurve(to: CGPoint(x: 0, y: starR), control: CGPoint(x: -starR * 0.18, y: starR * 0.18))
    star.closeSubpath()
    ctx.setShadow(offset: .zero, blur: w * 0.035, color: CGColor(red: 0.65, green: 0.92, blue: 1.0, alpha: 0.9))
    ctx.addPath(star)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
    ctx.fillPath()
    ctx.restoreGState()

    // Outer plate hairline specular rim
    ctx.addPath(platePath)
    ctx.setLineWidth(max(1.0, w * 0.010))
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.24))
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

print("Generated macOS iconset at \(iconsetDir.path) and Chrome icons at \(chromeIconsDir.path)")
