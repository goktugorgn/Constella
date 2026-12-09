import AppKit
import Foundation

enum RenderError: Error { case invalidArguments, cannotRender }

guard CommandLine.arguments.count == 3 else { throw RenderError.invalidArguments }
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let target = URL(fileURLWithPath: CommandLine.arguments[2])
let size = 1024
guard let image = NSImage(contentsOf: source),
      let canvas = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
          bytesPerRow: 0, bitsPerPixel: 0
      ),
      let context = NSGraphicsContext(bitmapImageRep: canvas) else {
    throw RenderError.cannotRender
}
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
NSGraphicsContext.restoreGraphicsState()
guard let png = canvas.representation(using: .png, properties: [:]) else {
    throw RenderError.cannotRender
}
try png.write(to: target)
