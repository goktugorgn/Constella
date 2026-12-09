import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum RenderError: Error {
    case invalidArguments, cannotRender, cannotCreateIcon, cannotResizeIcon, cannotWriteIcon
}

guard CommandLine.arguments.count == 3 else { throw RenderError.invalidArguments }
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let target = URL(fileURLWithPath: CommandLine.arguments[2])
let pointSizes = [16, 32, 128, 256, 512]
let scales = [1, 2]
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
guard let raster = canvas.cgImage else { throw RenderError.cannotRender }

guard let destination = CGImageDestinationCreateWithURL(
    target as CFURL, UTType.icns.identifier as CFString, pointSizes.count * scales.count, nil
) else { throw RenderError.cannotCreateIcon }

let colorSpace = raster.colorSpace ?? CGColorSpaceCreateDeviceRGB()
for points in pointSizes {
    for scale in scales {
        let pixels = points * scale
        guard let bitmap = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: colorSpace,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw RenderError.cannotResizeIcon
        }
        bitmap.interpolationQuality = .high
        bitmap.draw(raster, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        guard let image = bitmap.makeImage() else { throw RenderError.cannotResizeIcon }

        // The DPI distinguishes the 1x and 2x variants when they share a pixel size.
        let dpi = 72 * scale
        let properties = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
    }
}

guard CGImageDestinationFinalize(destination) else { throw RenderError.cannotWriteIcon }
