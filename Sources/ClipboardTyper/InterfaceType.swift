import SwiftUI
import CoreText

/// Read the bundled faces directly so nothing is installed or registered system-wide.
struct InterfaceType {
    private let displayFace: CGFont?
    private let bodyFace: CGFont?
    private let codeFace: CGFont?

    init(directory: URL?) {
        func read(_ name: String) -> CGFont? {
            guard let url = directory?.appendingPathComponent(name),
                  let data = CGDataProvider(url: url as CFURL) else { return nil }
            return CGFont(data)
        }
        displayFace = read("HubotSans-Variable.woff2")
        bodyFace = read("MonaSans-Variable.ttf")
        codeFace = read("SourceCodePro-Medium.ttf")
    }

    static let bundled = InterfaceType(directory: Bundle.main.resourceURL?.appendingPathComponent("Fonts"))
    var ready: Bool { displayFace != nil && bodyFace != nil && codeFace != nil }

    private func make(_ face: CGFont?, _ size: CGFloat, _ weight: Int, _ width: Int = 100) -> Font {
        guard let face else { return .system(size: size, weight: weight >= 650 ? .bold : .medium) }
        let font = CTFontCreateWithGraphicsFont(face, size, nil, nil)
        let axes: [NSNumber: NSNumber] = [0x77676874: NSNumber(value: weight), 0x77647468: NSNumber(value: width)]
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontVariationAttribute: axes] as CFDictionary)
        return Font(CTFontCreateCopyWithAttributes(font, size, nil, descriptor))
    }

    func display(_ size: CGFloat, weight: Int = 740) -> Font { make(displayFace, size, weight, 106) }
    func body(_ size: CGFloat, weight: Int = 500) -> Font { make(bodyFace, size, weight) }
    func mono(_ size: CGFloat) -> Font {
        guard let codeFace else { return .system(size: size, design: .monospaced) }
        return Font(CTFontCreateWithGraphicsFont(codeFace, size, nil, nil))
    }
}
