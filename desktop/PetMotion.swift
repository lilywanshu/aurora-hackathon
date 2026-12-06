import AppKit
import ImageIO

private enum SleepFrames {
    private static let width = 255
    private static let height = 258
    private static let columns = 15
    private static let supportedRows = [9, 10, 12]
    private final class Animation {
        let frames: [CGImage]

        init(_ frames: [CGImage]) {
            self.frames = frames
        }
    }
    private static let costumes: NSCache<NSString, Animation> = {
        let cache = NSCache<NSString, Animation>()
        cache.countLimit = 2
        return cache
    }()
    private static let restingImages = NSCache<NSString, CGImage>()
    static let images: [CGImage] = {
        let build = Bundle.main.bundleURL.deletingLastPathComponent()
        let desktop = build.deletingLastPathComponent()
        var candidates = [Bundle.main.url(forResource: "kanshan-sleep-motion", withExtension: "png")]
        // Local artwork edits can be previewed without signing the development app again.
        if build.lastPathComponent == "build", desktop.lastPathComponent == "desktop" {
            candidates.insert(desktop.deletingLastPathComponent().appendingPathComponent("demo/assets/kanshan-sleep-motion.png"), at: 0)
        }
        return candidates.compactMap({ $0 }).lazy.compactMap(load).first?.frames ?? []
    }()

    static func costume(_ key: String) -> [CGImage]? {
        let cacheKey = key as NSString
        if let cached = costumes.object(forKey: cacheKey) { return cached.frames }
        guard let url = Bundle.main.url(forResource: key, withExtension: "png", subdirectory: "sleep-wardrobe"),
              let animation = load(url) else { return nil }
        costumes.setObject(animation, forKey: cacheKey)
        return animation.frames
    }

    static func resting(_ costume: String?) -> CGImage? {
        let name = costume ?? "kanshan-classic"
        let key = name as NSString
        if let stored = restingImages.object(forKey: key) { return stored }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "resting"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        restingImages.setObject(image, forKey: key)
        return image
    }

    private static func load(_ url: URL) -> Animation? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              image.width == width * columns,
              image.height.isMultiple(of: height), supportedRows.contains(image.height / height) else { return nil }
        let count = image.height / height * columns
        let frames = (0..<count).compactMap { index in
            image.cropping(to: CGRect(x: index % columns * width, y: index / columns * height, width: width, height: height))
        }
        return frames.count == count ? Animation(frames) : nil
    }
}

final class SleepingPetView: NSView {
    // Keep the authored frames available for a future update.
    static let playsCurlTransition = false
    private var breathingSince: TimeInterval?
    private var breathingTimer: Timer?
    static let duration = 2_500.0
    static func duration(for costume: String?) -> TimeInterval {
        switch costume {
        case "cloud-halloween", "cloud-classic": return 2_250
        default: return duration
        }
    }

    nonisolated static func prepareFrames(costume: String? = nil) {
        DispatchQueue.global(qos: .userInitiated).async {
            if !playsCurlTransition && SleepFrames.resting(costume) != nil { return }
            if let costume { _ = SleepFrames.costume(costume) }
            else { _ = SleepFrames.images }
        }
    }

    var costume: String? { didSet { if oldValue != costume { needsDisplay = true } } }
    var progress: CGFloat = 1 {
        didSet { if oldValue != progress { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        let frame = breathingSince.map {
            Self.breathingFrame(in: bounds, costume: costume, elapsed: CACurrentMediaTime() - $0)
        } ?? bounds
        Self.drawFrame(progress, in: frame, costume: costume)
    }

    func setBreathing(_ enabled: Bool) {
        guard enabled else {
            guard let breathingTimer else { return }
            breathingTimer.invalidate()
            self.breathingTimer = nil
            breathingSince = nil
            needsDisplay = true
            return
        }
        guard breathingTimer == nil else { return }
        breathingSince = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                if self.window?.occlusionState.contains(.visible) == true && !self.isHiddenOrHasHiddenAncestor {
                    self.needsDisplay = true
                }
            }
        }
        timer.tolerance = 0.005
        breathingTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        needsDisplay = true
    }

    static func breathingFrame(in bounds: NSRect, costume: String?, elapsed: TimeInterval) -> NSRect {
        let inhale = CGFloat((1 - cos(elapsed * 2 * .pi / 3.6)) * 0.5)
        let cloud = costume?.hasPrefix("cloud-") == true
        let float = inhale * (cloud ? 3.0 : 2.5)
        let stretch = inhale * 0.016
        let bottomPadding = bounds.height * (cloud ? 0.215 : 0.19)
        return NSRect(x: bounds.minX, y: bounds.minY + float - bottomPadding * stretch,
                      width: bounds.width, height: bounds.height * (1 + stretch))
    }

    static func drawFrame(_ progress: CGFloat, in rect: NSRect, costume: String? = nil) {
        if progress >= 1, let still = SleepFrames.resting(costume) {
            NSGraphicsContext.current?.cgContext.draw(still, in: rect)
            return
        }
        let frames = costume.flatMap(SleepFrames.costume) ?? SleepFrames.images
        guard !frames.isEmpty else { return }
        let index = min(frames.count - 1, max(0, Int(progress * CGFloat(frames.count))))
        NSGraphicsContext.current?.cgContext.draw(frames[index], in: rect)
    }
}

enum WorkMood: Equatable {
    case focus, dizzy, impatient, music, sleep

    var accessibility: String {
        switch self {
        case .focus: return "正在陪你学习"
        case .dizzy: return "转得有点晕"
        case .impatient: return "打字太快，鼓着脸抗议"
        case .music: return "正在戴耳机听歌"
        case .sleep: return "学习间隙睡着了"
        }
    }
}

struct WorkReaction {
    let mood: WorkMood
    let elapsed: TimeInterval

    static let focused = WorkReaction(mood: .focus, elapsed: 0)
}

struct WorkReactions {
    private var lastInput: TimeInterval?
    private var burst: [(time: TimeInterval, count: Int)] = []
    private var reaction: (mood: WorkMood, started: TimeInterval, ends: TimeInterval)?
    private var reactAfter: TimeInterval = 0
    private var orbit = PointerOrbit()

    mutating func wake(at time: TimeInterval) {
        lastInput = time
        orbit = PointerOrbit()
    }

    mutating func update(pointer: NSPoint, presses: Int, typing: Bool, secure: Bool, time: TimeInterval) -> WorkReaction {
        if typing || secure || lastInput == nil { lastInput = time }
        if secure { burst.removeAll() }
        let idle = time - (lastInput ?? time)
        if idle >= 120 {
            orbit = PointerOrbit()
            return WorkReaction(mood: .sleep, elapsed: idle - 120)
        }

        if presses > 0 {
            burst.removeAll { time - $0.time > 1.4 }
            burst.append((time, presses))
            if time >= reactAfter && burst.reduce(0, { $0 + $1.count }) >= 12 {
                react(.impatient, at: time, duration: 1.8)
            }
        } else if !burst.isEmpty && time - burst[burst.count - 1].time > 1.4 {
            burst.removeAll()
        }

        if time >= reactAfter && orbit.move(pointer, time: time) {
            react(.dizzy, at: time, duration: 2.3)
        }
        if let reaction, time < reaction.ends {
            return WorkReaction(mood: reaction.mood, elapsed: time - reaction.started)
        }
        return idle >= 60 ? WorkReaction(mood: .music, elapsed: idle - 60) : .focused
    }

    private mutating func react(_ mood: WorkMood, at time: TimeInterval, duration: TimeInterval) {
        reaction = (mood, time, time + duration)
        reactAfter = time + duration + 2
        orbit = PointerOrbit()
        burst.removeAll()
    }
}

private struct PointerOrbit {
    private var angle: CGFloat?
    private var started: TimeInterval = 0
    private var lastMove: TimeInterval = 0
    private var sweep: CGFloat = 0

    mutating func move(_ offset: NSPoint, time: TimeInterval) -> Bool {
        let radius = hypot(offset.x, offset.y)
        guard (24...190).contains(radius) else { self = PointerOrbit(); return false }
        let current = atan2(offset.y, offset.x)
        guard let angle, time - lastMove < 0.8, time - started < 9 else {
            begin(current, at: time)
            return false
        }
        let delta = atan2(sin(current - angle), cos(current - angle))
        guard abs(delta) >= 0.025 else { return false }
        guard abs(delta) < 0.8 else { begin(current, at: time); return false }
        sweep += delta
        self.angle = current
        lastMove = time
        return abs(sweep) >= .pi * 4
    }

    private mutating func begin(_ angle: CGFloat, at time: TimeInterval) {
        self.angle = angle
        started = time
        lastMove = time
        sweep = 0
    }
}

struct PetShake {
    private var anchor: NSPoint
    private var direction: CGFloat = 0
    private var horizontal: Bool?
    private var turnTime: TimeInterval = 0
    private var turns = 0

    init(at point: NSPoint) { anchor = point }

    mutating func moved(to point: NSPoint, at time: TimeInterval) -> Bool {
        if time - turnTime > 0.55 {
            turns = 0
            direction = 0
            horizontal = nil
        }
        let dx = point.x - anchor.x
        let dy = point.y - anchor.y
        let alongX = horizontal ?? (abs(dx) >= abs(dy))
        let delta = alongX ? dx : dy
        guard abs(delta) >= 14 else { return false }
        anchor = point
        horizontal = alongX
        let sign: CGFloat = delta > 0 ? 1 : -1
        if direction != 0 && sign != direction { turns += 1 }
        direction = sign
        turnTime = time
        return turns >= 2
    }
}
