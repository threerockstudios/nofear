#!/usr/bin/env swift
// NoFear — © 2026 Three Rocks Studios. All rights reserved.
// Generates the 1x (580x348) and 2x Retina (1160x696) Studio Alabaster Minimal
// Finder DMG background PNGs for tiffutil -cathidpicheck.
// Uses NoFear's Studio Alabaster surface so macOS Finder's black icon labels
// stay razor-sharp in both macOS Light Mode and Dark Mode.
//
// Usage:
//   swift scripts/generate-dmg-bg.swift <out_dir>

import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-dmg-bg.swift <out_dir>\n", stderr)
    exit(1)
}

let outDir = CommandLine.arguments[1]
let widthPt: CGFloat = 580
let heightPt: CGFloat = 348
// Finder Y-down icon center = 160 -> CoreGraphics Y-up = 348 - 160 = 188
let arrowCenterY: CGFloat = heightPt - 160

func drawArrow(center: NSPoint, length: CGFloat, color: NSColor) {
    let half = length / 2.0
    let startX = center.x - half
    let endX = center.x + half
    let y = center.y

    if let ctx = NSGraphicsContext.current?.cgContext {
        ctx.saveGState()
        let gradColors = [
            color.withAlphaComponent(0.12).cgColor,
            color.withAlphaComponent(0.76).cgColor,
            color.withAlphaComponent(0.92).cgColor
        ] as CFArray
        let grad = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: gradColors,
            locations: [0.0, 0.55, 1.0]
        )!
        ctx.addRect(CGRect(x: startX, y: y - 1.2, width: length - 2, height: 2.4))
        ctx.clip()
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: startX, y: y),
            end: CGPoint(x: endX, y: y),
            options: []
        )
        ctx.restoreGState()
    }

    let head = NSBezierPath()
    let wing: CGFloat = 8.5
    head.move(to: NSPoint(x: endX - wing, y: y + wing))
    head.line(to: NSPoint(x: endX, y: y))
    head.line(to: NSPoint(x: endX - wing, y: y - wing))
    head.lineWidth = 2.3
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    color.withAlphaComponent(0.86).setStroke()
    head.stroke()
}

func render(scale: CGFloat, to filePath: String) {
    let pxW = Int(widthPt * scale)
    let pxH = Int(heightPt * scale)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fputs("generate-dmg-bg: failed to create bitmap rep\n", stderr)
        exit(1)
    }
    rep.size = NSSize(width: widthPt, height: heightPt)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(x: 0, y: 0, width: widthPt, height: heightPt)

    // Studio Alabaster satin gradient (matches NoFear.app Light Studio canvas)
    let grad = NSGradient(
        starting: NSColor(calibratedRed: 0.961, green: 0.969, blue: 0.980, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.902, green: 0.918, blue: 0.945, alpha: 1.0)
    )!
    grad.draw(in: rect, angle: -90)

    // Soft centered radial lift
    if let ctx = NSGraphicsContext.current?.cgContext {
        ctx.saveGState()
        let colors = [
            NSColor(calibratedWhite: 1.0, alpha: 0.55).cgColor,
            NSColor(calibratedWhite: 1.0, alpha: 0.0).cgColor
        ] as CFArray
        let radial = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors,
            locations: [0.0, 1.0]
        )!
        let center = CGPoint(x: rect.midX, y: rect.midY + 26)
        ctx.drawRadialGradient(
            radial,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: 270,
            options: []
        )
        ctx.restoreGState()
    }

    // Discreet monospace brand wordmark at top
    let markAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .bold),
        .kern: 3.4,
        .foregroundColor: NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.18, alpha: 0.44)
    ]
    let mark = NSAttributedString(string: "NOFEAR", attributes: markAttrs)
    mark.draw(at: NSPoint(x: rect.midX - mark.size().width / 2.0, y: rect.maxY - 40))

    // Minimalist directional arrow centered between NoFear (left) and Applications (right)
    drawArrow(
        center: NSPoint(x: rect.midX, y: arrowCenterY),
        length: 56,
        color: NSColor(calibratedRed: 0.22, green: 0.26, blue: 0.33, alpha: 1.0)
    )

    // Quiet bottom instruction
    let hintAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 12, weight: .regular),
        .foregroundColor: NSColor(calibratedRed: 0.26, green: 0.30, blue: 0.37, alpha: 0.72)
    ]
    let hint = NSAttributedString(string: "Drag NoFear to Applications", attributes: hintAttrs)
    hint.draw(at: NSPoint(x: rect.midX - hint.size().width / 2.0, y: 34))

    NSGraphicsContext.restoreGraphicsState()

    guard let png = rep.representation(using: .png, properties: [:]) else {
        fputs("generate-dmg-bg: failed to encode PNG\n", stderr)
        exit(1)
    }
    try! png.write(to: URL(fileURLWithPath: filePath))
}

try! FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
render(scale: 1.0, to: "\(outDir)/bg@1x.png")
render(scale: 2.0, to: "\(outDir)/bg@2x.png")
