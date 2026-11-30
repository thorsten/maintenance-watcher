// Renders media/app-icon.svg into the PNG sizes of the app icon set.
// Usage: swift scripts/render-app-icon.swift   (run from the repository root, on macOS)
import AppKit

let source = URL(fileURLWithPath: "media/app-icon.svg")
let target = URL(fileURLWithPath: "App/Resources/Assets.xcassets/AppIcon.appiconset")
guard let image = NSImage(contentsOf: source) else {
    FileHandle.standardError.write(Data("Cannot read \(source.path)\n".utf8))
    exit(1)
}

for pixels in [16, 32, 64, 128, 256, 512, 1024] {
    guard
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ),
        let context = NSGraphicsContext(bitmapImageRep: bitmap)
    else { exit(1) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
    try png.write(to: target.appendingPathComponent("icon-\(pixels).png"))
}
print("Rendered the app icon into \(target.path)")
