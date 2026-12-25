// Package the approved Jade artwork at all Finder and Retina resolutions.
import AppKit
import ImageIO

let master = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
guard let source = CGImageSourceCreateWithData(master as CFData, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
      image.width == 1024, image.height == 1024 else {
    fatalError("Expected a 1024 × 1024 Jade icon")
}

func scaledIcon(pixels: Int) -> Data {
    if pixels == 1024 { return master }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: pixels
    ]
    guard let scaled = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
          scaled.width == pixels, scaled.height == pixels,
          let data = NSBitmapImageRep(cgImage: scaled).representation(using: .png, properties: [:]) else {
        fatalError("Could not generate Jade at \(pixels) px")
    }
    return data
}

// Let macOS choose the ICNS encoding for each scale, including legacy small icons.
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let folder = output.deletingLastPathComponent()
let input = folder.appendingPathComponent("Jade.iconset")
let check = folder.appendingPathComponent("Decoded.iconset")
try FileManager.default.createDirectory(at: input, withIntermediateDirectories: false)

func convert(_ format: String, from: URL, to: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", format, "-o", to.path, from.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { fatalError("iconutil failed: \(format)") }
}

var sizes = [String: Int]()
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        let name = "icon_\(points)x\(points)\(suffix).png"
        sizes[name] = points * scale
        try scaledIcon(pixels: points * scale).write(to: input.appendingPathComponent(name))
    }
}
try convert("icns", from: input, to: output)
try convert("iconset", from: output, to: check)

// A valid container can still decode to garbled artwork at just one size.
func pixels(_ url: URL, size: Int) -> [UInt8] {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          image.width == size, image.height == size,
          let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                  bytesPerRow: 4 * size, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fatalError("Missing or invalid icon: \(url.lastPathComponent)")
    }
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
                                     count: size * size * 4))
}
for (name, size) in sizes {
    let original = pixels(input.appendingPathComponent(name), size: size)
    let decoded = pixels(check.appendingPathComponent(name), size: size)
    // iconutil decodes the two legacy ARGB sizes with straight RGB at
    // translucent edges. Require exact alpha and check both RGB conventions.
    let legacy = name == "icon_16x16.png" || name == "icon_32x32.png"
    for i in stride(from: 0, to: original.count, by: 4) {
        let alpha = Int(original[i + 3])
        guard alpha == Int(decoded[i + 3]) else { fatalError("Icon alpha mismatch: \(name)") }
        for j in i..<(i + 3) {
            let value = Int(original[j])
            let actual = Int(decoded[j])
            if value == actual { continue }
            guard legacy, alpha > 0, alpha < 255,
                  abs(actual - min(alpha, (value * 255 + alpha / 2) / alpha)) <= 1 else {
                fatalError("Icon color mismatch: \(name)")
            }
        }
    }
}
print("Verified all \(sizes.count) Jade icon representations")
