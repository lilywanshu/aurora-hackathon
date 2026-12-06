import AppKit

final class WorkingPetView: NSView {
    static let faceCenter = frontPoint(329, 312)
    var sleepCostume: String?
    var kanshanOutfit: (name: String, portrait: NSImage)? {
        didSet {
            workingCostumeArt = nil
            workingCostume = kanshanOutfit.flatMap { KanshanWorkCostume(rawValue: $0.name) }
            needsDisplay = true
        }
    }
    private var workingCostume: KanshanWorkCostume?
    private var workingCostumeArt: NSImage?
    var cloudPortrait: CloudPortrait? { didSet { needsDisplay = true } }
    private static let cloudWorkBox = NSRect(x: 12, y: 30, width: 146, height: 146)
    private var chatTypingStarted: TimeInterval?
    private var chatTypingTimer: Timer?
    var chatFacesLeft = false { didSet { if chatFacesLeft != oldValue { needsDisplay = true } } }

    private static let portrait = Bundle.main.url(forResource: "kanshan-official-turnaround", withExtension: "jpg")
        .flatMap { NSImage(contentsOf: $0) }
    private static let frontScale: CGFloat = 0.26
    private static let sourceHeight: CGFloat = 941
    private static let frontCrop = NSRect(x: 187, y: 941 - 610, width: 280, height: 610 - 176)
    private static let eyeCenters = [frontPoint(239.3, 307.4), frontPoint(418.9, 307.4)]

    private static let kanshanLeftShoulder = frontPoint(218, 427)
    private static let kanshanRightShoulder = frontPoint(438, 427)

    private static let workShirtOpening: NSBezierPath = {
        let neck = NSBezierPath()
        neck.move(to: NSPoint(x: 0, y: 124))
        neck.line(to: NSPoint(x: 49, y: 124))
        neck.curve(to: NSPoint(x: 68, y: 96),
                   controlPoint1: NSPoint(x: 54, y: 117), controlPoint2: NSPoint(x: 54, y: 105))
        neck.line(to: NSPoint(x: 102, y: 96))
        neck.curve(to: NSPoint(x: 121, y: 124),
                   controlPoint1: NSPoint(x: 116, y: 105), controlPoint2: NSPoint(x: 116, y: 117))
        neck.line(to: NSPoint(x: 170, y: 124))
        neck.line(to: NSPoint(x: 170, y: 176))
        neck.line(to: NSPoint(x: 0, y: 176))
        neck.close()
        return neck
    }()

    // These coordinates are pixels in the official turnaround, measured from the top left.
    private static func frontPoint(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: 85 + (x - 328) * frontScale, y: 160 - (y - 178) * frontScale)
    }

    private static let coatOutline: NSBezierPath = {
        let path = NSBezierPath()
        path.move(to: frontPoint(190, 503))
        path.curve(to: frontPoint(229, 212), controlPoint1: frontPoint(198, 421), controlPoint2: frontPoint(204, 279))
        path.curve(to: frontPoint(262, 178.5), controlPoint1: frontPoint(238, 190), controlPoint2: frontPoint(247, 178.5))
        path.curve(to: frontPoint(307, 235), controlPoint1: frontPoint(284, 178.5), controlPoint2: frontPoint(296, 217))
        path.curve(to: frontPoint(355, 234.5), controlPoint1: frontPoint(319, 234), controlPoint2: frontPoint(341, 234))
        path.curve(to: frontPoint(404, 180.5), controlPoint1: frontPoint(367, 232), controlPoint2: frontPoint(380, 181))
        path.curve(to: frontPoint(443, 247), controlPoint1: frontPoint(426, 180.5), controlPoint2: frontPoint(437, 219))
        path.curve(to: frontPoint(462, 505), controlPoint1: frontPoint(453, 294), controlPoint2: frontPoint(459, 405))
        path.curve(to: frontPoint(326, 609), controlPoint1: frontPoint(463, 569), controlPoint2: frontPoint(422, 609))
        path.curve(to: frontPoint(190, 503), controlPoint1: frontPoint(230, 609), controlPoint2: frontPoint(192, 565))
        path.close()
        return path
    }()
    private struct KeyCap {
        let code: CGKeyCode
        let label: String
        let rect: NSRect
        var center: NSPoint { NSPoint(x: rect.midX, y: rect.midY) }
    }

    // ANSI hardware positions, independent of keyboard layout, IME, or typed text.
    private static let keyRows: [[(CGKeyCode, String)]] = [
        [(53, "⎋"), (122, "F1"), (120, "F2"), (99, "F3"), (118, "F4"), (96, "F5"), (97, "F6"),
         (98, "F7"), (100, "F8"), (101, "F9"), (109, "F10"), (103, "F11"), (111, "F12")],
        [(50, "`"), (18, "1"), (19, "2"), (20, "3"), (21, "4"), (23, "5"), (22, "6"), (26, "7"), (28, "8"), (25, "9"), (29, "0"), (27, "-"), (24, "="), (51, "⌫")],
        [(48, "⇥"), (12, "Q"), (13, "W"), (14, "E"), (15, "R"), (17, "T"), (16, "Y"), (32, "U"), (34, "I"), (31, "O"), (35, "P"), (33, "["), (30, "]"), (42, "╲")],
        [(57, "⇪"), (0, "A"), (1, "S"), (2, "D"), (3, "F"), (5, "G"), (4, "H"), (38, "J"), (40, "K"), (37, "L"), (41, ";"), (39, "'"), (36, "↵")],
        [(56, "⇧"), (6, "Z"), (7, "X"), (8, "C"), (9, "V"), (11, "B"), (45, "N"), (46, "M"), (43, ","), (47, "."), (44, "/"), (60, "⇧")],
        [(63, "fn"), (59, "⌃"), (58, "⌥"), (55, "⌘"), (49, "␣"), (54, "⌘"), (61, "⌥"), (123, "←"), (126, "↑"), (125, "↓"), (124, "→")],
    ]
    private static let keys: [KeyCap] = {
        let starts: [CGFloat] = [38, 36, 34, 31, 28, 24]
        let levels: [CGFloat] = [63, 55, 47, 39, 31, 23]
        // Liu sits behind the deck, so his space bar is nearest him and his left is our right.
        return keyRows.reversed().enumerated().flatMap { row, keys -> [KeyCap] in
            let caps = Array(keys.reversed())
            var x = starts[row]
            let rowWidth = 170 - 2 * x
            let widths: [CGFloat] = caps.map { (code, _) in
                switch code {
                case 49: return 4.4
                case 36, 56, 60: return 1.85
                case 48, 51, 57: return 1.35
                default: return 1
                }
            }
            let unit = (rowWidth - CGFloat(caps.count - 1)) / widths.reduce(0, +)
            return zip(caps, widths).map { item, width in
                let physical = CGRect(x: x, y: levels[row], width: width * unit, height: 6.35)
                x += physical.width + 1
                return KeyCap(code: item.0, label: item.1, rect: physical)
            }
        }
    }()
    static let keyCodes = keys.map(\.code)

    private static let leftRest = NSPoint(x: 62, y: 67)
    private static let rightRest = NSPoint(x: 118, y: 67)
    private static let keyboardRearEdge = NSPoint(x: 85, y: 73)
    private var leftPaw = leftRest
    private var rightPaw = rightRest
    private var gaze = NSPoint.zero
    private var eyelid: CGFloat = 1
    private var breathe: CGFloat = 0
    private var heldKeys = Set<CGKeyCode>()
    private var keyFlashes: [CGKeyCode: TimeInterval] = [:]
    private var mouseButtons = 0
    private var pointerBefore: NSPoint?
    private var movedAt = -1.0
    private var currentTime: TimeInterval = 0
    private var reactions = WorkReactions()
    private var reaction = WorkReaction.focused
    private var reducedMotion = false
    private var chatReducedMotion = false

    private var keyboardTransform: CGAffineTransform {
        if cloudPortrait != nil {
            return CGAffineTransform(translationX: 22, y: 30.5).scaledBy(x: 0.76, y: 0.44)
        }
        return CGAffineTransform(translationX: 17, y: 0).scaledBy(x: 0.93, y: 1)
    }

    private var mouseTransform: CGAffineTransform {
        guard cloudPortrait != nil else { return .identity }
        return CGAffineTransform(translationX: 22, y: 48).scaledBy(x: 0.76, y: 0.64)
    }

    private static func ease(_ start: Double, _ end: Double, _ time: Double) -> CGFloat {
        let phase = max(0, min(1, (time - start) / (end - start)))
        return CGFloat(phase * phase * (3 - 2 * phase))
    }

    private static func keyPressure(age: TimeInterval, held: Bool = false) -> CGFloat {
        ease(0, 0.038, age) * (held ? 1 : 1 - ease(0.049, 0.115, age))
    }

    func showCloudChat(typing: Bool, reduced: Bool) {
        chatReducedMotion = reduced
        if typing {
            if chatTypingStarted == nil { chatTypingStarted = CACurrentMediaTime() }
            if !reduced && chatTypingTimer == nil {
                let tick = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.needsDisplay = true }
                }
                chatTypingTimer = tick
                RunLoop.main.add(tick, forMode: .common)
            }
        } else {
            chatTypingStarted = nil
        }
        if !typing || reduced {
            chatTypingTimer?.invalidate()
            chatTypingTimer = nil
        }
        needsDisplay = true
    }

    static func gazeTarget(for pointer: NSPoint) -> NSPoint {
        gazeTarget(for: pointer, center: faceCenter)
    }

    private static func gazeTarget(for pointer: NSPoint, center: NSPoint) -> NSPoint {
        let dx = pointer.x - center.x
        let dy = pointer.y - center.y
        let span = max(67, hypot(dx, dy))
        return NSPoint(x: dx / span, y: dy / span)
    }

    func resetInteraction() {
        heldKeys.removeAll()
        keyFlashes.removeAll()
        pointerBefore = nil
        movedAt = -1
        mouseButtons = 0
        leftPaw = Self.leftRest
        rightPaw = Self.rightRest
        reactions = WorkReactions()
        reaction = .focused
        needsDisplay = true
    }

    func wake(at time: TimeInterval) {
        if reaction.mood == .sleep || reaction.mood == .music { reactions.wake(at: time) }
    }

    @discardableResult
    func show(pointer: NSPoint, keys: Set<CGKeyCode>, taps: Set<CGKeyCode> = [], presses: Int = 0,
              buttons: Int, secure: Bool, time: TimeInterval, reduced: Bool) -> WorkMood {
        let next = reactions.update(pointer: NSPoint(x: pointer.x - bounds.midX, y: pointer.y - bounds.midY),
                                    presses: secure ? 0 : presses, typing: !keys.isEmpty || !taps.isEmpty,
                                    secure: secure, time: time)
        let sleepDuration = SleepingPetView.duration(for: sleepCostume) / 1000
        let settling = SleepingPetView.playsCurlTransition && next.mood == .sleep && next.elapsed <= sleepDuration
        let rate = settling ? 60.0 : 30.0
        let decorationChanged = reaction.mood != next.mood || reducedMotion != reduced ||
            (!reduced && next.mood != .focus && Int(reaction.elapsed * rate) != Int(next.elapsed * rate))
        reaction = next
        reducedMotion = reduced
        let previousPointer = pointerBefore ?? pointer
        if hypot(previousPointer.x - pointer.x, previousPointer.y - pointer.y) > 1.2 { movedAt = time }
        pointerBefore = pointer

        let hadFlashes = !keyFlashes.isEmpty
        if secure {
            keyFlashes.removeAll()
        } else {
            keyFlashes = keyFlashes.filter { time - $0.value < 0.52 }
            for key in taps.union(keys.subtracting(heldKeys)) { keyFlashes[key] = time }
        }
        let pressed = secure ? [] : keys
        let target: NSPoint
        switch next.mood {
        case .music: target = NSPoint(x: reduced ? 0 : sin(next.elapsed * 5.2) * 0.28, y: -0.08)
        case .dizzy, .sleep: target = .zero
        default: target = Self.gazeTarget(for: pointer, center: portraitCenter)
        }
        let mix: CGFloat = reduced ? 1 : 0.24
        func approach(_ current: NSPoint, _ destination: NSPoint, by fraction: CGFloat) -> NSPoint {
            NSPoint(x: current.x + (destination.x - current.x) * fraction, y: current.y + (destination.y - current.y) * fraction)
        }
        let look = approach(gaze, target, by: mix)
        let phase = time.truncatingRemainder(dividingBy: 4.8)
        let blink = next.mood == .music ? 0.20 : reduced ? 1 : min(1, max(0.10, abs(phase - 4.45) / 0.095))
        let breath = reduced ? 0 : sin(time * 1.72) * 0.65

        let cloud = cloudPortrait != nil
        let keyboard = keyboardTransform
        let linger = cloud ? 0.115 : 0.15
        let handSplit: CGFloat = cloud ? 87 : 98
        let active = Self.keys.filter { pressed.contains($0.code) || (keyFlashes[$0.code].map { time - $0 < linger } ?? false) }
        func nearestKey(left: Bool) -> KeyCap? {
            active.filter { ($0.center.applying(keyboard).x < handSplit) == left }.max {
                (keyFlashes[$0.code] ?? 0) < (keyFlashes[$1.code] ?? 0)
            }
        }
        func target(for key: KeyCap) -> NSPoint {
            var point = key.center.applying(keyboard)
            if cloud {
                let age = time - (keyFlashes[key.code] ?? time)
                let pressure = reduced ? 1 : Self.keyPressure(age: age, held: pressed.contains(key.code))
                let rearEdge = Self.keyboardRearEdge.applying(keyboard).y
                point.y = rearEdge + 1.8 + 4.2 * (1 - pressure)
            }
            return point
        }
        let usingMouse = next.mood == .focus || next.mood == .impatient
        let pointing = usingMouse && (buttons != 0 || time - movedAt < 0.35)
        let mouseX: CGFloat = !cloud || buttons == 0 ? 26 : (buttons & 1 == 1 ? 30.9 : 21.2)
        let mouseY: CGFloat = buttons == 0 ? 53 : (cloud ? 44 : 47)
        let mouse = NSPoint(x: mouseX, y: mouseY).applying(mouseTransform)
        let leftKey = nearestKey(left: true)
        let rightKey = nearestKey(left: false)
        let interval = max(0.001, min(0.05, time - currentTime))
        func pawResponse(active: Bool) -> CGFloat {
            if reduced { return 1 }
            if !cloud { return 0.46 }
            return CGFloat(1 - exp(-interval / (active ? 0.018 : 0.055)))
        }
        let left = approach(leftPaw, leftKey.map(target(for:)) ?? (pointing ? mouse : Self.leftRest),
                            by: pawResponse(active: leftKey != nil || pointing))
        let right = approach(rightPaw, rightKey.map(target(for:)) ?? Self.rightRest,
                             by: pawResponse(active: rightKey != nil))

        let moving = hypot(gaze.x - look.x, gaze.y - look.y) > 0.002 || abs(eyelid - blink) > 0.01 || abs(breathe - breath) > 0.05
        let movingPaws = hypot(left.x - leftPaw.x, left.y - leftPaw.y) > 0.04 ||
            hypot(right.x - rightPaw.x, right.y - rightPaw.y) > 0.04
        let keyEffect = pressed != heldKeys || hadFlashes || !keyFlashes.isEmpty || mouseButtons != buttons
        heldKeys = pressed
        leftPaw = left
        rightPaw = right
        mouseButtons = buttons
        currentTime = time
        if moving || movingPaws || keyEffect || decorationChanged {
            gaze = look
            eyelid = blink
            breathe = breath
            needsDisplay = true
        }
        return next.mood
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if let start = chatTypingStarted, let cloudPortrait {
            drawCloudChat(in: context, portrait: cloudPortrait, elapsed: CACurrentMediaTime() - start)
            return
        }
        if reaction.mood == .sleep {
            let fade = reducedMotion ? 1 : min(1, reaction.elapsed / 0.33)
            if fade < 1 {
                context.saveGState()
                context.setAlpha(1 - fade)
                drawDesk(context)
                context.restoreGState()
            }
            context.saveGState()
            context.setAlpha(fade)
            let duration = SleepingPetView.duration(for: sleepCostume) / 1000
            let progress = !SleepingPetView.playsCurlTransition || reducedMotion ? 1 : min(1, reaction.elapsed / duration)
            let rest = progress >= 1 && !reducedMotion
                ? SleepingPetView.breathingFrame(in: bounds, costume: sleepCostume, elapsed: reaction.elapsed)
                : bounds
            let breath = rest.minY - bounds.minY
            if let sleepCostume {
                SleepingPetView.drawFrame(progress, in: rest, costume: sleepCostume)
            } else if let cloudPortrait {
                let curl = progress * progress * (3 - 2 * progress)
                let art = NSRect(x: 12 - 5 * curl, y: 25 - 7 * curl + breath,
                                 width: 146 + 10 * curl, height: 146 - 30 * curl)
                cloudPortrait.draw(in: art, eyelid: max(0.10, 1 - 1.5 * curl))
            } else {
                SleepingPetView.drawFrame(progress, in: rest)
            }
            if progress == 1 {
                drawLabel("Zz", at: NSPoint(x: 133, y: 102 + breath), size: 13, color: Self.color(0x8672aa))
            }
            context.restoreGState()
            return
        }
        drawDesk(context)
    }

    private func drawDesk(_ context: CGContext) {
        defer { drawKeyFlashes() }

        func drawDeck() {
            context.saveGState()
            context.concatenate(keyboardTransform)
            drawKeyboard()
            context.restoreGState()
        }
        if let cloud = cloudPortrait {
            drawMouse()
            let pose = bodyTransform
            let deskToBody = pose.inverted()
            func localMotion(_ paw: NSPoint, from rest: NSPoint) -> NSPoint {
                let dx = paw.x - rest.x
                let dy = paw.y - rest.y
                let reach = min(1, hypot(dx, dy) / 10)
                let local = paw.applying(deskToBody)
                return NSPoint(x: dx + (local.x - paw.x) * reach, y: dy + (local.y - paw.y) * reach)
            }
            let leftMotion = localMotion(leftPaw, from: Self.leftRest)
            let rightMotion = localMotion(rightPaw, from: Self.rightRest)
            context.saveGState()
            context.concatenate(pose)
            cloud.drawAtWork(in: Self.cloudWorkBox,
                             gaze: gaze, eyelid: eyelid, leftMotion: leftMotion, rightMotion: rightMotion)
            context.restoreGState()
            drawDeck()
            drawMoodAccents(context)
            return
        }
        drawPortrait()
        drawMoodAccents(context)
        drawDeck()
        drawMouse()
        drawPaw(left: true, at: leftPaw)
        drawPaw(left: false, at: rightPaw)
        if let workingCostume {
            context.saveGState()
            context.concatenate(bodyTransform)
            if workingCostume.isCape {
                workingCostumeArt?.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
            } else {
                workingCostume.drawCuff(at: Self.kanshanLeftShoulder, left: true, in: context)
                workingCostume.drawCuff(at: Self.kanshanRightShoulder, left: false, in: context)
            }
            context.restoreGState()
        }
    }

    private func drawCloudChat(in context: CGContext, portrait: CloudPortrait, elapsed: TimeInterval) {
        let sit = chatReducedMotion ? 1 : Self.ease(0, 0.37, elapsed)
        let open = chatReducedMotion ? 1 : Self.ease(0.13, 0.48, elapsed)
        let typing = chatReducedMotion ? 0 : max(0, elapsed - 0.44).truncatingRemainder(dividingBy: 1.22)
        let left = Self.keyPressure(age: typing - 0.055) + Self.keyPressure(age: typing - 0.33)
            + Self.keyPressure(age: typing - 0.62)
        let right = Self.keyPressure(age: typing - 0.19) + Self.keyPressure(age: typing - 0.47)
            + Self.keyPressure(age: typing - 0.79)

        context.saveGState()
        if chatFacesLeft {
            context.translateBy(x: bounds.width, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        context.saveGState()
        let picture = NSRect(x: 12, y: 25 - sit * 11, width: 146, height: 146)
        NSBezierPath(rect: NSRect(x: 0, y: 51 * sit, width: bounds.width, height: bounds.height)).addClip()
        portrait.draw(in: picture, gaze: NSPoint(x: -0.09 * sit, y: -0.32 * sit), turnsHead: true)
        context.restoreGState()

        if open > 0 {
            context.saveGState()
            context.setAlpha(open)
            fill(NSRect(x: 47, y: 45, width: 76, height: 9), radius: 4.5, color: 0x9d8abd)
            drawCloudPaw(portrait, left: true,
                         shoulder: NSPoint(x: 67.5, y: 79 - 7 * sit),
                         target: NSPoint(x: 56.5 + 2.2 * left, y: 60 - 5.3 * left))
            drawCloudPaw(portrait, left: false,
                         shoulder: NSPoint(x: 109.5, y: 80 - 7 * sit),
                         target: NSPoint(x: 113.5 - 2.2 * right, y: 60 - 5.3 * right))
            let lid = NSRect(x: 62, y: 49, width: 46, height: 5 + 21 * open)
            NSGradient(starting: Self.color(0xa28bc5), ending: Self.color(0xc7b6e0))?
                .draw(in: NSBezierPath(roundedRect: lid, xRadius: 5, yRadius: 5), angle: 90)
            fill(NSRect(x: 82, y: lid.midY - 3, width: 6, height: 6), radius: 3, color: 0xf5eefb, alpha: 0.8 * open)
            fill(NSRect(x: 48, y: 43, width: 74, height: 6), radius: 3, color: 0x79669d)
            context.restoreGState()
        }
        context.restoreGState()
    }

    private func drawPortrait() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.concatenate(bodyTransform)
        if let kanshanOutfit, workingCostumeArt == nil {
            workingCostumeArt = workingCostume?.artwork(using: kanshanOutfit.portrait)
        }
        workingCostume?.drawHoodLining()
        context.saveGState()
        Self.coatOutline.addClip()
        if workingCostume?.coversTorso == true {
            Self.workShirtOpening.addClip()
        }
        let crop = Self.frontCrop
        let dest = NSRect(origin: Self.frontPoint(crop.minX, Self.sourceHeight - crop.minY),
                          size: NSSize(width: crop.width * Self.frontScale, height: crop.height * Self.frontScale))
        Self.portrait?.draw(in: dest, from: crop, operation: .sourceOver, fraction: 1,
                            respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        if reaction.mood == .impatient {
            for eye in Self.eyeCenters {
                let cheek = NSBezierPath(ovalIn: NSRect(x: eye.x - 6.7, y: eye.y - 12, width: 13.4, height: 6.5))
                NSGradient(starting: Self.color(0xef8d7c, alpha: 0.60), ending: Self.color(0xffb8a0, alpha: 0.03))?
                    .draw(in: cheek, relativeCenterPosition: .zero)
            }
        }
        if reaction.mood != .focus || hypot(gaze.x, gaze.y) > 0.015 || eyelid < 0.98 {
            drawEyes()
        }
        context.restoreGState()
        if workingCostume?.isCape == false {
            workingCostumeArt?.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        }
        context.restoreGState()
    }

    private var bodyTransform: CGAffineTransform {
        let wobble = reaction.mood == .dizzy && !reducedMotion ? sin(reaction.elapsed * 15) * 0.12 : 0
        let center = portraitCenter
        if cloudPortrait != nil {
            guard !reducedMotion else { return .identity }
            // Lean into the active hand using the already-smoothed paw positions.
            let leftPress = max(0, Self.leftRest.y - leftPaw.y)
            let rightPress = max(0, Self.rightRest.y - rightPaw.y)
            let mouseReach = min(0, leftPaw.x - Self.leftRest.x) * 0.08
            let weightShift = min(1.25, max(-1.25, (rightPress - leftPress) * 0.42 + mouseReach))
            let pressDip = min(1.55, max(leftPress, rightPress) * 0.60)
            return CGAffineTransform(translationX: center.x + 4.0 * gaze.x + weightShift,
                                     y: center.y + 2.6 * gaze.y + breathe - pressDip)
                .rotated(by: -0.065 * gaze.x - 0.009 * weightShift + wobble * 0.65)
                .translatedBy(x: -center.x, y: -center.y)
        }
        return CGAffineTransform(translationX: center.x + 5.1 * gaze.x,
                                 y: center.y + 3.1 * gaze.y + breathe)
            .rotated(by: -gaze.x * 0.078 + wobble)
            .scaledBy(x: 1 - 0.15 * abs(gaze.x), y: 1 - 0.05 * abs(gaze.y))
            .translatedBy(x: -center.x, y: -center.y)
    }

    private var portraitCenter: NSPoint {
        cloudPortrait == nil ? Self.faceCenter : NSPoint(x: 98, y: 110)
    }

    private func drawEyes() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        for (index, eye) in Self.eyeCenters.enumerated() {
            let left = index == 0
            let fillRect = NSRect(x: eye.x - 3.05, y: eye.y - 4.5, width: 6.1, height: 9)
            let skin = NSBezierPath(ovalIn: fillRect)
            NSGradient(starting: Self.color(left ? 0xfbf9fa : 0xe7e5e6),
                       ending: Self.color(left ? 0xfefcfd : 0xf0eeef))?.draw(in: skin, angle: 90)

            let x = eye.x + gaze.x * 4.75
            let y = eye.y + gaze.y * 4.7
            context.saveGState()
            context.translateBy(x: x, y: y)
            context.rotate(by: left ? -0.16 : 0.16)
            if reaction.mood == .dizzy {
                let spiral = NSBezierPath()
                spiral.move(to: .zero)
                for i in 1...25 {
                    let fraction = CGFloat(i) / 25
                    let angle = fraction * .pi * 3.6 + (reducedMotion ? 0 : reaction.elapsed * 3)
                    spiral.line(to: NSPoint(x: cos(angle) * 5.1 * fraction, y: sin(angle) * 5.1 * fraction))
                }
                spiral.lineWidth = 1.15
                spiral.lineCapStyle = .round
                Self.color(0x514475).setStroke()
                spiral.stroke()
                context.restoreGState()
                continue
            }
            let halfWidth = 1.98 * (1 + gaze.x * (left ? -0.20 : 0.20))
            let pupil = NSBezierPath(ovalIn: NSRect(x: -halfWidth, y: -3.16 * eyelid, width: halfWidth * 2, height: 6.32 * eyelid))
            NSGradient(starting: Self.color(0x161619), ending: Self.color(0x363638))?.draw(in: pupil, angle: 88)
            if eyelid > 0.46 {
                fill(.init(x: -0.65, y: 0.75 * eyelid, width: 0.85, height: 1.03), radius: 0.4, color: 0xffffff, alpha: 0.72)
            }
            if reaction.mood == .impatient {
                let brow = NSBezierPath()
                brow.move(to: NSPoint(x: -4, y: left ? 5.6 : 3.4))
                brow.line(to: NSPoint(x: 4, y: left ? 3.4 : 5.6))
                brow.lineWidth = 1.4
                brow.lineCapStyle = .round
                Self.color(0x48313d).setStroke()
                brow.stroke()
            }
            context.restoreGState()
        }
    }

    private func drawMoodAccents(_ context: CGContext) {
        let time = reducedMotion ? 0 : reaction.elapsed
        switch reaction.mood {
        case .music:
            context.saveGState()
            context.concatenate(bodyTransform)
            let band = NSBezierPath()
            band.move(to: NSPoint(x: 50, y: 136))
            band.curve(to: NSPoint(x: 118, y: 136), controlPoint1: NSPoint(x: 48, y: 172),
                       controlPoint2: NSPoint(x: 121, y: 172))
            band.lineWidth = 3.7
            Self.color(0x7960a5).setStroke()
            band.stroke()
            for x in [45.0, 112.0] {
                fill(NSRect(x: x, y: 125, width: 12, height: 19), radius: 5, color: 0x725aa0)
                fill(NSRect(x: x + 2.5, y: 127.5, width: 6.5, height: 13.5), radius: 3, color: 0xd1bce9)
            }
            context.restoreGState()
            drawLabel("♪", at: NSPoint(x: 32, y: 144 + sin(time * 3.6) * 5), size: 15, color: Self.color(0x8c6fbb))
            drawLabel("♫", at: NSPoint(x: 141, y: 154 + cos(time * 3.6) * 4), size: 13, color: Self.color(0x4e907d))
        case .dizzy:
            for index in 0..<3 {
                let phase = time * 6 + Double(index) * .pi * 2 / 3
                let point = NSPoint(x: 85 + cos(phase) * 56, y: 149 + sin(phase) * 13)
                drawLabel("✦", at: point, size: 11, color: Self.color(index == 1 ? 0xbd89df : 0xe7a23d))
            }
        case .impatient:
            drawLabel("💢", at: NSPoint(x: 131, y: 148), size: 13, color: Self.color(0xc35855))
        default: break
        }
    }

    private func drawKeyboard() {
        let shadow = NSBezierPath(ovalIn: NSRect(x: 18, y: 12, width: 134, height: 13))
        Self.color(0x302942, alpha: 0.15).setFill()
        shadow.fill()
        let shell = NSBezierPath()
        shell.move(to: NSPoint(x: 34, y: 69))
        shell.line(to: NSPoint(x: 136, y: 69))
        shell.line(to: NSPoint(x: 153, y: 25))
        shell.curve(to: NSPoint(x: 149, y: 16), controlPoint1: NSPoint(x: 154, y: 19), controlPoint2: NSPoint(x: 152, y: 16))
        shell.line(to: NSPoint(x: 21, y: 16))
        shell.curve(to: NSPoint(x: 17, y: 25), controlPoint1: NSPoint(x: 17, y: 16), controlPoint2: NSPoint(x: 16, y: 20))
        shell.close()
        Self.color(0x9f90be).setFill()
        shell.fill()

        let deck = NSBezierPath()
        deck.move(to: NSPoint(x: 37, y: 73))
        deck.line(to: NSPoint(x: 133, y: 73))
        deck.curve(to: NSPoint(x: 139, y: 69), controlPoint1: NSPoint(x: 136, y: 73), controlPoint2: NSPoint(x: 138, y: 72))
        deck.line(to: NSPoint(x: 151, y: 25))
        deck.curve(to: NSPoint(x: 148, y: 21), controlPoint1: NSPoint(x: 152, y: 23), controlPoint2: NSPoint(x: 151, y: 21))
        deck.line(to: NSPoint(x: 22, y: 21))
        deck.curve(to: NSPoint(x: 19, y: 25), controlPoint1: NSPoint(x: 19, y: 21), controlPoint2: NSPoint(x: 18, y: 23))
        deck.line(to: NSPoint(x: 31, y: 69))
        deck.curve(to: NSPoint(x: 37, y: 73), controlPoint1: NSPoint(x: 32, y: 72), controlPoint2: NSPoint(x: 34, y: 73))
        deck.close()
        NSGradient(starting: Self.color(0xf5f2fd), ending: Self.color(0xded5ef))?.draw(in: deck, angle: -90)
        Self.color(0xffffff, alpha: 0.70).setStroke()
        deck.lineWidth = 0.65
        deck.stroke()

        for key in Self.keys {
            let flash = keyFlashes[key.code].map { max(0, 1 - (currentTime - $0) / 0.23) } ?? 0
            let down = heldKeys.contains(key.code) ? 1 : flash
            let accent = [53, 49, 36].contains(key.code)
            fill(key.rect.offsetBy(dx: 0, dy: -1.03), radius: 1.25, color: accent ? 0x8eb6af : 0xa69abf)
            let cap = key.rect.offsetBy(dx: 0, dy: -down * 1.15)
            fill(cap, radius: 1.25, color: accent ? 0xccede4 : 0xfbf8ff)
            if down > 0 { fill(cap, radius: 1.25, color: 0x9b77e2, alpha: down * 0.90) }
            drawLabel(key.label, at: NSPoint(x: cap.midX, y: cap.midY), size: 3.7, color: Self.color(0x584c68), facingPet: true)
        }
    }

    private func drawMouse() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.concatenate(mouseTransform)
        defer { context.restoreGState() }
        let rect = NSRect(x: 15.5, y: 36, width: 21, height: 29)
        fill(rect.offsetBy(dx: 0, dy: -1.8), radius: 8, color: 0x9b8bb6)
        fill(rect, radius: 8, color: 0xf7f3fb)
        for (mask, x) in [(2, 17.4), (1, 27.1)] {
            let key = NSRect(x: x, y: 38.5, width: 7.6, height: 10.5)
            fill(key, radius: 2.8, color: mouseButtons & mask == 0 ? 0xdbece7 : 0x9773d5)
        }
        fill(.init(x: 24.8, y: 41.2, width: 2.3, height: 6), radius: 1.1, color: 0x776391)
    }

    private func drawPaw(left: Bool, at tip: NSPoint) {
        let root = left ? Self.kanshanLeftShoulder : Self.kanshanRightShoulder
        let shoulder = root.applying(bodyTransform)
        let limb = NSBezierPath()
        limb.move(to: shoulder)
        limb.curve(to: tip,
                   controlPoint1: NSPoint(x: shoulder.x + (left ? -8 : 8), y: shoulder.y - 16),
                   controlPoint2: NSPoint(x: tip.x + (left ? -5 : 5), y: tip.y + 9))
        limb.lineWidth = 7.1
        limb.lineCapStyle = .round
        Self.color(0x202129).setStroke()
        limb.stroke()
        let end = NSBezierPath(ovalIn: NSRect(x: tip.x - 4.8, y: tip.y - 3.2, width: 9.6, height: 6.4))
        NSGradient(starting: Self.color(0x4c4b53), ending: Self.color(0x1d1d23))?.draw(in: end, angle: -90)
    }

    private func drawCloudPaw(_ portrait: CloudPortrait, left: Bool, shoulder: NSPoint, target: NSPoint) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let reachBeyondRest = max(0, hypot(target.x - shoulder.x, target.y - shoulder.y) - 19)
        let shift = min(0.36, reachBeyondRest / 73)
        let root = NSPoint(x: shoulder.x + (target.x - shoulder.x) * shift,
                           y: shoulder.y + (target.y - shoulder.y) * shift)
        let dx = target.x - root.x
        let dy = target.y - root.y
        let reach = max(5, hypot(dx, dy))
        let angle = atan2(dy, dx) - .pi / 2
        let bend: CGFloat = left ? -2 : 2
        let side = left ? 0 : 1
        let sleeve = portrait.sleeves[side]
        let wool = portrait.paws[side]
        context.saveGState()
        context.translateBy(x: root.x, y: root.y)
        context.rotate(by: angle)

        let mitt = NSBezierPath(ovalIn: NSRect(x: -5.0, y: reach - 5.0, width: 10, height: 9))
        NSGradient(starting: wool.highlight(withLevel: 0.23) ?? wool, ending: wool.shadow(withLevel: 0.24) ?? wool)?
            .draw(in: mitt, relativeCenterPosition: NSPoint(x: -0.3, y: -0.2))

        let armLength = max(2.6, reach - 2.7)
        let arm = NSBezierPath()
        arm.move(to: NSPoint(x: -5.8, y: -7.0))
        arm.curve(to: NSPoint(x: -4.65, y: armLength), controlPoint1: NSPoint(x: -6.9 + bend, y: armLength * 0.20),
                  controlPoint2: NSPoint(x: -6.0 + bend, y: armLength * 0.74))
        arm.curve(to: NSPoint(x: 4.65, y: armLength), controlPoint1: NSPoint(x: -3, y: armLength + 2.0),
                  controlPoint2: NSPoint(x: 3, y: armLength + 2.0))
        arm.curve(to: NSPoint(x: 5.8, y: -7.0), controlPoint1: NSPoint(x: 5.7 + bend, y: armLength * 0.78),
                  controlPoint2: NSPoint(x: 6.9 + bend, y: armLength * 0.20))
        arm.close()
        let lit = sleeve.highlight(withLevel: 0.095) ?? sleeve
        let hem = sleeve.shadow(withLevel: 0.19) ?? sleeve
        NSGradient(colors: [sleeve.withAlphaComponent(0), sleeve.withAlphaComponent(0.64), lit, hem],
                   atLocations: [0, 0.27, 0.66, 1], colorSpace: .sRGB)?.draw(in: arm, angle: 90)
        context.restoreGState()
    }

    private func drawKeyFlashes() {
        let keyboard = keyboardTransform
        let startY = cloudPortrait == nil ? 59 : Self.keyboardRearEdge.applying(keyboard).y + 6
        let recent = Self.keys.filter { keyFlashes[$0.code] != nil }.sorted {
            keyFlashes[$0.code, default: 0] > keyFlashes[$1.code, default: 0]
        }
        for key in recent.prefix(4).reversed() {
            let progress = min(1, (currentTime - keyFlashes[key.code, default: currentTime]) / 0.52)
            let opacity = 1 - progress * progress
            let center = key.center.applying(keyboard)
            let x = center.x
            let y = max(startY, center.y + 10) + 27 * progress
            let rect = NSRect(x: x - 6, y: y - 5.5, width: 12, height: 11)
            fill(rect.offsetBy(dx: 0, dy: -1), radius: 3, color: 0x9f86ca, alpha: opacity)
            fill(rect, radius: 3, color: 0xfffaff, alpha: opacity)
            drawLabel(key.label, at: NSPoint(x: x, y: y), size: 7.75, color: Self.color(0x53436e, alpha: opacity))
        }
    }

    private func drawLabel(_ label: String, at point: NSPoint, size: CGFloat, color: NSColor, facingPet: Bool = false) {
        let text = NSAttributedString(string: label, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: .semibold),
            .foregroundColor: color,
        ])
        let bounds = text.size()
        guard facingPet, let context = NSGraphicsContext.current?.cgContext else {
            text.draw(at: NSPoint(x: point.x - bounds.width / 2, y: point.y - bounds.height / 2))
            return
        }
        context.saveGState()
        context.translateBy(x: point.x, y: point.y)
        context.rotate(by: .pi)
        text.draw(at: NSPoint(x: -bounds.width / 2, y: -bounds.height / 2))
        context.restoreGState()
    }

    private func fill(_ rect: NSRect, radius: CGFloat, color: UInt32, alpha: CGFloat = 1) {
        Self.color(color, alpha: alpha).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }

    private static func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
}
