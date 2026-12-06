import AppKit

@MainActor
enum CompanionShortcutArt {
    case meal, outfit

    static let size = NSSize(width: 52, height: 52)

    func image(pressed: Bool = false) -> NSImage {
        let art = NSImage(size: Self.size, flipped: false) { _ in
            NSGraphicsContext.saveGraphicsState()
            if pressed {
                let pull = NSAffineTransform()
                pull.translateX(by: 1, yBy: 0)
                pull.scale(by: 0.9615)
                pull.concat()
            }
            Self.drawGlass()
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(white: 0.12, alpha: 0.26)
            shadow.shadowOffset = NSSize(width: 0, height: -1.2)
            shadow.shadowBlurRadius = 2.3
            shadow.set()
            switch self {
            case .meal: Self.drawBowl()
            case .outfit: Self.drawShirt()
            }
            NSGraphicsContext.restoreGraphicsState()
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        art.isTemplate = false
        return art
    }

    private static func drawGlass() {
        let sphere = NSBezierPath(ovalIn: NSRect(x: 4, y: 5, width: 44, height: 44))
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0.11, alpha: 0.21)
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowBlurRadius = 5
        shadow.set()
        NSColor(white: 0.86, alpha: 0.62).setFill()
        sphere.fill()
        NSGraphicsContext.restoreGraphicsState()

        let colorStops = [
            NSColor(white: 1, alpha: 0.94),
            NSColor(srgbRed: 0.95, green: 0.95, blue: 0.97, alpha: 0.77),
            NSColor(srgbRed: 0.72, green: 0.72, blue: 0.77, alpha: 0.76),
        ]
        NSGradient(colors: colorStops, atLocations: [0, 0.53, 1], colorSpace: .sRGB)?
            .draw(in: sphere, relativeCenterPosition: NSPoint(x: -0.39, y: 0.54))

        let reflection = NSBezierPath()
        reflection.move(to: NSPoint(x: 10, y: 30))
        reflection.curve(to: NSPoint(x: 27, y: 46), controlPoint1: NSPoint(x: 11, y: 40), controlPoint2: NSPoint(x: 20, y: 47))
        reflection.curve(to: NSPoint(x: 29, y: 43), controlPoint1: NSPoint(x: 31, y: 46), controlPoint2: NSPoint(x: 32, y: 44))
        reflection.curve(to: NSPoint(x: 10, y: 30), controlPoint1: NSPoint(x: 20, y: 42), controlPoint2: NSPoint(x: 13, y: 36))
        reflection.close()
        NSGradient(starting: NSColor(white: 1, alpha: 0.84), ending: NSColor(white: 1, alpha: 0))?
            .draw(in: reflection, angle: -70)
    }

    private static func drawBowl() {
        let chopsticks = NSBezierPath()
        chopsticks.move(to: NSPoint(x: 28.8, y: 27))
        chopsticks.line(to: NSPoint(x: 36.7, y: 37.8))
        chopsticks.move(to: NSPoint(x: 31.3, y: 26.5))
        chopsticks.line(to: NSPoint(x: 40.1, y: 36.3))
        chopsticks.lineCapStyle = .round
        chopsticks.lineWidth = 1.5
        NSColor(srgbRed: 0.46, green: 0.41, blue: 0.39, alpha: 1).setStroke()
        chopsticks.stroke()

        let foot = NSBezierPath(roundedRect: NSRect(x: 20.6, y: 14.2, width: 10.8, height: 4.1), xRadius: 2, yRadius: 2)
        shade(foot, top: 0.57, bottom: 0.31)
        let bowl = NSBezierPath()
        bowl.move(to: NSPoint(x: 14, y: 26))
        bowl.curve(to: NSPoint(x: 38, y: 26), controlPoint1: NSPoint(x: 15, y: 31), controlPoint2: NSPoint(x: 37, y: 31))
        bowl.curve(to: NSPoint(x: 26, y: 15.3), controlPoint1: NSPoint(x: 37.3, y: 18.5), controlPoint2: NSPoint(x: 32.4, y: 15.3))
        bowl.curve(to: NSPoint(x: 14, y: 26), controlPoint1: NSPoint(x: 19.6, y: 15.3), controlPoint2: NSPoint(x: 14.7, y: 18.6))
        bowl.close()
        shade(bowl, top: 0.98, bottom: 0.59)

        let rim = NSBezierPath(ovalIn: NSRect(x: 14.2, y: 23.5, width: 23.6, height: 7.9))
        shade(rim, top: 0.63, bottom: 0.91)
        let rice = NSBezierPath()
        rice.move(to: NSPoint(x: 16.5, y: 27.3))
        rice.curve(to: NSPoint(x: 22.1, y: 31.7), controlPoint1: NSPoint(x: 16.2, y: 30.1), controlPoint2: NSPoint(x: 19.7, y: 32.1))
        rice.curve(to: NSPoint(x: 29.4, y: 32.2), controlPoint1: NSPoint(x: 23.5, y: 34.4), controlPoint2: NSPoint(x: 28.2, y: 34.7))
        rice.curve(to: NSPoint(x: 35.5, y: 27.4), controlPoint1: NSPoint(x: 32.1, y: 33.2), controlPoint2: NSPoint(x: 35.6, y: 30.3))
        rice.curve(to: NSPoint(x: 16.5, y: 27.3), controlPoint1: NSPoint(x: 32.7, y: 24.6), controlPoint2: NSPoint(x: 19.9, y: 24.7))
        rice.close()
        shade(rice, top: 1, bottom: 0.84)
    }

    private static func drawShirt() {
        let shirt = NSBezierPath()
        shirt.move(to: NSPoint(x: 20.5, y: 36.5))
        shirt.curve(to: NSPoint(x: 31.5, y: 36.5), controlPoint1: NSPoint(x: 23.3, y: 35.1), controlPoint2: NSPoint(x: 28.7, y: 35.1))
        shirt.curve(to: NSPoint(x: 39.6, y: 30.8), controlPoint1: NSPoint(x: 35.2, y: 35.8), controlPoint2: NSPoint(x: 37.6, y: 33))
        shirt.curve(to: NSPoint(x: 35.9, y: 25.1), controlPoint1: NSPoint(x: 40.4, y: 29.4), controlPoint2: NSPoint(x: 37.4, y: 25.8))
        shirt.curve(to: NSPoint(x: 33.5, y: 26.4), controlPoint1: NSPoint(x: 35, y: 24.7), controlPoint2: NSPoint(x: 34.3, y: 25.8))
        shirt.line(to: NSPoint(x: 33.3, y: 17.9))
        shirt.curve(to: NSPoint(x: 31.8, y: 16.5), controlPoint1: NSPoint(x: 33.3, y: 16.9), controlPoint2: NSPoint(x: 32.8, y: 16.6))
        shirt.curve(to: NSPoint(x: 20.2, y: 16.5), controlPoint1: NSPoint(x: 29, y: 16.1), controlPoint2: NSPoint(x: 23, y: 16.1))
        shirt.curve(to: NSPoint(x: 18.7, y: 17.9), controlPoint1: NSPoint(x: 19.2, y: 16.6), controlPoint2: NSPoint(x: 18.7, y: 16.9))
        shirt.line(to: NSPoint(x: 18.5, y: 26.4))
        shirt.curve(to: NSPoint(x: 16.1, y: 25.1), controlPoint1: NSPoint(x: 17.7, y: 25.8), controlPoint2: NSPoint(x: 17, y: 24.7))
        shirt.curve(to: NSPoint(x: 12.4, y: 30.8), controlPoint1: NSPoint(x: 14.6, y: 25.8), controlPoint2: NSPoint(x: 11.6, y: 29.4))
        shirt.curve(to: NSPoint(x: 20.5, y: 36.5), controlPoint1: NSPoint(x: 14.4, y: 33), controlPoint2: NSPoint(x: 16.8, y: 35.8))
        shirt.close()
        shade(shirt, top: 1, bottom: 0.68)

        let collar = NSBezierPath()
        collar.move(to: NSPoint(x: 21.2, y: 35.9))
        collar.curve(to: NSPoint(x: 30.8, y: 35.9), controlPoint1: NSPoint(x: 23.9, y: 35.1), controlPoint2: NSPoint(x: 28.1, y: 35.1))
        collar.curve(to: NSPoint(x: 21.2, y: 35.9), controlPoint1: NSPoint(x: 29.2, y: 31.3), controlPoint2: NSPoint(x: 22.8, y: 31.3))
        collar.close()
        shade(collar, top: 0.48, bottom: 0.73)
    }

    private static func shade(_ path: NSBezierPath, top: CGFloat, bottom: CGFloat) {
        NSGradient(starting: NSColor(white: top, alpha: 1), ending: NSColor(white: bottom, alpha: 1))?
            .draw(in: path, angle: -90)
    }
}
