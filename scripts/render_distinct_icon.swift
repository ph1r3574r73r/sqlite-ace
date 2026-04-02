//
//  Renders distinct SQLite Ace branding from the Sequel Ace MIT-licensed source icon.
//  Input must be the raw Sequel Ace 1024px icon (e.g. from their AppIcon.appiconset on GitHub).
//
//  Build: swiftc -o /tmp/render_distinct_icon scripts/render_distinct_icon.swift -framework AppKit -framework CoreImage
//  Run:   /tmp/render_distinct_icon sequel_source.png /path/to/out1024.png
//
//  The shipped 1024px master lives at Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png — use `sips -z`
//  to derive other sizes. Do not feed that file back through this script (hue would double).
//

import AppKit
import CoreImage
import Foundation

func main() {
let canvas = CGSize(width: 1024, height: 1024)

guard CommandLine.arguments.count >= 3 else {
    fputs("usage: render_distinct_icon <input.png> <output1024.png>\n", stderr)
    exit(1)
}

let inputPath = CommandLine.arguments[1]
let outputPath = CommandLine.arguments[2]

guard let data = try? Data(contentsOf: URL(fileURLWithPath: inputPath)),
      let src = NSImage(data: data),
      let tiff = src.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let ciIn = CIImage(bitmapImageRep: bitmap)
else {
    fputs("Failed to load input image\n", stderr)
    exit(1)
}

let ctx = CIContext(options: nil)

// Fit source into canvas (slightly inset)
let iw = ciIn.extent.width
let ih = ciIn.extent.height
let scale = min(canvas.width / iw, canvas.height / ih) * 0.86
let scaled = ciIn.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
let ox = (canvas.width - scaled.extent.width) / 2 - scaled.extent.minX
let oy = (canvas.height - scaled.extent.height) / 2 - scaled.extent.minY
let centered = scaled.transformed(by: CGAffineTransform(translationX: ox, y: oy))

// Cool shift away from Sequel’s warm reds/oranges (~150° hue in radians ≈ 2.6; use ~0.45π)
let shifted = centered.applyingFilter("CIHueAdjust", parameters: [kCIInputAngleKey: Float.pi * 0.45])
let tuned = shifted.applyingFilter(
    "CIColorControls",
    parameters: [
        kCIInputSaturationKey: 1.1,
        kCIInputBrightnessKey: 0.03,
        kCIInputContrastKey: 1.06,
    ]
)

// Light teal wash (source-over) to unify branding
let wash = CIFilter(name: "CIConstantColorGenerator", parameters: [
    kCIInputColorKey: CIColor(red: 0.45, green: 0.82, blue: 0.88, alpha: 0.18),
])!.outputImage!.cropped(to: CGRect(origin: .zero, size: canvas))

let withWash = tuned.applyingFilter(
    "CISourceOverCompositing",
    parameters: [
        kCIInputBackgroundImageKey: tuned,
        kCIInputImageKey: wash,
    ]
)

guard let cg = ctx.createCGImage(withWash, from: CGRect(origin: .zero, size: canvas)) else {
    fputs("CI render failed\n", stderr)
    exit(1)
}

let intermediate = NSImage(cgImage: cg, size: canvas)

let rect = CGRect(origin: .zero, size: canvas)
guard let bitmapRep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(canvas.width),
    pixelsHigh: Int(canvas.height),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Bitmap rep failed\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmapRep)
NSGraphicsContext.current?.imageInterpolation = .high
intermediate.draw(in: rect, from: rect, operation: .copy, fraction: 1)

let inset: CGFloat = 20
let round = min(canvas.width, canvas.height) * 0.2237
let rim = NSBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), xRadius: round, yRadius: round)
rim.lineWidth = 9
NSColor(calibratedRed: 0.12, green: 0.68, blue: 0.78, alpha: 0.92).setStroke()
rim.stroke()

let badgeText = "SQLite" as NSString
let font = NSFont.systemFont(ofSize: 54, weight: .heavy)
let attrs: [NSAttributedString.Key: Any] = [
    .font: font,
    .foregroundColor: NSColor.white,
]
let textSize = badgeText.size(withAttributes: attrs)
let padX: CGFloat = 26
let padY: CGFloat = 13
let badgeW = textSize.width + padX * 2
let badgeH = textSize.height + padY * 2
let badgeRect = CGRect(
    x: (canvas.width - badgeW) / 2,
    y: 52,
    width: badgeW,
    height: badgeH
)
let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: badgeH / 2, yRadius: badgeH / 2)
NSColor(calibratedRed: 0.07, green: 0.48, blue: 0.55, alpha: 1).setFill()
badgePath.fill()
NSColor(calibratedWhite: 1, alpha: 0.35).setStroke()
badgePath.lineWidth = 1.5
badgePath.stroke()
badgeText.draw(
    at: CGPoint(x: badgeRect.midX - textSize.width / 2, y: badgeRect.midY - textSize.height / 2 + 1),
    withAttributes: attrs
)
NSGraphicsContext.restoreGraphicsState()

guard let pngData = bitmapRep.representation(using: .png, properties: [:]) else {
    fputs("Encode PNG failed\n", stderr)
    exit(1)
}

do {
    try pngData.write(to: URL(fileURLWithPath: outputPath))
    print("Wrote \(outputPath)")
} catch {
    fputs("\(error)\n", stderr)
    exit(1)
}
}

main()
