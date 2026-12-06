import AppKit

enum KanshanWorkCostume: String {
    case hoodie, scarf, pajamas, raincoat, christmas, halloween
    case newYear = "new-year"
    case midAutumn = "mid-autumn"

    var coversTorso: Bool {
        self != .scarf && !isCape
    }

    var isCape: Bool { self == .halloween || self == .midAutumn }

    private var colors: (light: UInt32, dark: UInt32, edge: UInt32) {
        switch self {
        case .hoodie: (0xa0aa83, 0x5c6749, 0x879376)
        case .scarf: (0xffdc7e, 0xc78d2e, 0xf4be59)
        case .pajamas: (0xa7bde1, 0x607496, 0xffe8c5)
        case .raincoat: (0xffd165, 0xbd8123, 0xf8bf47)
        case .christmas: (0xc05c49, 0x7b2828, 0xab4a3e)
        case .halloween: (0x59405e, 0x312233, 0xe6a040)
        case .newYear: (0xcb5740, 0x872e27, 0xf5c775)
        case .midAutumn: (0xbfb2d4, 0x827194, 0xe4d2e7)
        }
    }

    // Material swatches exclude collars, fasteners, and paws in the wardrobe illustrations.
    private var swatch: NSRect {
        switch self {
        case .hoodie: .init(x: 148, y: 188, width: 29, height: 23)
        case .scarf: .init(x: 144, y: 151, width: 42, height: 22)
        case .pajamas: .init(x: 141, y: 182, width: 39, height: 51)
        case .raincoat: .init(x: 140, y: 202, width: 37, height: 43)
        case .christmas: .init(x: 150, y: 238, width: 29, height: 13)
        case .halloween: .init(x: 138, y: 199, width: 28, height: 27)
        case .newYear: .init(x: 146, y: 186, width: 38, height: 58)
        case .midAutumn: .init(x: 170, y: 183, width: 19, height: 22)
        }
    }

    func artwork(using portrait: NSImage) -> NSImage {
        let image = NSImage(size: NSSize(width: 170, height: 176), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            switch self {
            case .scarf: drawScarf(portrait, in: context)
            case .halloween, .midAutumn: drawCape(portrait, in: context)
            case .raincoat:
                drawRainHood()
                drawCoat(portrait, in: context)
            default: drawCoat(portrait, in: context)
            }
            drawHat()
            return true
        }
        image.cacheMode = .always
        return image
    }

    func drawHoodLining() {
        guard self == .raincoat else { return }
        NSGradient(starting: Self.color(0x9a6223), ending: Self.color(0xf4c661))?
            .draw(in: Self.rainHoodOpening, angle: 90)
    }

    // The opening covers the base of the shared working arm. Its lower edge
    // remains just above the visible forearm throughout the typing and mouse poses.
    func drawCuff(at shoulder: NSPoint, left: Bool, in context: CGContext) {
        guard coversTorso else { return }
        context.saveGState()
        context.translateBy(x: shoulder.x, y: shoulder.y)
        context.scaleBy(x: left ? 1 : -1, y: 1)
        let lip = NSBezierPath()
        lip.move(to: NSPoint(x: -5.2, y: 3))
        lip.curve(to: NSPoint(x: 5.5, y: 1.4),
                  controlPoint1: NSPoint(x: -1.8, y: 5), controlPoint2: NSPoint(x: 2.7, y: 4.4))
        lip.line(to: NSPoint(x: 4.2, y: -2))
        lip.curve(to: NSPoint(x: -5.4, y: -1.6),
                  controlPoint1: NSPoint(x: 0.8, y: -3.6), controlPoint2: NSPoint(x: -2.8, y: -3.3))
        lip.close()
        shade(lip)
        let edge = NSBezierPath()
        edge.move(to: NSPoint(x: -5.2, y: -1.6))
        edge.curve(to: NSPoint(x: 4.2, y: -2),
                   controlPoint1: NSPoint(x: -2.8, y: -3.4), controlPoint2: NSPoint(x: 0.8, y: -3.6))
        Self.stroke(edge, colors.edge, width: 1.12)
        context.restoreGState()
    }

    private func drawCoat(_ portrait: NSImage, in context: CGContext) {
        let coat = NSBezierPath()
        coat.move(to: NSPoint(x: 59, y: 65))
        coat.curve(to: NSPoint(x: 55, y: 89),
                   controlPoint1: NSPoint(x: 56, y: 72), controlPoint2: NSPoint(x: 56, y: 82))
        coat.curve(to: NSPoint(x: 48, y: 93),
                   controlPoint1: NSPoint(x: 51, y: 89), controlPoint2: NSPoint(x: 48, y: 90))
        coat.curve(to: NSPoint(x: 67, y: 110),
                   controlPoint1: NSPoint(x: 49, y: 102), controlPoint2: NSPoint(x: 59, y: 108))
        coat.curve(to: NSPoint(x: 103, y: 110),
                   controlPoint1: NSPoint(x: 76, y: 105), controlPoint2: NSPoint(x: 94, y: 105))
        coat.curve(to: NSPoint(x: 122, y: 93),
                   controlPoint1: NSPoint(x: 111, y: 108), controlPoint2: NSPoint(x: 121, y: 102))
        coat.curve(to: NSPoint(x: 115, y: 89),
                   controlPoint1: NSPoint(x: 122, y: 90), controlPoint2: NSPoint(x: 119, y: 89))
        coat.curve(to: NSPoint(x: 111, y: 65),
                   controlPoint1: NSPoint(x: 114, y: 82), controlPoint2: NSPoint(x: 114, y: 72))
        coat.close()
        shade(coat)
        context.saveGState()
        coat.addClip()
        Self.mirrored(in: context) {
            drawSwatch(portrait, in: .init(x: 48, y: 65, width: 37, height: 45),
                       opacity: self == .newYear || self == .pajamas ? 0.76 : 0.35)
        }
        let light = NSGradient(starting: Self.color(colors.light, alpha: 0.25),
                               ending: Self.color(colors.dark, alpha: 0.22))
        light?.draw(in: coat, angle: -90)
        context.restoreGState()
        Self.stroke(coat, colors.dark, width: 0.55, alpha: 0.8)

        Self.mirrored(in: context) {
            let sleeveSeam = NSBezierPath()
            sleeveSeam.move(to: NSPoint(x: 64, y: 106))
            sleeveSeam.curve(to: NSPoint(x: 58, y: 92),
                            controlPoint1: NSPoint(x: 66, y: 103), controlPoint2: NSPoint(x: 61, y: 96))
            Self.stroke(sleeveSeam, colors.dark, width: 1.0, alpha: 0.7)
        }

        switch self {
        case .hoodie, .raincoat, .pajamas, .newYear:
            let collar = Self.curvedCollar()
            shade(collar)
            Self.stroke(collar, colors.edge, width: self == .pajamas || self == .newYear ? 1.2 : 0.92)
        case .christmas:
            let knitCollar = Self.curvedCollar()
            shade(knitCollar)
            context.saveGState()
            knitCollar.addClip()
            for x in stride(from: 51, through: 119, by: 3) {
                Self.line(from: NSPoint(x: x, y: 94), to: NSPoint(x: x, y: 122),
                          color: colors.dark, width: 0.7, alpha: 0.56)
            }
            context.restoreGState()
            Self.stroke(knitCollar, colors.dark, width: 0.65, alpha: 0.72)
        default: break
        }

        switch self {
        case .hoodie:
            drawHoodieDetails()
        case .newYear:
            drawPlacket(color: 0xeeb965, width: 1.15)
            for y in [91.0, 84.0, 77.0] {
                Self.mirrored(in: context) {
                    let frog = NSBezierPath()
                    frog.move(to: NSPoint(x: 85, y: y))
                    frog.curve(to: NSPoint(x: 77, y: y),
                               controlPoint1: NSPoint(x: 82, y: y + 1.8), controlPoint2: NSPoint(x: 78, y: y - 1.0))
                    Self.stroke(frog, 0x7f391d, width: 2.7)
                    Self.stroke(frog, 0xfbd181, width: 1.65)
                    Self.dot(x: 76, y: y, radius: 1.6, color: 0xf9c567)
                }
                Self.dot(x: 85, y: y, radius: 1.55, color: 0xffda92)
            }
        case .pajamas, .raincoat:
            drawPlacket(color: colors.edge, width: self == .pajamas ? 1.25 : 1.65)
            for y in [91.0, 84.0, 77.0] {
                Self.dot(x: 85, y: y - 0.45, radius: 2, color: colors.dark)
                Self.dot(x: 85, y: y, radius: 1.7, color: 0xffebc6)
            }
        case .christmas:
            drawKnitPattern(in: context)
        default: break
        }
    }

    private func drawHoodieDetails() {
        let pocket = NSBezierPath()
        pocket.move(to: NSPoint(x: 74, y: 85))
        pocket.line(to: NSPoint(x: 96, y: 85))
        pocket.line(to: NSPoint(x: 102, y: 74))
        pocket.curve(to: NSPoint(x: 68, y: 74),
                     controlPoint1: NSPoint(x: 96, y: 69), controlPoint2: NSPoint(x: 74, y: 69))
        pocket.close()
        shade(pocket)
        Self.stroke(pocket, colors.dark, width: 0.68)
        for x in [79.5, 90.5] {
            Self.line(from: NSPoint(x: x, y: 99), to: NSPoint(x: x, y: 89),
                      color: 0xecdfbf, width: 1.55)
            Self.dot(x: x, y: 89, radius: 1.4, color: 0xf4e6c8)
        }
    }

    private func drawPlacket(color: UInt32, width: CGFloat) {
        Self.line(from: NSPoint(x: 85, y: 97), to: NSPoint(x: 85, y: 65),
                  color: colors.dark, width: width + 1.8, alpha: 0.62)
        Self.line(from: NSPoint(x: 85, y: 97), to: NSPoint(x: 85, y: 65),
                  color: color, width: width)
    }

    private func drawKnitPattern(in context: CGContext) {
        let cream: UInt32 = 0xffe4bf
        Self.mirrored(in: context) {
            for x in stride(from: 61.0, through: 81.0, by: 5.0) {
                Self.dot(x: x, y: 94, radius: 0.9, color: cream)
                Self.line(from: NSPoint(x: x, y: 77), to: NSPoint(x: x + 2, y: 79),
                          color: cream, width: 1.05)
                Self.line(from: NSPoint(x: x + 2, y: 79), to: NSPoint(x: x + 4, y: 77),
                          color: cream, width: 1.05)
            }
            Self.dot(x: 69, y: 88, radius: 1.2, color: cream)
            Self.dot(x: 64, y: 84, radius: 0.85, color: cream)
        }
        for angle in [0.0, .pi / 3, .pi * 2 / 3] {
            let dx = 7.2 * cos(angle)
            let dy = 7.2 * sin(angle)
            Self.line(from: NSPoint(x: 85 - dx, y: 86 - dy), to: NSPoint(x: 85 + dx, y: 86 + dy),
                      color: cream, width: 1.15)
            for side in [-1.0, 1.0] {
                let branch = NSPoint(x: 85 + side * 0.73 * dx, y: 86 + side * 0.73 * dy)
                for fork in [-1.0, 1.0] {
                    let tip = NSPoint(x: 85 + side * dx - fork * 0.26 * dy,
                                      y: 86 + side * dy + fork * 0.26 * dx)
                    Self.line(from: branch, to: tip, color: cream, width: 0.88)
                }
            }
        }
    }

    private func drawScarf(_ portrait: NSImage, in context: CGContext) {
        let tail = NSBezierPath(roundedRect: .init(x: 98, y: 70, width: 12, height: 31),
                                xRadius: 3.5, yRadius: 3.5)
        shade(tail)
        context.saveGState()
        tail.addClip()
        drawSwatch(portrait, in: tail.bounds, opacity: 0.77)
        context.restoreGState()
        let wrap = NSBezierPath()
        wrap.move(to: NSPoint(x: 53, y: 112))
        wrap.curve(to: NSPoint(x: 117, y: 112),
                   controlPoint1: NSPoint(x: 66, y: 105), controlPoint2: NSPoint(x: 104, y: 105))
        wrap.curve(to: NSPoint(x: 118, y: 102),
                   controlPoint1: NSPoint(x: 120, y: 111), controlPoint2: NSPoint(x: 121, y: 105))
        wrap.curve(to: NSPoint(x: 52, y: 102),
                   controlPoint1: NSPoint(x: 104, y: 95), controlPoint2: NSPoint(x: 66, y: 95))
        wrap.curve(to: NSPoint(x: 53, y: 112),
                   controlPoint1: NSPoint(x: 49, y: 105), controlPoint2: NSPoint(x: 50, y: 111))
        wrap.close()
        shade(wrap)
        context.saveGState()
        wrap.addClip()
        drawSwatch(portrait, in: wrap.bounds, opacity: 0.8)
        context.restoreGState()
        Self.stroke(wrap, colors.dark, width: 0.65, alpha: 0.8)
    }

    private func drawCape(_ portrait: NSImage, in context: CGContext) {
        Self.mirrored(in: context) {
            let flap = NSBezierPath()
            flap.move(to: NSPoint(x: 85, y: 107))
            flap.curve(to: NSPoint(x: 54, y: 118),
                       controlPoint1: NSPoint(x: 77, y: 109), controlPoint2: NSPoint(x: 63, y: 114))
            flap.curve(to: NSPoint(x: 45, y: 95),
                       controlPoint1: NSPoint(x: 52, y: 109), controlPoint2: NSPoint(x: 48, y: 101))
            flap.curve(to: NSPoint(x: 62, y: 91),
                       controlPoint1: NSPoint(x: 46, y: 89), controlPoint2: NSPoint(x: 56, y: 87))
            flap.curve(to: NSPoint(x: 75, y: 88),
                       controlPoint1: NSPoint(x: 65, y: 86), controlPoint2: NSPoint(x: 71, y: 86))
            flap.curve(to: NSPoint(x: 85, y: 107),
                       controlPoint1: NSPoint(x: 80, y: 91), controlPoint2: NSPoint(x: 83, y: 99))
            flap.close()
            shade(flap)
            context.saveGState()
            flap.addClip()
            drawSwatch(portrait, in: flap.bounds, opacity: 0.25)
            context.restoreGState()
            Self.stroke(flap, colors.edge, width: self == .halloween ? 1.25 : 0.8)
            if self == .midAutumn {
                for spot in [NSPoint(x: 57, y: 98), NSPoint(x: 65, y: 104), NSPoint(x: 74, y: 96)] {
                    Self.dot(x: spot.x, y: spot.y, radius: 1.15, color: 0xf5dec8)
                }
            }
        }
        let collar = Self.curvedCollar()
        shade(collar)
        Self.stroke(collar, colors.edge, width: self == .halloween ? 1.05 : 0.78)
        if self == .halloween {
            let pumpkin = NSBezierPath(ovalIn: .init(x: 80, y: 94.5, width: 10, height: 8))
            NSGradient(starting: Self.color(0xc77434), ending: Self.color(0xfbb966))?.draw(in: pumpkin, angle: 90)
            for x in [83.5, 86.5] { Self.dot(x: x, y: 99.1, radius: 0.68, color: 0x794421) }
            Self.line(from: NSPoint(x: 84, y: 97), to: NSPoint(x: 86, y: 97), color: 0x794421, width: 0.75)
        } else {
            let moon = NSBezierPath()
            moon.move(to: NSPoint(x: 86, y: 105))
            moon.curve(to: NSPoint(x: 90, y: 96),
                       controlPoint1: NSPoint(x: 77, y: 106), controlPoint2: NSPoint(x: 78, y: 91))
            moon.curve(to: NSPoint(x: 86, y: 105),
                       controlPoint1: NSPoint(x: 84, y: 96), controlPoint2: NSPoint(x: 83, y: 102.5))
            moon.close()
            NSGradient(starting: Self.color(0xb58a53), ending: Self.color(0xffdfa1))?.draw(in: moon, angle: 90)
        }
    }

    private func drawRainHood() {
        // The opening fits around the full original face and closes into the coat collar.
        let hood = NSBezierPath()
        hood.move(to: NSPoint(x: 85, y: 166))
        hood.curve(to: NSPoint(x: 130, y: 127),
                   controlPoint1: NSPoint(x: 108, y: 166), controlPoint2: NSPoint(x: 130, y: 152))
        hood.curve(to: NSPoint(x: 113, y: 107),
                   controlPoint1: NSPoint(x: 130, y: 116), controlPoint2: NSPoint(x: 123, y: 109))
        hood.curve(to: NSPoint(x: 57, y: 107),
                   controlPoint1: NSPoint(x: 99, y: 104), controlPoint2: NSPoint(x: 71, y: 104))
        hood.curve(to: NSPoint(x: 40, y: 127),
                   controlPoint1: NSPoint(x: 47, y: 109), controlPoint2: NSPoint(x: 40, y: 116))
        hood.curve(to: NSPoint(x: 85, y: 166),
                   controlPoint1: NSPoint(x: 40, y: 152), controlPoint2: NSPoint(x: 62, y: 166))
        hood.close()

        hood.append(Self.rainHoodOpening)
        hood.windingRule = .evenOdd
        NSGradient(starting: Self.color(0xca8b28), ending: Self.color(0xffd970))?.draw(in: hood, angle: 80)
        Self.stroke(hood, 0xbc7f2c, width: 0.88, alpha: 0.8)
        Self.stroke(Self.rainHoodOpening, 0xffe59d, width: 1.15, alpha: 0.92)
    }

    private static let rainHoodOpening: NSBezierPath = {
        let opening = NSBezierPath()
        opening.move(to: NSPoint(x: 85, y: 148))
        opening.curve(to: NSPoint(x: 119, y: 128),
                      controlPoint1: NSPoint(x: 104, y: 148), controlPoint2: NSPoint(x: 119, y: 143))
        opening.curve(to: NSPoint(x: 108, y: 112),
                      controlPoint1: NSPoint(x: 119, y: 121), controlPoint2: NSPoint(x: 116, y: 116))
        opening.curve(to: NSPoint(x: 62, y: 112),
                      controlPoint1: NSPoint(x: 95, y: 105), controlPoint2: NSPoint(x: 75, y: 105))
        opening.curve(to: NSPoint(x: 51, y: 128),
                      controlPoint1: NSPoint(x: 54, y: 116), controlPoint2: NSPoint(x: 51, y: 121))
        opening.curve(to: NSPoint(x: 85, y: 148),
                      controlPoint1: NSPoint(x: 51, y: 143), controlPoint2: NSPoint(x: 66, y: 148))
        opening.close()
        return opening
    }()

    private func drawHat() {
        switch self {
        case .pajamas, .christmas: drawSoftHat()
        case .halloween: drawWitchHat()
        default: break
        }
    }

    private func drawSoftHat() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: 0, y: -4)
        defer { context.restoreGState() }
        let santa = self == .christmas
        let crown = NSBezierPath()
        crown.move(to: NSPoint(x: 43, y: 140))
        crown.curve(to: NSPoint(x: 78, y: 166),
                    controlPoint1: NSPoint(x: 45, y: 156), controlPoint2: NSPoint(x: 61, y: 169))
        crown.curve(to: NSPoint(x: 108, y: 152),
                    controlPoint1: NSPoint(x: 91, y: 165), controlPoint2: NSPoint(x: 104, y: 161))
        crown.curve(to: NSPoint(x: 57, y: 147),
                    controlPoint1: NSPoint(x: 94, y: 151), controlPoint2: NSPoint(x: 73, y: 148))
        crown.curve(to: NSPoint(x: 50, y: 140),
                    controlPoint1: NSPoint(x: 54, y: 148), controlPoint2: NSPoint(x: 53, y: 144))
        crown.close()
        NSGradient(starting: Self.color(santa ? 0x81232b : 0x536b94),
                   ending: Self.color(santa ? 0xd26153 : 0xa9c2e2))?.draw(in: crown, angle: 78)

        if !santa {
            for (x, y) in [(60.0, 154.0), (74, 159.5), (93, 157), (51, 147)] {
                Self.line(from: NSPoint(x: x - 1.5, y: y), to: NSPoint(x: x + 1.5, y: y),
                          color: 0xffeac3, width: 0.85)
                Self.line(from: NSPoint(x: x, y: y - 1.5), to: NSPoint(x: x, y: y + 1.5),
                          color: 0xffeac3, width: 0.85)
            }
        }

        let band = NSBezierPath()
        band.move(to: NSPoint(x: 54, y: 151))
        band.curve(to: NSPoint(x: 108, y: 157),
                   controlPoint1: NSPoint(x: 71, y: 155), controlPoint2: NSPoint(x: 92, y: 157))
        band.curve(to: NSPoint(x: 110, y: 150),
                   controlPoint1: NSPoint(x: 112, y: 157), controlPoint2: NSPoint(x: 114, y: 152))
        band.curve(to: NSPoint(x: 57, y: 144),
                   controlPoint1: NSPoint(x: 92, y: 150), controlPoint2: NSPoint(x: 72, y: 148))
        band.curve(to: NSPoint(x: 54, y: 151),
                   controlPoint1: NSPoint(x: 53, y: 143), controlPoint2: NSPoint(x: 50, y: 149))
        band.close()
        let pom = NSBezierPath(ovalIn: .init(x: 39, y: 135, width: 11.5, height: 11.2))
        let wool = NSGradient(starting: Self.color(0xc6af98), ending: Self.color(0xfff6e2))
        wool?.draw(in: band, angle: 90)
        wool?.draw(in: pom, angle: 78)
    }

    private func drawWitchHat() {
        let crown = NSBezierPath()
        crown.move(to: NSPoint(x: 61, y: 149))
        crown.curve(to: NSPoint(x: 66, y: 163),
                    controlPoint1: NSPoint(x: 66, y: 154), controlPoint2: NSPoint(x: 68, y: 159))
        crown.curve(to: NSPoint(x: 55, y: 164),
                    controlPoint1: NSPoint(x: 62, y: 162), controlPoint2: NSPoint(x: 58, y: 160))
        crown.curve(to: NSPoint(x: 79, y: 166),
                    controlPoint1: NSPoint(x: 58, y: 169), controlPoint2: NSPoint(x: 70, y: 169))
        crown.curve(to: NSPoint(x: 104, y: 151),
                    controlPoint1: NSPoint(x: 89, y: 167), controlPoint2: NSPoint(x: 96, y: 158))
        crown.close()
        shade(crown)

        let band = NSBezierPath()
        band.move(to: NSPoint(x: 64, y: 155))
        band.curve(to: NSPoint(x: 98, y: 157),
                   controlPoint1: NSPoint(x: 76, y: 155), controlPoint2: NSPoint(x: 88, y: 156))
        band.line(to: NSPoint(x: 103, y: 152))
        band.line(to: NSPoint(x: 62, y: 150))
        band.close()
        NSGradient(starting: Self.color(0xaa6331), ending: Self.color(0xedb768))?.draw(in: band, angle: 90)

        let brim = NSBezierPath()
        brim.move(to: NSPoint(x: 50, y: 148))
        brim.curve(to: NSPoint(x: 118, y: 155),
                   controlPoint1: NSPoint(x: 61, y: 153), controlPoint2: NSPoint(x: 96, y: 153))
        brim.curve(to: NSPoint(x: 116, y: 148),
                   controlPoint1: NSPoint(x: 124, y: 156), controlPoint2: NSPoint(x: 123, y: 150))
        brim.curve(to: NSPoint(x: 50, y: 143),
                   controlPoint1: NSPoint(x: 99, y: 143), controlPoint2: NSPoint(x: 67, y: 141))
        brim.curve(to: NSPoint(x: 50, y: 148),
                   controlPoint1: NSPoint(x: 45, y: 143), controlPoint2: NSPoint(x: 45, y: 146))
        brim.close()
        shade(brim)
        let buckle = NSBezierPath(roundedRect: .init(x: 82, y: 151, width: 8, height: 6),
                                  xRadius: 1.1, yRadius: 1.1)
        Self.stroke(buckle, 0xffd481, width: 1.15)
    }

    private func drawSwatch(_ portrait: NSImage, in rect: NSRect, opacity: CGFloat) {
        let xScale = portrait.size.width / 360
        let yScale = portrait.size.height / 360
        let sample = NSRect(x: swatch.minX * xScale, y: (360 - swatch.maxY) * yScale,
                            width: swatch.width * xScale, height: swatch.height * yScale)
        portrait.draw(in: rect, from: sample, operation: .sourceOver, fraction: opacity)
    }

    private func shade(_ path: NSBezierPath) {
        NSGradient(starting: Self.color(colors.dark), ending: Self.color(colors.light))?.draw(in: path, angle: 90)
    }

    private static func curvedCollar() -> NSBezierPath {
        let collar = NSBezierPath()
        collar.move(to: NSPoint(x: 52, y: 119))
        collar.curve(to: NSPoint(x: 118, y: 119),
                     controlPoint1: NSPoint(x: 66, y: 103.5), controlPoint2: NSPoint(x: 104, y: 103.5))
        collar.curve(to: NSPoint(x: 85, y: 96),
                     controlPoint1: NSPoint(x: 124, y: 103), controlPoint2: NSPoint(x: 106, y: 96))
        collar.curve(to: NSPoint(x: 52, y: 119),
                     controlPoint1: NSPoint(x: 64, y: 96), controlPoint2: NSPoint(x: 46, y: 103))
        collar.close()
        return collar
    }

    private static func mirrored(in context: CGContext, draw: () -> Void) {
        draw()
        context.saveGState()
        context.translateBy(x: 170, y: 0)
        context.scaleBy(x: -1, y: 1)
        draw()
        context.restoreGState()
    }

    private static func dot(x: CGFloat, y: CGFloat, radius: CGFloat, color hex: UInt32) {
        color(hex).setFill()
        NSBezierPath(ovalIn: .init(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)).fill()
    }

    private static func line(from start: NSPoint, to end: NSPoint, color hex: UInt32, width: CGFloat, alpha: CGFloat = 1) {
        let path = NSBezierPath()
        path.move(to: start)
        path.line(to: end)
        stroke(path, hex, width: width, alpha: alpha)
    }

    private static func stroke(_ path: NSBezierPath, _ hex: UInt32, width: CGFloat, alpha: CGFloat = 1) {
        color(hex, alpha: alpha).setStroke()
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }

    private static func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
                green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }
}
