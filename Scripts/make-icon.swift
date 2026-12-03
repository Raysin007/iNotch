// Cuts the app icon out of a 1024 x 1024 design exported on a white
// background, and draws it again on transparency with a soft shadow.
// Run through Scripts/make-icon.sh, not on its own.
//
// It assumes Apple's macOS icon grid: an 824 x 824 body at (100, 100) with
// corners of about 185 px (Apple's Human Interface Guidelines, App icons:
// https://developer.apple.com/design/human-interface-guidelines/app-icons).
// The design is clipped a pixel inside that outline, so no white edge
// pixels from the old background survive.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3, let source = NSImage(contentsOfFile: arguments[1]) else {
    FileHandle.standardError.write("usage: make-icon.swift <design.png> <out.png>\n".data(using: .utf8)!)
    exit(1)
}

let canvas = 1024
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let radius: CGFloat = 184
let inset: CGFloat = 1.5

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: canvas, pixelsHigh: canvas,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.clear.set()
NSRect(x: 0, y: 0, width: canvas, height: canvas).fill()

let outline = NSBezierPath(roundedRect: body.insetBy(dx: inset, dy: inset), xRadius: radius - inset, yRadius: radius - inset)

// The shadow: a filled copy of the outline, drawn with a blur below it.
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.set()
NSColor.black.setFill()
outline.fill()
NSGraphicsContext.restoreGraphicsState()

// The design itself, clipped to the outline.
NSGraphicsContext.saveGraphicsState()
outline.addClip()
source.draw(in: NSRect(x: 0, y: 0, width: canvas, height: canvas))
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: arguments[2]))
