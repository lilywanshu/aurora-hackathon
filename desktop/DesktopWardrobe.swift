import AppKit

enum WindowScene: String, Codable, CaseIterable {
    case auto, sunrise, day, noon, sunset, night, sunny, cloudy, rain

    var title: String {
        switch self {
        case .auto: return "跟随属地天气"
        case .sunrise: return "日出"
        case .day: return "白天"
        case .noon: return "正午"
        case .sunset: return "日落"
        case .night: return "夜晚"
        case .sunny: return "晴天"
        case .cloudy: return "多云"
        case .rain: return "雨天"
        }
    }
}

struct DesktopLook: Codable, Equatable {
    enum Companion: String, Codable, CaseIterable {
        case kanshan, cloud
        var name: String { self == .cloud ? "团云" : "刘看山" }
    }

    var companion: Companion = .kanshan
    var outfit = "classic"
    var room = false
    var windowScene: WindowScene?
    var weatherPlace: String?

    var usesOriginalAnimation: Bool { companion == .kanshan && outfit == "classic" }
    var sleepCostume: String? {
        if companion == .kanshan && outfit == "classic" { return nil }
        return "\(companion.rawValue)-\(outfit)"
    }

    func applying(_ patch: DesktopLookPatch) -> Self {
        DesktopLook(companion: patch.companion ?? companion, outfit: patch.outfit ?? outfit,
                    room: patch.room ?? room, windowScene: patch.windowScene ?? windowScene,
                    weatherPlace: patch.weatherPlace ?? weatherPlace)
    }

    func wearingRaincoat(_ raining: Bool) -> Self {
        raining && room ? applying(DesktopLookPatch(outfit: "raincoat")) : self
    }

    static func image(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "webp", subdirectory: "wardrobe")
            .flatMap { NSImage(contentsOf: $0) }
    }
}

struct DesktopLookPatch: Codable, Equatable {
    var companion: DesktopLook.Companion?
    var outfit: String?
    var room: Bool?
    var windowScene: WindowScene?
    var weatherPlace: String?

    mutating func merge(_ change: Self) {
        companion = change.companion ?? companion
        outfit = change.outfit ?? outfit
        room = change.room ?? room
        windowScene = change.windowScene ?? windowScene
        weatherPlace = change.weatherPlace ?? weatherPlace
    }

    mutating func acknowledge(_ sent: Self) {
        if companion == sent.companion { companion = nil }
        if outfit == sent.outfit { outfit = nil }
        if room == sent.room { room = nil }
        if windowScene == sent.windowScene { windowScene = nil }
        if weatherPlace == sent.weatherPlace { weatherPlace = nil }
    }
}

@MainActor
final class DesktopWardrobe {
    private let endpoint: URL
    private let cacheKey = "desktopAppearance"
    private let pendingKey = "desktopAppearancePending"
    private var confirmed = DesktopLook()
    private var pending = DesktopLookPatch()
    private var loading = false
    var onChange: (() -> Void)?

    var look: DesktopLook { confirmed.applying(pending) }

    init(base: URL) {
        endpoint = base.appending(path: "api/appearance")
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: cacheKey),
           let saved = try? JSONDecoder().decode(DesktopLook.self, from: data) { confirmed = saved }
        if let data = defaults.data(forKey: pendingKey),
           let saved = try? JSONDecoder().decode(DesktopLookPatch.self, from: data) { pending = saved }
    }

    func change(_ patch: DesktopLookPatch) {
        pending.merge(patch)
        save()
        onChange?()
        Task { await refresh() }
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        let sent = pending
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2.8)
        if sent != DesktopLookPatch() {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(sent)
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let result = try? JSONDecoder().decode(DesktopLook.self, from: data) else { return }
        let before = look
        confirmed = result
        pending.acknowledge(sent)
        if look.weatherPlace == nil,
           let legacy = UserDefaults.standard.string(forKey: "companionWeatherCity"), legacy != "auto" {
            pending.weatherPlace = legacy
        }
        save()
        if look != before { onChange?() }
    }

    private func save() {
        let defaults = UserDefaults.standard
        let encoder = JSONEncoder()
        defaults.set(try? encoder.encode(confirmed), forKey: cacheKey)
        defaults.set(try? encoder.encode(pending), forKey: pendingKey)
    }
}

struct WindowSky: Decodable, Equatable {
    let kind: WindowScene
    let dark: Bool

    static func localTime(_ now: Date = Date()) -> Self {
        switch Calendar.current.component(.hour, from: now) {
        case 6: return .init(kind: .sunrise, dark: false)
        case 11..<14: return .init(kind: .noon, dark: false)
        case 17..<19: return .init(kind: .sunset, dark: false)
        case 7..<17: return .init(kind: .day, dark: false)
        default: return .init(kind: .night, dark: true)
        }
    }
}

@MainActor
final class DesktopRoom: NSView {
    private struct Daily: Decodable { let window: WindowSky? }
    private let texture = DesktopLook.image("scene-dorm")
    private var scene = WindowScene.auto
    private var sky = WindowSky.localTime()
    private var place = "auto"
    private var forecast: WindowSky?
    private var forecastDate = Date.distantPast
    private var nextCheck = Date.distantPast
    private var loading = false
    private var rainTimer: Timer?
    private var rainStartedAt: TimeInterval?
    var raining: Bool { sky.kind == .rain }
    var onRainChange: (() -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let notifications = NotificationCenter.default
        let workspaceNotifications = NSWorkspace.shared.notificationCenter
        notifications.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        workspaceNotifications.removeObserver(self, name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        if let window {
            notifications.addObserver(self, selector: #selector(updateRainAnimation),
                                      name: NSWindow.didChangeOcclusionStateNotification, object: window)
            workspaceNotifications.addObserver(self, selector: #selector(updateRainAnimation),
                                               name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        }
        updateRainAnimation()
    }

    func show(_ look: DesktopLook) {
        if isHidden && look.room { nextCheck = .distantPast }
        isHidden = !look.room
        let selection = look.windowScene ?? .auto
        if selection != scene && selection == .auto { nextCheck = .distantPast }
        scene = selection
        let city = look.weatherPlace ?? UserDefaults.standard.string(forKey: "companionWeatherCity") ?? "auto"
        if city != place {
            place = city
            forecast = nil
            nextCheck = .distantPast
        }
        updateSky()
    }

    func refreshWeather(base: URL) async {
        guard !isHidden, scene == .auto else { return }
        let city = place
        let wasRaining = raining
        updateSky()
        if raining != wasRaining { onRainChange?() }
        guard !loading, Date() >= nextCheck else { return }
        loading = true
        defer { loading = false }
        nextCheck = Date().addingTimeInterval(180)
        var url = URLComponents(url: base.appending(path: "api/daily"), resolvingAgainstBaseURL: false)!
        url.queryItems = [URLQueryItem(name: "kind", value: "outfit"), URLQueryItem(name: "place", value: city)]
        let request = URLRequest(url: url.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 11)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let weather = (try? JSONDecoder().decode(Daily.self, from: data))?.window else {
            if city == place { nextCheck = Date().addingTimeInterval(90) }
            return
        }
        guard city == place else { return }
        let previouslyRaining = raining
        forecast = weather
        forecastDate = Date()
        updateSky()
        if raining != previouslyRaining { onRainChange?() }
    }

    private func updateSky() {
        let conditions = Date().timeIntervalSince(forecastDate) < 1800 ? forecast : nil
        let next = scene == .auto ? conditions ?? WindowSky.localTime() : WindowSky(kind: scene, dark: scene == .night)
        if next != sky {
            sky = next
            needsDisplay = true
        }
        updateRainAnimation()
    }

    private var glassBounds: NSRect {
        bounds.insetBy(dx: 15, dy: 6).divided(atDistance: 44, from: .minYEdge).remainder
    }

    @objc private func updateRainAnimation(_ notification: Notification? = nil) {
        let visible = window?.occlusionState.contains(.visible) == true && !isHiddenOrHasHiddenAncestor
        guard raining, visible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            if rainTimer != nil {
                rainTimer?.invalidate()
                rainTimer = nil
                rainStartedAt = nil
                setNeedsDisplay(glassBounds)
            }
            return
        }
        guard rainTimer == nil else { return }
        rainStartedAt = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                if let self { self.setNeedsDisplay(self.glassBounds) }
                else { timer.invalidate() }
            }
        }
        timer.tolerance = 0.005
        rainTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let frame = bounds.insetBy(dx: 5, dy: 6)
        let shell = NSBezierPath(roundedRect: frame, xRadius: 21, yRadius: 21)
        context.saveGState()
        shell.addClip()
        paint(frame, color: sky.dark ? 0x594867 : 0xf2dfca)
        texture?.draw(in: frame, from: .zero, operation: .sourceOver, fraction: sky.dark ? 0.34 : 0.61,
                      respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        paint(frame, color: sky.dark ? 0x2b304f : sky.kind == .sunset ? 0xf8ad81 : 0xffeed8, opacity: 0.26)

        let glass = glassBounds
        let opener = NSBezierPath(roundedRect: glass, xRadius: 14, yRadius: 14)
        let colors: (UInt32, UInt32)
        switch sky.kind {
        case .night: colors = (0x4e6089, 0x222951)
        case .rain: colors = sky.dark ? (0x60748a, 0x29354f) : (0xadbecb, 0x657b99)
        case .sunrise: colors = (0xffd4ad, 0xa0aacd)
        case .sunset: colors = (0xf3a27e, 0x9876af)
        case .noon: colors = (0xe7f6fb, 0x6ab9ec)
        case .sunny: colors = (0xccefff, 0x63b1e4)
        case .cloudy: colors = (0xd7e0e9, 0x8e9db8)
        case .auto, .day: colors = (0xdceee5, 0x8fbfdf)
        }
        context.saveGState()
        opener.addClip()
        NSGradient(starting: color(colors.0), ending: color(colors.1))?.draw(in: glass, angle: 90)
        drawOutside(glass)
        context.restoreGState()
        let trim: UInt32 = sky.dark ? 0xa48ca9 : 0xfff1dd
        color(trim).setStroke()
        opener.lineWidth = 4
        opener.stroke()
        paint(NSRect(x: glass.midX - 1.5, y: glass.minY, width: 3, height: glass.height), color: trim, opacity: 0.74)
        paint(NSRect(x: glass.minX - 4, y: glass.minY - 5, width: glass.width + 8, height: 8), color: trim, radius: 4)
        context.restoreGState()
        color(sky.dark ? 0xb9a4bc : 0xe4cebd, 0.85).setStroke()
        shell.lineWidth = 1
        shell.stroke()
    }

    private func drawOutside(_ glass: NSRect) {
        switch sky.kind {
        case .rain:
            drawClouds(in: glass, overcast: true)
            let elapsed = rainStartedAt.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0
            drawRain(on: glass, elapsed: elapsed)
        case .night:
            for i in 0..<13 {
                let size = CGFloat(i % 3) * 0.7 + 1
                paint(NSRect(x: glass.minX + CGFloat((i * 23 + 9) % 133),
                             y: glass.minY + CGFloat((i * 17 + 12) % 113), width: size, height: size),
                      color: 0xffefd3, opacity: 0.76, radius: size / 2)
            }
            let moon = NSRect(x: glass.maxX - 42, y: glass.maxY - 38, width: 19, height: 19)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(ovalIn: moon).addClip()
            let crescent = NSBezierPath(ovalIn: moon)
            crescent.append(NSBezierPath(ovalIn: moon.offsetBy(dx: 5, dy: 4)))
            crescent.windingRule = .evenOdd
            color(0xffedc4).setFill()
            crescent.fill()
            NSGraphicsContext.restoreGraphicsState()
        case .cloudy:
            drawClouds(in: glass, overcast: true)
        case .auto, .day, .noon, .sunny, .sunrise, .sunset:
            let lowSun = sky.kind == .sunrise || sky.kind == .sunset
            let x = sky.kind == .sunrise ? glass.minX + 29 : sky.kind == .noon ? glass.midX + 9 : glass.maxX - 34
            let y = lowSun ? glass.minY + 23 : glass.maxY - (sky.kind == .noon ? 22 : 40)
            paint(NSRect(x: x - 11, y: y - 11, width: 22, height: 22),
                  color: sky.kind == .sunset ? 0xffe3a0 : 0xfff2bb, opacity: 0.95, radius: 11)
            if sky.kind != .sunny { drawClouds(in: glass, overcast: false) }
        }
    }

    private func drawClouds(in glass: NSRect, overcast: Bool) {
        let cloudColor: UInt32 = overcast ? 0xe8edf5 : 0xfff4eb
        for i in 0..<(overcast ? 5 : 3) {
            let width: CGFloat = overcast ? CGFloat(47 + (i % 3) * 11) : 31
            let height: CGFloat = overcast ? CGFloat(13 + (i % 3) * 3) : 10
            let x = glass.minX + CGFloat((i * 16 + 8) % 73)
            let y = glass.maxY - CGFloat(48 - (i % 2) * 8 + (i / 3) * 17)
            paint(NSRect(x: x, y: y, width: width, height: height), color: cloudColor,
                  opacity: raining ? 0.22 : overcast ? 0.60 : 0.37, radius: height / 2)
        }
    }

    private func drawRain(on glass: NSRect, elapsed: TimeInterval) {
        for index in 0..<13 {
            let x = glass.minX + glass.width * CGFloat((index * 37 + 11) % 97) / 97
            let y = glass.minY + glass.height * CGFloat((index * 53 + 21) % 101) / 101
            let size = CGFloat(9 + index % 4 * 4) / 10
            paint(NSRect(x: x, y: y, width: size, height: size * 1.24),
                  color: 0xe8f9fc, opacity: 0.28, radius: size / 2)
        }

        for index in 0..<16 {
            let duration = 4.1 + Double((index * 23) % 11) * 0.39
            let offset = Double((index * 31 + 8) % 101) / 101
            let phase = (elapsed / duration + offset).truncatingRemainder(dividingBy: 1)
            let fade = min(1, phase * 8, (1 - phase) * 9)
            let dropWidth = CGFloat(12 + (index * 7) % 12) / 10
            let length = CGFloat(6 + (index * 5) % 11)
            let lane = CGFloat((index * 41 + 13) % 101) / 101
            let x = glass.minX + 5 + lane * (glass.width - 10) + sin(phase * 7 + Double(index)) * 1.1
            let y = glass.maxY + 3 - (glass.height + length + 6) * phase * (0.83 + phase * 0.17)

            let trail = NSBezierPath()
            trail.move(to: NSPoint(x: x + 1.1, y: y + length))
            trail.curve(to: NSPoint(x: x, y: y + 1),
                        controlPoint1: NSPoint(x: x + 1.3, y: y + length * 0.65),
                        controlPoint2: NSPoint(x: x - 0.35, y: y + 4))
            trail.lineWidth = dropWidth * 0.49
            trail.lineCapStyle = .round
            color(0xe6fbff, fade * 0.39).setStroke()
            trail.stroke()
            paint(NSRect(x: x - dropWidth / 2, y: y - 1.5, width: dropWidth, height: dropWidth * 1.7),
                  color: 0xf1fbff, opacity: fade * 0.69, radius: dropWidth / 2)
        }
    }

    private func paint(_ rect: NSRect, color hex: UInt32, opacity: Double = 1, radius: CGFloat = 0) {
        color(hex, opacity).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }

    private func color(_ hex: UInt32, _ opacity: Double = 1) -> NSColor {
        NSColor(srgbRed: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                blue: Double(hex & 255) / 255, alpha: opacity)
    }
}
