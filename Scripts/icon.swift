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

// ICNS stores each PNG as a tagged block with a big-endian length.
func block(_ tag: String, _ payload: Data) -> Data {
    let length = UInt32(payload.count + 8).bigEndian
    return Data(tag.utf8) + withUnsafeBytes(of: length) { Data($0) } + payload
}

var entries = Data()
for (tag, size) in [("icp4", 16), ("icp5", 32), ("ic07", 128), ("ic08", 256), ("ic09", 512),
                    ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512), ("ic10", 1024)] {
    entries += block(tag, scaledIcon(pixels: size))
}
let icon = block("icns", entries)
guard NSImage(data: icon)?.isValid == true else { fatalError("Invalid app icon") }
try icon.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
