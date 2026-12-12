// App icon master exported from the Dusk SVG used by the website.
// The master already includes a transparent border. Allow for the Dock's optical inset.
import AppKit

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <output.png>\n".utf8))
    exit(2)
}
let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Dusk.png")
let master = try Data(contentsOf: source)
guard let image = NSBitmapImageRep(data: master), image.pixelsWide == 1024, image.pixelsHigh == 1024,
      let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fatalError("Expected a 1024 × 1024 icon master")
}
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high
image.draw(in: NSRect(x: 66, y: 66, width: 892, height: 892))
NSGraphicsContext.restoreGraphicsState()
guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("PNG export failed") }
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
