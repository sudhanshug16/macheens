#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    let scale = size / 1024.0
    cg.scaleBy(x: scale, y: scale)

    // macOS squircle-like rounded background in machined aluminum (#F7F8FA) with dark inner border
    let inset: CGFloat = 92
    let cardRect = CGRect(x: inset, y: inset, width: 1024 - inset * 2, height: 1024 - inset * 2)
    let cornerRadius: CGFloat = 190
    let bgPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft outer drop shadow
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: NSColor(white: 0.05, alpha: 0.25).cgColor)
    cg.setFillColor(NSColor(srgbRed: 0.969, green: 0.973, blue: 0.980, alpha: 1.0).cgColor)
    cg.addPath(bgPath)
    cg.fillPath()
    cg.restoreGState()

    // Subtle machined border
    cg.setStrokeColor(NSColor(srgbRed: 0.82, green: 0.85, blue: 0.88, alpha: 1.0).cgColor)
    cg.setLineWidth(14)
    cg.addPath(bgPath)
    cg.strokePath()

    // Dual server rack units (matches Paper UI glyph)
    let inkColor = NSColor(srgbRed: 0.071, green: 0.082, blue: 0.094, alpha: 1.0).cgColor
    let orangeColor = NSColor(srgbRed: 0.851, green: 0.275, blue: 0.071, alpha: 1.0).cgColor
    let lineMuted = NSColor(srgbRed: 0.541, green: 0.576, blue: 0.620, alpha: 1.0).cgColor

    let rackX: CGFloat = 232
    let rackW: CGFloat = 560
    let rackH: CGFloat = 196
    let rackRadius: CGFloat = 46

    // Top rack unit (CoreGraphics y=0 is bottom, so top unit has higher y)
    let topRack = CGRect(x: rackX, y: 548, width: rackW, height: rackH)
    let bottomRack = CGRect(x: rackX, y: 280, width: rackW, height: rackH)

    cg.setStrokeColor(inkColor)
    cg.setLineWidth(34)
    cg.addPath(CGPath(roundedRect: topRack, cornerWidth: rackRadius, cornerHeight: rackRadius, transform: nil))
    cg.addPath(CGPath(roundedRect: bottomRack, cornerWidth: rackRadius, cornerHeight: rackRadius, transform: nil))
    cg.strokePath()

    // Status LEDs (top steel black, bottom safety orange)
    let dotRadius: CGFloat = 34
    cg.setFillColor(inkColor)
    cg.fillEllipse(in: CGRect(x: 334 - dotRadius, y: 646 - dotRadius, width: dotRadius * 2, height: dotRadius * 2))

    cg.setFillColor(orangeColor)
    cg.fillEllipse(in: CGRect(x: 334 - dotRadius, y: 378 - dotRadius, width: dotRadius * 2, height: dotRadius * 2))

    // Vent / bar lines on right side of each rack unit
    cg.setStrokeColor(lineMuted)
    cg.setLineWidth(30)
    cg.setLineCap(.round)
    cg.move(to: CGPoint(x: 472, y: 646))
    cg.addLine(to: CGPoint(x: 694, y: 646))
    cg.move(to: CGPoint(x: 472, y: 378))
    cg.addLine(to: CGPoint(x: 694, y: 378))
    cg.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let sizes: [(String, Int)] = [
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

for (filename, px) in sizes {
    guard let data = renderIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: outputDir.appendingPathComponent(filename))
}
