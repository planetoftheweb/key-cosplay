// Editable source for Jade 09b. Render to build/ for review without changing the master.
// From the project root, run swift Scripts/draw-jade.swift.
import AppKit

typealias Hex = UInt32
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ value: Hex, _ alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat(value >> $0 & 255) / 255 }
    return CGColor(colorSpace: rgb, components: channels + [alpha])!
}
func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
}
func disk(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: x-radius, y: y-radius, width: radius*2, height: radius*2), transform: nil)
}
func p(_ d: String) -> CGPath {
    let result = CGMutablePath()
    var parts = d.split(whereSeparator: { $0.isWhitespace }).makeIterator()
    func pt() -> CGPoint { CGPoint(x: Double(parts.next()!)!, y: Double(parts.next()!)!) }
    while let cmd = parts.next() {
        switch cmd {
        case "M": result.move(to: pt())
        case "L": result.addLine(to: pt())
        case "Q":
            let a = pt()
            result.addQuadCurve(to: pt(), control: a)
        case "C":
            let a = pt(), b = pt()
            result.addCurve(to: pt(), control1: a, control2: b)
        case "Z": result.closeSubpath()
        default: fatalError("Bad vector command: \(cmd)")
        }
    }
    return result
}

let tile = box(80, 80, 864, 864, 192)
struct Plate {
    let c: CGContext
    let ink: Hex = 0x081F27
    let cream: Hex = 0xFFF2C7
    let brass: [Hex] = [0xFFF9DB,0xFFD883,0xC28135,0x743D26,0xFDCA73]
    let jade: [Hex] = [0xA9FADA,0x4AC99E,0x197565,0x0F4545,0x0C2A33]
    func saved(_ draw: () -> Void) {
        c.saveGState()
        draw()
        c.restoreGState()
    }
    func clip(_ path: CGPath, _ draw: () -> Void) {
        saved { c.addPath(path); c.clip(); draw() }
    }
    func fill(_ path: CGPath, _ hex: Hex, _ alpha: CGFloat = 1) {
        c.addPath(path)
        c.setFillColor(color(hex, alpha))
        c.fillPath()
    }
    func line(_ path: CGPath, _ width: CGFloat, _ hex: Hex, _ alpha: CGFloat = 1) {
        c.setLineWidth(width)
        c.addPath(path)
        c.setStrokeColor(color(hex, alpha))
        c.strokePath()
    }
    func grade(_ path: CGPath, _ values: [Hex], _ dx: CGFloat = 0, _ dy: CGFloat = 1) {
        let bounds = path.boundingBoxOfPath
        let gx = bounds.width * dx * 0.5, gy = bounds.height * dy * 0.5
        let gradient = CGGradient(colorsSpace: rgb, colors: values.map { color($0) } as CFArray, locations: nil)!
        clip(path) {
            c.drawLinearGradient(gradient, start: CGPoint(x: bounds.midX-gx, y: bounds.midY-gy),
                                 end: CGPoint(x: bounds.midX+gx, y: bounds.midY+gy),
                                 options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
        }
    }
    func glow(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ tint: Hex, _ alpha: CGFloat = 1) {
        let origin = CGPoint(x: x, y: y)
        let gradient = CGGradient(colorsSpace: rgb, colors: [color(tint, alpha), color(tint, 0)] as CFArray, locations: nil)!
        c.drawRadialGradient(gradient, startCenter: origin, startRadius: 0, endCenter: origin, endRadius: radius, options: [])
    }
    func pair(_ draw: () -> Void) {
        draw()
        saved { c.translateBy(x: 1024, y: 0); c.scaleBy(x: -1, y: 1); draw() }
    }
    func rivet(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
        fill(disk(x,y,radius+2), ink)
        grade(disk(x,y,radius),brass,0.35,1)
        fill(disk(x,y,radius*0.40),0x532F16,0.84)
        fill(disk(x-radius*0.28,y-radius*0.40,radius*0.24),cream)
    }

    func grille(_ accents: [Hex], frame: [Hex], cap: [Hex]) {
        let mount = box(-198,-98,396,196,33)
        line(mount,20,ink)
        grade(mount,frame,0.36,1)
        line(box(-188,-87,376,174,24),3,cream,0.5)
        fill(box(-185,-84,370,168,22),0x051722)
        func key(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ special: Bool = false) {
            let paint = special ? accents : cap
            fill(box(x,y+8,w,36,7),paint.last!)
            grade(box(x,y,w,33,6),paint,0.32,1.5)
            line(box(x+2,y+2,w-4,28,5),2,0xFFFDE4,0.48)
        }
        for i in 0..<7 { key(-172+50*CGFloat(i),-73,44,i==0) }
        key(-172,-22,69)
        for i in 0..<4 { key(-97+50*CGFloat(i),-22,44) }
        key(103,-22,69)
        key(-172,29,44)
        key(-122,29,44)
        key(-72,29,194,true)
        key(128,29,44)
        line(p("M -16 41 L -16 49 L 66 49 L 66 41"),3,ink,0.35)
    }

    func backdrop() {
        grade(tile,[0x0A504B,0x33957F,0x8BD8B5,0x2C8377,0x144251],0.18,1)
        glow(512,275,583,0xFFFFBA,0.75)
        grade(disk(512,503,366),[0xFFFFC9,0xFFDA85,0xD47246],0.16,1)
        line(disk(512,503,380),4,cream,0.65)
        for i in 0..<5 {
            saved {
                c.translateBy(x:0,y:CGFloat(i)*27)
                fill(p("M 41 498 Q 175 469 339 501 Q 452 521 645 487 Q 799 465 998 493 L 998 503 Q 805 474 663 501 Q 431 528 308 501 Q 181 479 40 508 Z"),0xFFF9BA,0.24)
            }
        }
        pair {
            for i in 0..<3 {
                saved {
                    c.translateBy(x:CGFloat(i)*59,y:CGFloat(i%2)*(-25))
                    line(p("M 74 851 Q 147 761 228 855 M 84 856 Q 148 782 218 861 M 94 861 Q 148 804 208 866"),4,cream,0.18)
                }
            }
        }

    }

    func guardian() {
        c.setShadow(offset:CGSize(width:0,height:-17),blur:22,color:color(ink,0.54))
        c.beginTransparencyLayer(auxiliaryInfo:nil)
        // Three overlapping lacquered neck lames with gold lacing.
        pair {
            for i in 0..<3 {
                saved {
                    c.translateBy(x:-CGFloat(i)*20,y:CGFloat(i)*91)
                    let plate=p("M 245 410 Q 244 477 186 515 Q 165 529 180 549 Q 216 618 323 645 Q 339 649 354 641 L 413 610 L 353 457 Z")
                    grade(plate,[0x237C6A,0x0D3639,0x10272C],-0.4,1)
                    line(plate,15,ink)
                    grade(p("M 183 533 Q 222 508 251 455 L 334 483 Q 306 542 289 592 Q 231 576 183 533 Z"),jade,0.45,0.9)
                    fill(p("M 184 539 Q 230 575 297 601 L 322 637 Q 225 600 184 539 Z"),0x196255)
                    line(p("M 184 539 Q 228 580 292 599"),8,0xFFD57F)
                    line(p("M 185 548 Q 221 582 273 601"),3,cream)
                    for j in 0..<3 {
                        saved {
                            c.translateBy(x:230+CGFloat(j)*23,y:530+CGFloat(j)*12)
                            c.rotate(by:0.52)
                            fill(box(-6,-16,13,31,6),ink)
                            grade(box(-4,-13,9,26,4),brass,1,0.4)
                        }
                    }
                    rivet(206,533,8)
                }
            }
        }

        // Low rounded lacquer bowl with flush segmented ribs.
        let bowl=p("M 222 385 C 243 233 354 145 512 145 C 670 145 781 233 802 385 Q 512 525 222 385 Z")
        grade(bowl,[0xBFFFF0,0x32866D,0x0E4947,0x072830],0.22,1)
        clip(bowl) {
            pair {
                grade(p("M 222 425 Q 241 238 438 155 Q 327 249 310 407 Z"),jade,0.78,0.4)
                grade(p("M 310 442 Q 333 228 469 152 Q 394 249 408 425 Z"),jade,0.75,0.7)
                grade(p("M 400 429 Q 400 245 486 147 L 509 142 L 503 411 Z"),jade,0.7,0.32)
                for arc in ["M 289 417 Q 321 228 455 142","M 389 406 Q 392 236 488 145"] {
                    line(p(arc),15,ink)
                    line(p(arc),6,0xE9BF69)
                }
                line(p("M 244 338 Q 277 214 421 166"),5,0xDAFBD4)
                line(p("M 432 221 Q 458 166 491 150"),3,cream,0.9)
            }
            let ridge=p("M 460 299 Q 472 184 495 146 L 529 146 Q 552 184 564 299 Z")
            grade(ridge,[0x2D7568,0x8CEAAB,0x21594E,0x0E4544],0.96,0.15)
            line(ridge,7,ink)
            line(p("M 512 146 L 512 254"),6,0xF7DB84)
        }
        line(bowl,16,ink)
        // Curved jade brow and a continuous luminous lens.
        let face=p("""
            M 241 437 Q 512 325 783 437 L 763 590 L 723 746 L 616 853
            Q 512 910 408 853 L 301 746 L 261 590 Z
            """)
        grade(face,[0x123E38,0x09272F,0x0E494A,0x08222A],0.2,1)
        line(face,19,ink)
        let glass=p("M 273 463 Q 512 353 751 463 L 714 559 Q 512 620 310 559 Z")
        grade(glass,[0x062328,0x0C3944,0x096C6A,0x09212D])
        line(glass,15,ink)
        clip(glass) {
            fill(p("M 272 475 Q 493 349 733 471 L 670 479 Q 524 428 323 525 Z"),0x7DE2C5,0.25)
            fill(p("M 352 565 L 434 377 L 523 394 L 434 578 Z M 457 603 L 562 379 L 584 393 L 489 602 Z"),0xB6FFF4,0.12)
            glow(512,510,224,0x12F8C6,0.45)
        }
        let light=p("M 295 503 Q 512 424 729 503 L 697 531 Q 512 482 327 531 Z")
        saved {
            c.setShadow(offset:.zero,blur:34,color:color(0x28FFCC))
            grade(light,[0x50FBEF,0xFFFFFF,0x4DFFE4],1,0)
            line(light,7,0x45FFD3)
        }
        glow(515,494,72,0xBEFFF3,0.68)
        // A gold sash follows the dome and rolls over both temples.
        let edge=p("""
            M 201 410 Q 202 389 222 353 C 348 241 676 241 802 353
            Q 824 384 823 410 C 822 454 780 479 739 479
            Q 512 384 285 479 C 244 479 202 454 201 410 Z
            """)
        grade(edge,[0x9DE7BB,0x46926C,0x195C50,0x102E35],0.06,1)
        line(edge,16,ink)
        let band=p("""
            M 213 366 C 304 241 720 241 811 366
            Q 823 385 815 413 C 697 334 327 334 209 413
            Q 201 385 213 366 Z
            """)
        line(band,13,ink)
        grade(band,[0xB7672D,0xFFDEA0,0xFFF8C9,0xDF9C44,0xF8CE7A,0x9F5929],0.95,0.22)
        clip(band) {
            fill(p("M 194 392 C 322 291 698 291 830 392 L 828 444 L 192 444 Z"),0x994712,0.46)
            line(p("M 205 392 C 321 282 703 282 819 392"),4,0xFFE9AD)
            line(p("M 203 416 C 305 326 719 326 821 416"),10,0xF6BF60)
            line(p("M 218 373 C 319 256 705 256 806 373"),7,0xFFF8D0)
        }
        line(p("M 223 426 C 351 344 673 344 801 426"),7,0xA0D99E)
        line(p("M 248 442 Q 512 335 776 442"),6,0x185548)
        pair {
            rivet(282,347,13)
            rivet(316,335,9)
            line(p("M 268 437 Q 336 406 393 401"),5,0x4DAD87)
        }
        // The rounded bezel sits on the band, entirely inside the silhouette.
        c.saveGState()
        c.translateBy(x:512,y:326)
        c.scaleBy(x:0.85,y:0.85)
        c.translateBy(x:-512,y:-314)
        let bezel=disk(512,314,104)
        line(bezel,23,ink)
        grade(bezel,[0xFFEDAB,0xFFFAD5,0xDC9036,0x814B26,0xE6AE53],0.45,1)
        line(disk(512,314,94),3,cream,0.74)
        grade(disk(512,314,85),[0x8F4D1E,0xC18840,0xFFE799],0.17,1)
        line(disk(512,314,83),5,ink)
        let jewel=disk(512,314,68)
        grade(jewel,[0x93FFCA,0x07A676,0x006658,0x023D41],0.27,1)
        line(jewel,9,ink)
        clip(jewel) {
            glow(517,377,72,0x34F59D,0.89)
            fill(p("M 437 340 Q 498 280 583 286 L 530 209 L 450 245 Z"),0xB6FFE3,0.28)
            line(p("M 461 299 Q 473 266 505 262"),7,cream,0.88)
            line(p("M 538 365 Q 557 357 566 337"),4,0x5DFFD2)
        }
        // Gold plum blossom inlaid in the jade.
        for i in 0..<5 {
            saved {
                c.translateBy(x:512,y:314)
                c.rotate(by:.pi*2*CGFloat(i)/5)
                let petal=p("M -5 -13 C -33 -37 -1 -56 0 -38 C 3 -55 32 -37 5 -13 Z")
                grade(petal,[cream,0xFFD16D],0.25,1)
            }
        }
        fill(disk(512,314,8),cream)
        c.restoreGState()
        // Upper-cheek arcs and stepped chin. The grille sits inside a separate bevel.
        pair {
            let cheek=p("M 259 463 L 287 472 L 318 539 Q 422 578 512 564 L 512 614 L 346 649 L 284 614 Z")
            grade(cheek,jade,-0.25,1)
            line(cheek,10,ink)
            grade(p("M 282 499 L 330 550 L 456 578 L 367 592 L 312 567 Z"),[0xA4EED4,0x408975,0x17534F],0.55,1)
            line(p("M 290 512 L 312 557 Q 364 583 438 588"),4,cream)
            fill(p("M 297 583 L 345 604 L 322 623 Z"),0x062A30)
            rivet(300,561,8)
            grade(p("M 281 596 L 341 632 L 359 761 L 437 824 L 512 860 L 414 844 L 308 739 Z"),jade,1,0.64)
            line(p("M 289 613 L 313 731 L 423 837"),7,0xE6B764)
            line(p("M 309 649 L 327 721"),6,ink)
            grade(p("M 369 790 L 512 808 L 512 859 L 439 831 Z"),jade,0.1,1)
        }
        line(p("M 417 846 Q 512 894 607 846"),7,0xFFDB7D)
        saved {
            c.translateBy(x:512,y:693)
            c.scaleBy(x:0.94,y:1)
            grille([0xA8FFCE,0x42E4AF,0x10735E],frame:brass,cap:[0xFFFBDA,0xFFE8AF,0xB37B38])
        }
        c.endTransparencyLayer()
        c.setShadow(offset:.zero,blur:0,color:nil)
        glow(325,451,94,0x84FFE7,0.18)
    }

}

func render(mascot: Bool) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
    c.translateBy(x: 0, y: 1024)
    c.scaleBy(x: 1,y: -1)
    c.setLineJoin(.round)
    let plate = Plate(c:c)
    if mascot {
        plate.guardian()
    } else {
        plate.clip(tile) {
            plate.backdrop()
            plate.guardian()
            plate.line(tile, 9, 0xFFFFFF,0.14)
            // A fine grain unifies the printed colors and breaks up long gradients.
            var seed = UInt32(13579)
            let grain = Data((0..<1048576).map { _ -> UInt8 in
                seed = seed &* 1664525 &+ 1013904223
                return UInt8(seed >> 24)
            })
            let texture = CGImage(width: 1024,height: 1024,bitsPerComponent: 8,bitsPerPixel: 8,
                                  bytesPerRow: 1024,space: CGColorSpaceCreateDeviceGray(),bitmapInfo: [],
                                  provider: CGDataProvider(data: grain as CFData)!, decode: nil,
                                  shouldInterpolate: false,intent: .defaultIntent)!
            c.setBlendMode(.softLight)
            c.setAlpha(0.075)
            c.draw(texture,in: CGRect(x: 0,y: 0,width: 1024,height: 1024))
        }
    }
    let data = bitmap.representation(using: .png,properties: [:])!
    try FileManager.default.createDirectory(atPath: "build", withIntermediateDirectories: true)
    try data.write(to: URL(fileURLWithPath: mascot ? "build/Samurai.png" : "build/Jade.png"), options: .atomic)
}

try render(mascot: CommandLine.arguments.contains("--mascot"))
