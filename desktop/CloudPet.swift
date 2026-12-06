import AppKit
import CoreImage

@MainActor
struct CloudPortrait {
    let image: NSImage
    private let openFace: NSImage
    private let headTexture: CIImage?
    private let eyes: [NSPoint]
    let sleeves: [NSColor]
    let paws: [NSColor]
    private let workPaws: (left: NSPoint, right: NSPoint)
    private let workShoulders: (left: NSPoint, right: NSPoint)

    init(image: NSImage, outfit: String) {
        self.image = image
        let bitmap = image.representations.compactMap { $0 as? NSBitmapImageRep }.first
            ?? image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }
        func sample(_ x: Int, _ y: Int, fallback: NSColor) -> NSColor {
            guard let bitmap else { return fallback }
            let color = bitmap.colorAt(x: x * bitmap.pixelsWide / 360, y: y * bitmap.pixelsHigh / 360)
            guard let color, color.alphaComponent > 0.9 else { return fallback }
            return color.usingColorSpace(.sRGB) ?? fallback
        }
        let landmarks: [(Int, Int)]
        switch outfit {
        case "christmas": landmarks = [(194, 166), (234, 160)]
        case "halloween": landmarks = [(189, 166), (229, 160)]
        case "hoodie": landmarks = [(192, 163), (232, 158)]
        case "mid-autumn": landmarks = [(194, 161), (235, 155)]
        case "new-year": landmarks = [(192, 160), (233, 154)]
        case "pajamas": landmarks = [(193, 160), (232, 154)]
        case "raincoat": landmarks = [(192, 165), (233, 160)]
        case "scarf": landmarks = [(191, 162), (231, 156)]
        default: landmarks = [(192, 165), (232, 159)]
        }
        let cream = NSColor(srgbRed: 0.89, green: 0.82, blue: 0.78, alpha: 1)
        eyes = landmarks.map { NSPoint(x: $0.0, y: 360 - $0.1) }
        openFace = Self.eraseEyes(of: image, bitmap: bitmap, landmarks: landmarks)
        headTexture = openFace.cgImage(forProposedRect: nil, context: nil, hints: nil).map { CIImage(cgImage: $0) }
        let rightSleeve = outfit == "raincoat" ? sample(249, 244, fallback: cream) : sample(253, 235, fallback: cream)
        sleeves = [sample(131, 238, fallback: cream), rightSleeve]
        let plum = NSColor(srgbRed: 0.33, green: 0.24, blue: 0.30, alpha: 1)
        paws = [sample(113, 260, fallback: plum), sample(259, 259, fallback: plum)].map {
            $0.brightnessComponent > 0.55 ? plum : $0
        }
        let pawCenters: (left: (Int, Int), right: (Int, Int))
        switch outfit {
        case "hoodie": pawCenters = ((117, 270), (263, 260))
        case "scarf": pawCenters = ((110, 262), (261, 257))
        case "pajamas": pawCenters = ((116, 260), (261, 253))
        case "raincoat": pawCenters = ((114, 269), (252, 262))
        case "christmas": pawCenters = ((115, 269), (261, 262))
        case "halloween": pawCenters = ((111, 271), (257, 267))
        case "new-year": pawCenters = ((113, 267), (262, 260))
        case "mid-autumn": pawCenters = ((108, 267), (263, 261))
        default: pawCenters = ((115, 262), (257, 255))
        }
        let left = NSPoint(x: pawCenters.left.0, y: 360 - pawCenters.left.1)
        let right = NSPoint(x: pawCenters.right.0, y: 360 - pawCenters.right.1)
        workPaws = (left, right)
        let wearsCape = outfit == "halloween" || outfit == "mid-autumn"
        let inset: CGFloat = wearsCape ? 17 : 24
        let rise: CGFloat = wearsCape ? 34 : 42
        workShoulders = (NSPoint(x: left.x + inset, y: left.y + rise),
                         NSPoint(x: right.x - inset, y: right.y + rise))
    }

    func drawAtWork(in rect: NSRect, gaze: NSPoint, eyelid: CGFloat, leftMotion: NSPoint, rightMotion: NSPoint) {
        func armMotion(_ movement: NSPoint, paw: NSPoint, shoulder: NSPoint) -> NSPoint {
            let pointsToPixels = 360 / rect.width
            let dx = movement.x * pointsToPixels
            let dy = movement.y * pointsToPixels
            let upper = NSPoint(x: paw.x - shoulder.x, y: paw.y - shoulder.y)
            let aimed = NSPoint(x: upper.x + dx, y: upper.y + dy)
            let rotation = atan2(upper.x * aimed.y - upper.y * aimed.x, upper.x * aimed.x + upper.y * aimed.y)
            // A short arm can swing at the shoulder without stretching the wrist.
            return NSPoint(x: min(0.20, max(-0.20, rotation)), y: min(1.6, max(-1.6, dy * 0.18)))
        }
        let left = armMotion(leftMotion, paw: workPaws.left, shoulder: workShoulders.left)
        let right = armMotion(rightMotion, paw: workPaws.right, shoulder: workShoulders.right)
        drawFrame(in: rect, gaze: gaze, eyelid: eyelid, turnsHead: true, work: (left, right))
    }

    private static let warpContext = CIContext(options: [.cacheIntermediates: false])
    private static let neck = NSPoint(x: 179, y: 147)
    // Deform the continuous portrait below the shoulders; the upper sleeve contour is fixed.
    private static let headWarp = CIWarpKernel(source: """
        vec2 armVelocity(vec2 pixel, vec2 shoulder, vec2 paw, vec2 motion) {
            float depth = smoothstep(paw.y, shoulder.y, pixel.y);
            float axis = mix(paw.x, shoulder.x, depth);
            float across = 1.0 - smoothstep(19.0, 58.0, abs(pixel.x - axis));
            float shoulderLine = min(133.0, shoulder.y);
            float along = 1.0 - smoothstep(shoulderLine - 43.0, shoulderLine, pixel.y);
            vec2 relative = pixel - shoulder;
            vec2 swing = vec2(relative.y, -relative.x) * motion.x;
            return (swing - vec2(0.0, motion.y)) * across * along;
        }

        vec2 armAdjustment(vec2 pixel, vec2 shoulder, vec2 paw, vec2 motion) {
            if (abs(motion.x) + abs(motion.y) < 0.0001) { return vec2(0.0); }
            vec2 source = pixel;
            // Small inverse steps keep the motion continuous through the shoulder blend.
            for (int step = 0; step < 3; step++) {
                vec2 midpoint = source + armVelocity(source, shoulder, paw, motion) / 6.0;
                source += armVelocity(midpoint, shoulder, paw, motion) / 3.0;
            }
            return source - pixel;
        }

        kernel vec2 turnCloudHead(vec2 neck, vec3 movement, float width, vec4 paws, vec4 shoulders, vec4 arms) {
            vec2 position = destCoord();
            float turn = smoothstep(134.0, 181.0, position.y);
            vec2 offset = position - neck - movement.yz * turn;
            float a = movement.x * turn;
            float c = cos(a);
            float s = sin(a);
            vec2 mapped = neck + vec2((c * offset.x + s * offset.y) / mix(1.0, width, turn),
                                       -s * offset.x + c * offset.y);
            if (position.y < 133.0) {
                mapped += armAdjustment(position, shoulders.xy, paws.xy, arms.xy);
                mapped += armAdjustment(position, shoulders.zw, paws.zw, arms.zw);
            }
            return mapped;
        }
        """)

    func draw(in rect: NSRect, gaze: NSPoint = .zero, eyelid: CGFloat = 1, turnsHead: Bool = false) {
        drawFrame(in: rect, gaze: gaze, eyelid: eyelid, turnsHead: turnsHead)
    }

    private func drawFrame(in rect: NSRect, gaze: NSPoint, eyelid: CGFloat, turnsHead: Bool,
                           work: (left: NSPoint, right: NSPoint)? = nil) {
        let gazing = hypot(gaze.x, gaze.y) > 0.003
        let animating = eyelid < 0.99 || gazing || work != nil
        var head = CGAffineTransform.identity
        if turnsHead, gazing || work != nil,
           let texture = headTexture, let kernel = Self.headWarp,
           let cgContext = NSGraphicsContext.current?.cgContext {
            let headFollow: CGFloat = work == nil ? 1 : 0.58
            let angle = -gaze.x * 0.155 * headFollow
            let translation = NSPoint(x: gaze.x * 13 * headFollow, y: gaze.y * 8 * headFollow)
            let width = 1 - 0.068 * abs(gaze.x) * headFollow
            let left = work?.left ?? .zero
            let right = work?.right ?? .zero
            if let warped = kernel.apply(extent: texture.extent,
                                         roiCallback: { _, area in area.insetBy(dx: -43, dy: -43) },
                                         image: texture,
                                         arguments: [
                                            CIVector(cgPoint: Self.neck), CIVector(x: angle, y: translation.x, z: translation.y),
                                            width, CIVector(x: workPaws.left.x, y: workPaws.left.y,
                                                            z: workPaws.right.x, w: workPaws.right.y),
                                            CIVector(x: workShoulders.left.x, y: workShoulders.left.y,
                                                     z: workShoulders.right.x, w: workShoulders.right.y),
                                            CIVector(x: left.x, y: left.y, z: right.x, w: right.y)
                                         ]),
               let frame = Self.warpContext.createCGImage(warped, from: texture.extent) {
                cgContext.draw(frame, in: rect)
                head = CGAffineTransform(translationX: Self.neck.x + translation.x, y: Self.neck.y + translation.y)
                    .rotated(by: angle)
                    .scaledBy(x: width, y: 1)
                    .translatedBy(x: -Self.neck.x, y: -Self.neck.y)
            } else {
                openFace.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            }
        } else {
            (animating ? openFace : image).draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        }
        guard animating else { return }
        let xScale = rect.width / 360
        let yScale = rect.height / 360
        for (index, eye) in eyes.enumerated() {
            let point = eye.applying(head)
            let shift: CGFloat = turnsHead ? 1.45 : 2.4
            let center = NSPoint(x: rect.minX + point.x * xScale + gaze.x * shift,
                                 y: rect.minY + point.y * yScale + gaze.y * shift)
            let eyeColor = NSColor(srgbRed: 0.25, green: 0.17, blue: 0.20, alpha: 1)
            let width = (index == 0 ? 9.7 : 8.0) * xScale
            if eyelid < 0.25 {
                let closed = NSBezierPath()
                closed.move(to: NSPoint(x: center.x - width / 2, y: center.y))
                closed.curve(to: NSPoint(x: center.x + width / 2, y: center.y + 0.15),
                             controlPoint1: NSPoint(x: center.x - width / 4, y: center.y - 1.15),
                             controlPoint2: NSPoint(x: center.x + width / 4, y: center.y - 1.15))
                closed.lineWidth = 0.95
                closed.lineCapStyle = .round
                eyeColor.setStroke()
                closed.stroke()
            } else {
                let height = (index == 0 ? 9.7 : 8.8) * yScale * eyelid
                let pupil = NSBezierPath(ovalIn: NSRect(x: center.x - width / 2, y: center.y - height / 2,
                                                        width: width, height: height))
                NSGradient(starting: eyeColor.highlight(withLevel: 0.24) ?? eyeColor, ending: eyeColor)?
                    .draw(in: pupil, angle: -90)
            }
        }
    }

    private static func eraseEyes(of image: NSImage, bitmap: NSBitmapImageRep?, landmarks: [(Int, Int)]) -> NSImage {
        guard let bitmap, let copy = bitmap.copy() as? NSBitmapImageRep else { return image }
        for (eyeX, eyeY) in landmarks {
            let x = eyeX * bitmap.pixelsWide / 360
            let y = eyeY * bitmap.pixelsHigh / 360
            let radius = max(5, 9 * bitmap.pixelsWide / 360)
            for dx in -radius...radius {
                for dy in -radius...radius {
                    let distance = hypot(CGFloat(dx), CGFloat(dy))
                    let blend = min(1, max(0, (CGFloat(radius) - distance) / 2.6))
                    guard blend > 0,
                          let original = bitmap.colorAt(x: x + dx, y: y + dy)?.usingColorSpace(.sRGB),
                          let top = bitmap.colorAt(x: x + dx, y: y - radius)?.usingColorSpace(.sRGB),
                          let bottom = bitmap.colorAt(x: x + dx, y: y + radius)?.usingColorSpace(.sRGB),
                          let skin = top.blended(withFraction: CGFloat(dy + radius) / CGFloat(radius * 2), of: bottom),
                          let healed = original.blended(withFraction: blend, of: skin) else { continue }
                    copy.setColor(healed, atX: x + dx, y: y + dy)
                }
            }
        }
        let face = NSImage(size: image.size)
        face.addRepresentation(copy)
        return face
    }
}

@MainActor
final class CloudActivityView: NSView {
    var portrait: CloudPortrait? { didSet { needsDisplay = true } }
    private var pose = "idle"
    private var revision = -1
    private var reduced = false
    private var began = CACurrentMediaTime()
    private var timer: Timer?
    private let base = NSRect(x: 12, y: 25, width: 146, height: 146)

    func present(pose: String, revision: Int, reduced: Bool, visible: Bool, sleepProgress: CGFloat) {
        isHidden = !visible
        let changed = pose != self.pose || revision != self.revision
        self.pose = pose
        self.revision = revision
        self.reduced = reduced
        if changed {
            let offset = pose == "sleep" ? Double(sleepProgress) * 2.1 : 0
            began = CACurrentMediaTime() - offset
        }
        if !visible || reduced || pose == "idle" {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.needsDisplay = true }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let portrait, let context = NSGraphicsContext.current?.cgContext else { return }
        let time = CACurrentMediaTime() - began
        func progress(_ duration: Double) -> CGFloat { CGFloat(min(1, time / duration)) }
        func pulse(_ duration: Double) -> CGFloat { sin(.pi * progress(duration)) }
        var rect = base
        var eyelid: CGFloat = 1
        var gaze = NSPoint.zero
        var rotation: CGFloat = 0
        switch pose {
        case "hello" where !reduced:
            let lift = pulse(0.94)
            rect = rect.insetBy(dx: lift * 3, dy: -lift * 2).offsetBy(dx: 0, dy: lift * 14)
        case "wander" where !reduced:
            let progress = progress(2.8)
            let drift = sin(progress * .pi * 2) * sin(progress * .pi)
            rect = rect.offsetBy(dx: 21 * drift, dy: 8 * pulse(2.8))
            rotation = -drift * 0.14
            gaze.x = drift * 0.7
        case "eating" where !reduced:
            let sip = pulse(1.35)
            rect = rect.offsetBy(dx: 3 * sip, dy: -3 * sip)
            eyelid = 1 - sip * 0.76
            gaze = NSPoint(x: 0.42 * sip, y: -0.46 * sip)
        case "play" where !reduced:
            let bounce = pulse(1.28)
            rect = rect.insetBy(dx: bounce * 2, dy: -bounce * 2).offsetBy(dx: -6 * bounce, dy: 10 * bounce)
            gaze = NSPoint(x: bounce, y: bounce * 0.72)
        case "thinking" where !reduced:
            let tilt = pulse(3.3)
            rotation = tilt * 0.16
            gaze = NSPoint(x: 0.57 * tilt, y: 0.8 * tilt)
        case "drowsy" where !reduced:
            let nod = pulse(2.5)
            rect = rect.insetBy(dx: -nod * 2, dy: nod * 3).offsetBy(dx: 0, dy: -4 * nod)
            eyelid = 1 - 0.88 * nod
            rotation = 0.07 * nod
        case "sleep":
            let settle = reduced ? 1 : progress(2.1)
            let curl = settle * settle * (3 - 2 * settle)
            let breath = reduced || settle < 1 ? 0 : sin(time * 2.6) * 1.7
            rect = NSRect(x: base.minX - curl * 5, y: base.minY - curl * 7,
                          width: base.width + curl * 10, height: base.height - curl * 30 + breath)
            rotation = -0.14 * curl
            eyelid = max(0.10, 1 - 1.5 * curl)
        default: break
        }
        context.saveGState()
        context.translateBy(x: rect.midX, y: rect.midY)
        context.rotate(by: rotation)
        context.translateBy(x: -rect.midX, y: -rect.midY)
        portrait.draw(in: rect, gaze: gaze, eyelid: eyelid)
        context.restoreGState()

        if !reduced, pose == "play", time < 2.8 {
            let phase = progress(2.8)
            puff(at: NSPoint(x: 119 + 21 * phase, y: 71 + 42 * sin(.pi * phase)),
                 radius: 9, opacity: min(1, 5 * sin(.pi * phase)))
        }
        if !reduced, pose == "wander", time < 2.8 {
            let phase = progress(2.8)
            puff(at: NSPoint(x: rect.minX + 36 - 16 * phase, y: 81 + 14 * phase),
                 radius: 5 - 2 * phase, opacity: 0.65 * sin(.pi * phase))
        }
        if !reduced, (pose == "eating" || pose == "thinking"), time < 2.7 {
            let phase = progress(pose == "eating" ? 1.35 : 2.7)
            dewdrop(at: NSPoint(x: 120 - 23 * phase, y: (pose == "eating" ? 91 : 122) + 13 * sin(.pi * phase)),
                    opacity: min(1, 4 * sin(.pi * phase)))
        }
    }

    private func puff(at center: NSPoint, radius: CGFloat, opacity: CGFloat) {
        let color = NSColor(srgbRed: 0.73, green: 0.67, blue: 0.76, alpha: opacity)
        let highlight = NSColor(white: 1, alpha: opacity)
        let shape = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius * 0.57,
                                                width: radius * 2, height: radius * 1.4))
        NSGradient(starting: highlight, ending: color)?.draw(in: shape, relativeCenterPosition: NSPoint(x: -0.36, y: 0.47))
    }

    private func dewdrop(at center: NSPoint, opacity: CGFloat) {
        let drop = NSBezierPath()
        drop.move(to: NSPoint(x: center.x, y: center.y + 7))
        drop.curve(to: NSPoint(x: center.x, y: center.y - 4),
                   controlPoint1: NSPoint(x: center.x + 10, y: center.y - 2),
                   controlPoint2: NSPoint(x: center.x + 3, y: center.y - 5))
        drop.curve(to: NSPoint(x: center.x, y: center.y + 7),
                   controlPoint1: NSPoint(x: center.x - 8, y: center.y - 4),
                   controlPoint2: NSPoint(x: center.x - 3, y: center.y + 3))
        drop.close()
        NSGradient(starting: NSColor(white: 1, alpha: opacity),
                   ending: NSColor(srgbRed: 0.57, green: 0.70, blue: 0.82, alpha: opacity * 0.8))?
            .draw(in: drop, relativeCenterPosition: NSPoint(x: -0.38, y: 0.41))
    }
}
