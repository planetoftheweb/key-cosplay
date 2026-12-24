// Draw the Finder icon locally using the same paths at every size.
import AppKit

func drawIcon(pixels: Int) throws -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(pixels) / 128, y: CGFloat(pixels) / 128)

    func shape(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    let navy = NSColor(srgbRed: 0.08, green: 0.14, blue: 0.30, alpha: 1)
    let blue = NSColor(srgbRed: 0.18, green: 0.34, blue: 0.62, alpha: 1)
    let mint = NSColor(srgbRed: 0.35, green: 0.96, blue: 0.81, alpha: 1)
    NSGradient(starting: navy, ending: blue)!.draw(in: shape(10, 10, 108, 108, 25), angle: 70)
    NSColor.white.setFill()
    shape(32, 25, 64, 74, 9).fill()
    navy.setFill()
    shape(45, 87, 38, 16, 6).fill()
    mint.setFill()
    shape(48, 90, 32, 14, 4).fill()
    navy.setFill()
    shape(42, 72, 44, 5, 2.5).fill()
    shape(42, 60, 32, 5, 2.5).fill()
    shape(42, 48, 18, 5, 2.5).fill()
    let teal = NSColor(srgbRed: 0.0, green: 0.57, blue: 0.53, alpha: 1)
    teal.setFill()
    shape(66, 41, 4, 16, 1.5).fill()
    return bitmap.representation(using: .png, properties: [:])!
}

// ICNS stores each PNG as a tagged block with a big-endian length.
func block(_ tag: String, _ payload: Data) -> Data {
    let length = UInt32(payload.count + 8).bigEndian
    return Data(tag.utf8) + withUnsafeBytes(of: length) { Data($0) } + payload
}

var entries = Data()
for (tag, size) in [("icp4", 16), ("icp5", 32), ("ic07", 128), ("ic08", 256), ("ic09", 512),
                    ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512), ("ic10", 1024)] {
    entries += try block(tag, drawIcon(pixels: size))
}
let icon = block("icns", entries)
guard NSImage(data: icon)?.isValid == true else { fatalError("Invalid app icon") }
try icon.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
