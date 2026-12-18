import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: make_icon.swift <output_png_path>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let size = CGSize(width: 1024, height: 1024)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size.width),
    pixelsHigh: Int(size.height),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { exit(1) }
NSGraphicsContext.current = nsCtx
let ctx = nsCtx.cgContext

// macOS Big Sur+ squircle canvas inset
let rect = CGRect(x: 96, y: 96, width: 832, height: 832)
let bgPath = CGPath(roundedRect: rect, cornerWidth: 188, cornerHeight: 188, transform: nil)

ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()

let cs = CGColorSpaceCreateDeviceRGB()
let bgColors = [
    CGColor(colorSpace: cs, components: [0.11, 0.13, 0.18, 1.0])!,
    CGColor(colorSpace: cs, components: [0.06, 0.07, 0.11, 1.0])!
] as CFArray
if let grad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0, 1]) {
    ctx.drawLinearGradient(grad, start: CGPoint(x: 512, y: 928), end: CGPoint(x: 512, y: 96), options: [])
}
ctx.restoreGState()

// Subtle inner specular border
ctx.saveGState()
ctx.addPath(bgPath)
ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1, 1, 1, 0.16])!)
ctx.setLineWidth(6)
ctx.strokePath()
ctx.restoreGState()

let center = CGPoint(x: 512, y: 512)

func drawRing(radius: CGFloat, lineWidth: CGFloat, fraction: CGFloat, color: [CGFloat]) {
    // Track
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1, 1, 1, 0.10])!)
    ctx.setLineWidth(lineWidth)
    ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()
    ctx.restoreGState()

    // Progress arc (clockwise from top)
    let start = CGFloat.pi / 2
    let end = start - (.pi * 2 * fraction)
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: color)!)
    ctx.setLineWidth(lineWidth)
    ctx.setLineCap(.round)
    ctx.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: true)
    ctx.strokePath()
    ctx.restoreGState()
}

// Concentric triple rings echoing Apple Activity / Batteries gauges
drawRing(radius: 266, lineWidth: 56, fraction: 0.80, color: [0.16, 0.78, 0.98, 1.0])
drawRing(radius: 190, lineWidth: 50, fraction: 0.68, color: [0.58, 0.52, 1.0, 1.0])
drawRing(radius: 120, lineWidth: 44, fraction: 0.90, color: [0.20, 0.86, 0.56, 1.0])

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: outputPath))
