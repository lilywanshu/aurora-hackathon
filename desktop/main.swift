import AppKit
import Carbon

struct PetSnapshot: Codable, Equatable {
    private static let idleDelay = 30_000.0
    private static let automaticNapDuration = 35_000.0
    private static let idlePoses = ["hello", "eating", "play", "drowsy", "thinking", "wander", "sleep"]
    var pose = "idle"
    var snacks = 0
    var plays = 0
    var catches = 0
    var revision = 0
    var lastAction: String? = nil
    var expiresAt: Double? = nil
    var sleepStartedAt: Double? = nil
    var idleUntil: Double? = nil
    var lastIdlePose: String? = nil

    func settled(at now: Double = Date().timeIntervalSince1970 * 1000) -> PetSnapshot {
        if pose == "sleep", lastAction == "auto" {
            let wakeAt = expiresAt ?? ((sleepStartedAt ?? now) + Self.automaticNapDuration)
            var next = self
            next.expiresAt = wakeAt
            if wakeAt <= now {
                next.pose = "hello"
                next.sleepStartedAt = nil
                next.expiresAt = now + PetAppearance.wakeDuration
                next.revision += 1
            }
            return next
        }
        guard let expiresAt, expiresAt <= now else { return self }
        var next = self
        next.pose = "idle"
        next.expiresAt = nil
        next.idleUntil = expiresAt + Self.idleDelay
        next.revision += 1
        return next
    }

    func advancedOffline() -> PetSnapshot {
        let now = Date().timeIntervalSince1970 * 1000
        var next = settled(at: now)
        guard next.pose == "idle" else { return next }
        guard let idleUntil = next.idleUntil else {
            next.idleUntil = now + Self.idleDelay
            return next
        }
        guard idleUntil <= now else { return next }
        next.pose = Self.idlePoses.filter { $0 != lastIdlePose }.randomElement() ?? "wander"
        next.lastAction = "auto"
        next.lastIdlePose = next.pose
        let duration = next.pose == "sleep" ? Self.automaticNapDuration : PetAppearance.durations[next.pose]
        next.expiresAt = duration.map { now + $0 }
        next.sleepStartedAt = next.pose == "sleep" ? now : nil
        next.idleUntil = nil
        next.revision += 1
        return next
    }
}

struct PetAppearance {
    let asset: String
    let label: String
    let symbol: String

    static let wakeDuration = 4000.0
    static let durations = ["hello": wakeDuration, "eating": 1400.0, "play": 4000.0, "drowsy": 5000.0, "thinking": 6000.0, "wander": 3000.0]
    static let poses: [String: PetAppearance] = [
        "idle": .init(asset: "idle", label: "看山在旁边", symbol: ""),
        "hello": .init(asset: "hello", label: "醒来啦", symbol: ""),
        "eating": .init(asset: "idle", label: "吃小鱼干", symbol: ""),
        "play": .init(asset: "ball", label: "在玩球", symbol: ""),
        "sleep": .init(asset: "sleep-curled", label: "蜷起来睡着了", symbol: "Zzz"),
        "drowsy": .init(asset: "nap", label: "有点困", symbol: "z"),
        "thinking": .init(asset: "think-once", label: "正在想事情", symbol: "…"),
        "wander": .init(asset: "wander", label: "到处看看", symbol: "")
    ]
}

@MainActor
final class BuddyView: NSView {
    let artwork = NSImageView()
    let symbol = NSTextField(labelWithString: "")
    let room = DesktopRoom(frame: NSRect(x: 0, y: 0, width: 170, height: 172))
    private let body = NSView(frame: NSRect(x: 0, y: 0, width: 170, height: 172))
    private let artworkMount = NSView(frame: NSRect(x: 12, y: 25, width: 146, height: 146))
    private let sleepingPet = SleepingPetView(frame: NSRect(x: 0, y: 0, width: 170, height: 172))
    private let workingPet = WorkingPetView(frame: NSRect(x: 0, y: 0, width: 170, height: 172))
    private let cloudPet = CloudActivityView(frame: NSRect(x: 0, y: 0, width: 170, height: 172))
    private let fish = NSTextField(labelWithString: "🐟")
    private let laptop = NSImageView()
    var onTap: (() -> Void)?
    var onShake: (() -> Void)?
    var onMove: (() -> Void)?
    var onMenu: ((NSEvent, NSView) -> Void)?
    private var pressPosition = NSPoint.zero
    private var windowStart = NSPoint.zero
    private var dragging = false
    private var shake = PetShake(at: .zero)
    private var shook = false
    private var lastDragPosition = NSPoint.zero
    private var dragTilt = CGFloat.zero
    private var chatFacingLeft = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        room.isHidden = true
        addSubview(room)
        body.wantsLayer = true
        addSubview(body)
        sleepingPet.isHidden = true
        sleepingPet.wantsLayer = true
        body.addSubview(sleepingPet)
        workingPet.isHidden = true
        workingPet.wantsLayer = true
        body.addSubview(workingPet)
        cloudPet.isHidden = true
        body.addSubview(cloudPet)
        artworkMount.wantsLayer = true
        artwork.frame = artworkMount.bounds
        artwork.imageScaling = .scaleProportionallyUpOrDown
        artwork.animates = true
        artwork.wantsLayer = true
        artworkMount.addSubview(artwork)
        laptop.frame = NSRect(x: 41, y: 9, width: 65, height: 44)
        laptop.image = Self.wardrobeLaptop()
        laptop.isHidden = true
        artworkMount.addSubview(laptop)
        body.addSubview(artworkMount)

        symbol.frame = NSRect(x: 122, y: 104, width: 47, height: 31)
        symbol.font = .systemFont(ofSize: 18, weight: .bold)
        symbol.textColor = NSColor(srgbRed: 0.27, green: 0.19, blue: 0.40, alpha: 1)
        body.addSubview(symbol)

        fish.frame = NSRect(x: 135, y: 68, width: 29, height: 27)
        fish.font = .systemFont(ofSize: 18)
        fish.wantsLayer = true
        fish.layer?.opacity = 0
        fish.isHidden = true
        fish.setAccessibilityElement(false)
        body.addSubview(fish)

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("看山")
        setAccessibilityHelp("点一下打盹，再点一下叫醒。也可以拎起来轻晃叫醒。右键打开菜单。")
    }

    required init?(coder: NSCoder) { nil }

    private static func wardrobeLaptop() -> NSImage {
        NSImage(size: NSSize(width: 65, height: 44), flipped: false) { _ in
            let base = NSBezierPath(roundedRect: NSRect(x: 2, y: 6, width: 61, height: 7), xRadius: 3.5, yRadius: 3.5)
            NSColor(srgbRed: 0.43, green: 0.36, blue: 0.58, alpha: 1).setFill()
            base.fill()
            let lid = NSBezierPath(roundedRect: NSRect(x: 6, y: 11, width: 53, height: 30), xRadius: 5.5, yRadius: 5.5)
            NSGradient(starting: NSColor(srgbRed: 0.60, green: 0.51, blue: 0.76, alpha: 1),
                       ending: NSColor(srgbRed: 0.78, green: 0.71, blue: 0.88, alpha: 1))?.draw(in: lid, angle: 90)
            NSColor.white.withAlphaComponent(0.76).setFill()
            NSBezierPath(ovalIn: NSRect(x: 29, y: 23, width: 7, height: 7)).fill()
            return true
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func accessibilityPerformPress() -> Bool {
        onTap?()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        pressPosition = event.cgEvent?.unflippedLocation ?? NSEvent.mouseLocation
        windowStart = window?.frame.origin ?? .zero
        dragging = false
        shake = PetShake(at: pressPosition)
        shook = false
        lastDragPosition = pressPosition
        body.layer?.removeAnimation(forKey: "drag-release")
    }

    override func mouseDragged(with event: NSEvent) {
        let cursor = event.cgEvent?.unflippedLocation ?? NSEvent.mouseLocation
        let dx = cursor.x - pressPosition.x
        let dy = cursor.y - pressPosition.y
        if !dragging && abs(dx) + abs(dy) < 5 { return }
        dragging = true
        window?.setFrameOrigin(NSPoint(x: windowStart.x + dx, y: windowStart.y + dy))
        onMove?()
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            dragTilt = min(0.19, max(-0.19, (lastDragPosition.x - cursor.x) * 0.018))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            body.layer?.setAffineTransform(CGAffineTransform(rotationAngle: dragTilt))
            CATransaction.commit()
        }
        lastDragPosition = cursor
        if !shook && shake.moved(to: cursor, at: event.timestamp) {
            shook = true
            onShake?()
        }
    }

    override func mouseUp(with event: NSEvent) {
        let cursor = event.cgEvent?.unflippedLocation ?? NSEvent.mouseLocation
        if !dragging && abs(cursor.x - pressPosition.x) + abs(cursor.y - pressPosition.y) < 5 { onTap?() }
        if dragTilt != 0, let layer = body.layer {
            let release = CASpringAnimation(keyPath: "transform.rotation.z")
            release.fromValue = dragTilt
            release.toValue = 0
            release.damping = 15
            release.duration = release.settlingDuration
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.setAffineTransform(.identity)
            CATransaction.commit()
            layer.add(release, forKey: "drag-release")
            dragTilt = 0
        }
    }

    override func rightMouseDown(with event: NSEvent) { onMenu?(event, self) }

    func faceChat(left: Bool) {
        guard chatFacingLeft != left, let layer = artworkMount.layer else { return }
        chatFacingLeft = left
        workingPet.chatFacesLeft = left
        // AppKit anchors view-backed layers at a corner. Mirror around the artwork's center.
        let shift = layer.bounds.width * (1 - 2 * layer.anchorPoint.x)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setAffineTransform(left ? CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: shift, ty: 0) : .identity)
        CATransaction.commit()
    }

    func wear(_ look: DesktopLook) {
        let image = look.usesOriginalAnimation ? nil : DesktopLook.image("\(look.companion.rawValue)-\(look.outfit)")
        let cloud = look.companion == .cloud ? image.map { CloudPortrait(image: $0, outfit: look.outfit) } : nil
        workingPet.kanshanOutfit = look.companion == .kanshan ? image.map { (look.outfit, $0) } : nil
        workingPet.cloudPortrait = cloud
        if sleepingPet.costume != look.sleepCostume {
            sleepingPet.costume = look.sleepCostume
            workingPet.sleepCostume = look.sleepCostume
            SleepingPetView.prepareFrames(costume: look.sleepCostume)
        }
        cloudPet.portrait = cloud
        artwork.frame = artworkMount.bounds
    }

    func showPose(sleeping: Bool, progress: CGFloat = 1, working: Bool, idle: Bool, reduced: Bool,
                  dressed: Bool, thinking: Bool, cloudPose: PetSnapshot?) {
        let showingCloud = cloudPose != nil && cloudPet.portrait != nil
        let showingCurl = sleeping && (sleepingPet.costume != nil || !showingCloud)
        let cloudTyping = thinking && workingPet.cloudPortrait != nil
        cloudPet.present(pose: cloudPose?.pose ?? "idle", revision: cloudPose?.revision ?? -1,
                         reduced: reduced, visible: showingCloud && !showingCurl, sleepProgress: progress)
        sleepingPet.isHidden = !showingCurl
        workingPet.showCloudChat(typing: cloudTyping, reduced: reduced)
        workingPet.isHidden = !working && !cloudTyping
        artwork.isHidden = sleeping || working || showingCloud || cloudTyping
        laptop.isHidden = !dressed || !thinking || cloudTyping
        if showingCurl { showSleepProgress(progress) }
        sleepingPet.setBreathing(showingCurl && progress >= 1 && !reduced)
        let breath = !sleeping && (idle || dressed)
        breathe(artwork.layer, enabled: breath && !working && !reduced, scale: 1.025, duration: 1.8)
    }

    func showSleepProgress(_ progress: CGFloat) {
        if !sleepingPet.isHidden { sleepingPet.progress = progress }
    }

    func animateDressedPose(_ pose: String) {
        let travel: [Double]
        switch pose {
        case "hello": travel = [0, 8, -2, 0]
        case "play": travel = [0, 16, 0, 10, 0]
        case "wander": travel = [0, 4, 0, 4, 0]
        case "thinking": travel = [0, -3, 2, 0]
        default: return
        }
        let animation = CAKeyframeAnimation(keyPath: "transform.translation.y")
        animation.values = travel
        animation.duration = pose == "play" ? 1.15 : 0.78
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        artwork.layer?.add(animation, forKey: "outfit-pose")
    }

    func resetWorking() { workingPet.resetInteraction() }

    func wakeWorking() { workingPet.wake(at: CACurrentMediaTime()) }

    func showWorking(input: WorkKeyFrame, buttons: Int, secure: Bool, time: TimeInterval) -> WorkMood {
        guard let window else { return .focus }
        let screenPoint = NSEvent.mouseLocation
        let pointer = workingPet.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        return workingPet.show(pointer: pointer, keys: input.held, taps: input.taps, presses: input.newPresses,
                               buttons: buttons, secure: secure, time: time,
                               reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    func showWake() {
        let spring = CASpringAnimation(keyPath: "transform.scale.y")
        spring.fromValue = 0.76
        spring.toValue = 1
        spring.damping = 14
        spring.duration = spring.settlingDuration
        artwork.layer?.add(spring, forKey: "wake-stretch")
    }

    private func breathe(_ layer: CALayer?, enabled: Bool, scale: Double, duration: Double) {
        guard let layer else { return }
        let key = "breathing"
        guard enabled else { layer.removeAnimation(forKey: key); return }
        guard layer.animation(forKey: key) == nil else { return }
        let breath = CABasicAnimation(keyPath: "transform.scale.y")
        breath.fromValue = 1
        breath.toValue = scale
        breath.duration = duration
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(breath, forKey: key)
    }

    func stopFeeding() {
        fish.isHidden = true
        fish.layer?.removeAnimation(forKey: "fish-to-mouth")
        artwork.layer?.removeAnimation(forKey: "chew")
    }

    func showFeeding(reduced: Bool) {
        guard let layer = fish.layer else { return }
        fish.isHidden = false
        let origin = NSPoint(x: 149, y: 81)
        let mouth = NSPoint(x: 109, y: 107)
        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        opacity.values = [0, 1, 1, 0]
        opacity.keyTimes = [0, 0.15, 0.70, 1]
        let move = CAKeyframeAnimation(keyPath: "position")
        move.values = [NSValue(point: reduced ? mouth : origin), NSValue(point: mouth), NSValue(point: mouth)]
        move.keyTimes = [0, 0.70, 1]
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = reduced ? [1, 1, 1] : [1, 0.78, 0.16]
        scale.keyTimes = [0, 0.70, 1]
        let feeding = CAAnimationGroup()
        feeding.duration = 0.92
        for animation in [opacity, move, scale] { animation.duration = feeding.duration }
        feeding.animations = [opacity, move, scale]
        layer.add(feeding, forKey: "fish-to-mouth")

        if !reduced, let layer = artwork.layer {
            let chew = CAKeyframeAnimation(keyPath: "transform.scale.y")
            chew.values = [1, 0.95, 1, 0.96, 1]
            chew.duration = 0.42
            chew.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + 0.62
            layer.add(chew, forKey: "chew")
        }
    }
}

@MainActor
final class DesktopBuddy: NSObject, NSApplicationDelegate {
    private enum Mode: Int, CaseIterable {
        case work = 1, companion, chat

        var title: String {
            switch self {
            case .work: return "学习模式"
            case .companion: return "陪伴模式"
            case .chat: return "聊天模式"
            }
        }
    }

    private let base: URL = {
        let candidate = CommandLine.arguments.dropFirst().first.flatMap { URL(string: $0) }
        if let candidate, candidate.scheme == "http", ["127.0.0.1", "localhost"].contains(candidate.host ?? "") {
            return candidate
        }
        if Bundle.main.object(forInfoDictionaryKey: "AuroraHostedPreview") as? Bool == true {
            return DesktopAccount.site
        }
        return URL(string: "http://127.0.0.1:4173")!
    }()
    private let view = BuddyView(frame: NSRect(x: 0, y: 0, width: 170, height: 172))
    private var panel: NSPanel!
    private var snapshot = PetSnapshot()
    private var displayedAsset: String?
    private var wornCostume: String?
    private var changing = false
    private var polling: Timer?
    private var poseTimer: Timer?
    private var stopSleepClock: (() -> Void)?
    private var sleepPresentationStart: TimeInterval?
    private var statusItem: NSStatusItem?
    private var mode: Mode = .companion
    private lazy var wardrobe = DesktopWardrobe(base: base)
    private lazy var workKeyboard = WorkKeyboard(keys: Set(WorkingPetView.keyCodes))
    private lazy var companionTools: CompanionTools = {
        let tools = CompanionTools(base: base)
        tools.onWeatherPlaceChange = { [weak self] place in
            self?.wardrobe.change(DesktopLookPatch(weatherPlace: place))
        }
        return tools
    }()
    private lazy var desktopChat: DesktopChat = {
        let chat = DesktopChat(base: base)
        chat.onThinking = { [weak self] in self?.render() }
        chat.onFacing = { [weak self] left in self?.view.faceChat(left: left) }
        return chat
    }()
    private var typingTimer: Timer?
    private var workLabel: String?

    private var working: Bool { mode == .work }
    private var companion: Bool { mode == .companion }
    private var displayedLook: DesktopLook { wardrobe.look.wearingWeatherOutfit(view.room.weatherOutfit) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        SleepingPetView.prepareFrames()
        let size = view.frame.size
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let position = NSRect(x: screen.maxX - size.width - 32, y: screen.minY + 39, width: size.width, height: size.height)
        panel = NSPanel(contentRect: position, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "看山桌宠"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = view
        panel.setAccessibilityLabel("看山桌宠")
        view.onTap = { [weak self] in
            guard let self else { return }
            switch self.mode {
            case .work: self.view.wakeWorking()
            case .companion: self.act(self.snapshot.pose == "sleep" ? "wake" : "sleep")
            case .chat: self.desktopChat.toggle(nextTo: self.panel)
            }
        }
        view.onShake = { [weak self] in
            guard let self else { return }
            if self.working { self.view.wakeWorking() }
            else if self.companion && self.snapshot.pose == "sleep" { self.act("wake") }
        }
        view.onMove = { [weak self] in
            self?.followPet()
        }
        view.onMenu = { [weak self] event, target in
            guard let self else { return }
            NSMenu.popUpContextMenu(self.menu(), with: event, for: target)
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = statusIcon()
        item.button?.imagePosition = .imageOnly
        item.button?.toolTip = "看山桌宠"
        item.button?.setAccessibilityLabel("看山桌宠")
        item.menu = menu()
        statusItem = item
        wardrobe.onChange = { [weak self] in self?.applyLook() }
        view.room.onWeatherOutfitChange = { [weak self] in self?.render() }
        applyLook()
        panel.orderFrontRegardless()
        companionTools.show(nextTo: panel)
        polling = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.sync() }
            Task { @MainActor in await self?.wardrobe.refresh() }
            Task { @MainActor in
                if let self { await self.view.room.refreshWeather(base: self.base) }
            }
        }
        Task { await sync() }
        Task { await wardrobe.refresh() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.orderFrontRegardless()
        if companion { companionTools.show(nextTo: panel) }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let look = DesktopLookPatch.fromWardrobeURL(url) else { continue }
            wardrobe.change(look)
            panel?.orderFrontRegardless()
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        followPet()
    }

    private func followPet() {
        if mode == .chat { desktopChat.followPet() }
        if companion { companionTools.followPet() }
    }

    private func statusIcon() -> NSImage {
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let head = NSBezierPath()
            head.move(to: NSPoint(x: 2, y: 6))
            head.curve(to: NSPoint(x: 4.7, y: 16.6),
                       controlPoint1: NSPoint(x: 2.2, y: 11.8), controlPoint2: NSPoint(x: 3.1, y: 16.6))
            head.curve(to: NSPoint(x: 7.2, y: 13.6),
                       controlPoint1: NSPoint(x: 5.8, y: 16.6), controlPoint2: NSPoint(x: 6.6, y: 14.5))
            head.line(to: NSPoint(x: 10.8, y: 13.6))
            head.curve(to: NSPoint(x: 13.3, y: 16.6),
                       controlPoint1: NSPoint(x: 11.4, y: 14.5), controlPoint2: NSPoint(x: 12.2, y: 16.6))
            head.curve(to: NSPoint(x: 16, y: 6),
                       controlPoint1: NSPoint(x: 14.9, y: 16.6), controlPoint2: NSPoint(x: 15.8, y: 11.8))
            head.curve(to: NSPoint(x: 9, y: 1.8),
                       controlPoint1: NSPoint(x: 16.2, y: 3.2), controlPoint2: NSPoint(x: 13.1, y: 1.8))
            head.curve(to: NSPoint(x: 2, y: 6),
                       controlPoint1: NSPoint(x: 4.9, y: 1.8), controlPoint2: NSPoint(x: 1.8, y: 3.2))
            head.close()
            head.appendOval(in: NSRect(x: 5.9, y: 5.8, width: 6.2, height: 5.6))
            head.appendOval(in: NSRect(x: 3.55, y: 8.65, width: 1.35, height: 1.95))
            head.appendOval(in: NSRect(x: 13.1, y: 8.65, width: 1.35, height: 1.95))
            head.windingRule = .evenOdd
            NSColor.black.setFill()
            head.fill()
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "看山小狗头"
        return icon
    }

    private func menu() -> NSMenu {
        let menu = NSMenu()
        for option in Mode.allCases {
            let item = NSMenuItem(title: option.title, action: #selector(selectMode(_:)), keyEquivalent: "")
            item.target = self
            item.tag = option.rawValue
            item.state = option == mode ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let companions = NSMenuItem(title: "切换伙伴", action: nil, keyEquivalent: "")
        let companionMenu = NSMenu()
        for character in DesktopLook.Companion.allCases {
            let item = NSMenuItem(title: character.name, action: #selector(selectCompanion(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = character.rawValue
            item.state = character == wardrobe.look.companion ? .on : .off
            companionMenu.addItem(item)
        }
        companions.submenu = companionMenu
        menu.addItem(companions)
        let room = NSMenuItem(title: wardrobe.look.room ? "隐藏窗台" : "显示窗台",
                              action: #selector(toggleRoom), keyEquivalent: "")
        room.target = self
        menu.addItem(room)
        let windowItem = NSMenuItem(title: "窗景", action: nil, keyEquivalent: "")
        let windowMenu = NSMenu()
        for scene in WindowScene.allCases {
            let item = NSMenuItem(title: scene.title, action: #selector(selectWindowScene(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = scene.rawValue
            item.state = scene == (wardrobe.look.windowScene ?? .auto) ? .on : .off
            windowMenu.addItem(item)
        }
        windowItem.submenu = windowMenu
        menu.addItem(windowItem)
        let festive = NSMenuItem(title: "圣诞装扮", action: nil, keyEquivalent: "")
        let festiveMenu = NSMenu()
        for (title, outfit) in [("圣诞帽和毛衣", "christmas"), ("原本的样子", "classic")] {
            let item = NSMenuItem(title: title, action: #selector(selectFestiveOutfit(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = outfit
            item.state = wardrobe.look.outfit == outfit ? .on : .off
            festiveMenu.addItem(item)
        }
        festive.submenu = festiveMenu
        menu.addItem(festive)
        if companion {
            menu.addItem(companionActions())
            menu.addItem(companionTools.reminderMenu())
        }
        if working && !workKeyboard.isListening {
            let access = NSMenuItem(title: "设置键盘联动", action: #selector(offerKeyboardAccess), keyEquivalent: "")
            access.target = self
            menu.addItem(access)
        }
        let website = NSMenuItem(title: "打开网页版", action: #selector(openWebsite), keyEquivalent: "")
        website.target = self
        menu.addItem(website)
        let quit = NSMenuItem(title: "退出桌宠", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        return menu
    }

    private func companionActions() -> NSMenuItem {
        let item = NSMenuItem(title: "互动", action: nil, keyEquivalent: "")
        let actions = NSMenu()
        let isCloud = wardrobe.look.companion == .cloud
        for (title, action) in [("打个招呼", "wake"), ("四处看看", "wander"),
                                (isCloud ? "喝露珠" : "喂小鱼干", "feed"),
                                (isCloud ? "抛小云团" : "玩球", "play"), ("想想事情", "think")] {
            let option = NSMenuItem(title: title, action: #selector(selectCompanionAction(_:)), keyEquivalent: "")
            option.target = self
            option.representedObject = action
            actions.addItem(option)
        }
        item.submenu = actions
        return item
    }

    @objc private func selectCompanionAction(_ sender: NSMenuItem) {
        if let action = sender.representedObject as? String { act(action) }
    }

    @objc private func selectCompanion(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let character = DesktopLook.Companion(rawValue: id),
              character != wardrobe.look.companion else { return }
        wardrobe.change(DesktopLookPatch(companion: character))
    }

    @objc private func toggleRoom() { wardrobe.change(DesktopLookPatch(room: !wardrobe.look.room)) }

    @objc private func selectWindowScene(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let scene = WindowScene(rawValue: id) else { return }
        wardrobe.change(DesktopLookPatch(room: true, windowScene: scene))
    }

    @objc private func selectFestiveOutfit(_ sender: NSMenuItem) {
        guard let outfit = sender.representedObject as? String else { return }
        wardrobe.change(DesktopLookPatch(outfit: outfit))
    }

    private func applyLook() {
        let look = wardrobe.look
        view.room.show(look)
        view.setAccessibilityLabel(look.companion.name)
        panel.title = "\(look.companion.name)桌宠"
        panel.setAccessibilityLabel(panel.title)
        statusItem?.button?.toolTip = panel.title
        statusItem?.button?.setAccessibilityLabel(panel.title)
        desktopChat.setCompanion(look.companion)
        companionTools.setCompanion(look.companion)
        if let place = look.weatherPlace { companionTools.setWeatherPlace(place) }
        statusItem?.menu = menu()
        render()
        Task { await view.room.refreshWeather(base: base) }
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        guard let selected = Mode(rawValue: sender.tag) else { return }
        if selected != mode {
            let leavingChat = mode == .chat
            if companion { companionTools.hide() }
            mode = selected
            if leavingChat { desktopChat.hide() }
            if !companion { view.stopFeeding() }
            render()
            statusItem?.menu = menu()
        }
        switch selected {
        case .work: Task { @MainActor in offerKeyboardAccess() }
        case .companion:
            companionTools.show(nextTo: panel)
            Task { await sync() }
        case .chat: Task { @MainActor in
            if mode == .chat { desktopChat.show(nextTo: panel) }
        }
        }
    }

    private func updateTypingTimer() {
        guard working else {
            if typingTimer != nil {
                workKeyboard.stop()
                view.resetWorking()
            }
            typingTimer?.invalidate()
            typingTimer = nil
            workLabel = nil
            return
        }
        guard typingTimer == nil else { return }
        workKeyboard.start()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateWorkFrame() }
        }
        typingTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        updateWorkFrame()
    }

    private func updateWorkFrame() {
        guard working else { return }
        let session = CGEventSourceStateID.combinedSessionState
        let secure = IsSecureEventInputEnabled()
        let input = workKeyboard.frame(secure: secure)
        let buttons = (CGEventSource.buttonState(session, button: .left) ? 1 : 0)
            | (CGEventSource.buttonState(session, button: .right) ? 2 : 0)
        let mood = view.showWorking(input: input, buttons: buttons, secure: secure, time: CACurrentMediaTime())
        let typing = !input.held.isEmpty || !input.taps.isEmpty
        let label: String
        if !workKeyboard.isListening {
            label = "\(Mode.work.title)，键盘联动未开启"
        } else if secure {
            label = "\(Mode.work.title)，系统暂时暂停键盘联动"
        } else {
            label = mood == .focus && typing ? "在跟着打字" : mood.accessibility
        }
        if label != workLabel {
            workLabel = label
            updateAccessibility(label)
        }
    }

    @objc private func offerKeyboardAccess() {
        guard working else { return }
        workKeyboard.start()
        if workKeyboard.isListening {
            statusItem?.menu = menu()
            return
        }
        let alert = NSAlert()
        alert.messageText = "开启键位联动"
        alert.informativeText = "在 macOS 的「输入监控」中允许看山桌宠，就能让看山跟着你按键。若开关已经打开但仍没有联动，请移除旧条目，用「＋」重新加入当前的 Aurora Buddy.app，然后退出并重新打开桌宠。"
        alert.addButton(withTitle: "打开输入监控")
        alert.addButton(withTitle: "稍后")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn, working else { return }
        _ = CGRequestListenEventAccess()
        workKeyboard.start()
        if workKeyboard.isListening {
            statusItem?.menu = menu()
        } else if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(settings)
        }
    }

    @objc private func openWebsite() {
        if let url = URL(string: "#home", relativeTo: base) { NSWorkspace.shared.open(url.absoluteURL) }
    }

    @objc private func quit() { NSApplication.shared.terminate(nil) }

    private func localSleepProgress(at time: TimeInterval = CACurrentMediaTime()) -> CGFloat {
        guard SleepingPetView.playsCurlTransition, let start = sleepPresentationStart else { return 1 }
        let duration = SleepingPetView.duration(for: displayedLook.sleepCostume)
        return CGFloat(min(1, max(0, (time - start) * 1000 / duration)))
    }

    private func startSleepClock() {
        guard stopSleepClock == nil else { return }
        if #available(macOS 14, *) {
            let link = view.displayLink(target: self, selector: #selector(advanceSleepOnRefresh(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
            link.add(to: .main, forMode: .common)
            stopSleepClock = { link.invalidate() }
        } else {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.advanceSleep(at: CACurrentMediaTime()) }
            }
            RunLoop.main.add(timer, forMode: .common)
            stopSleepClock = { timer.invalidate() }
        }
    }

    @available(macOS 14, *)
    @objc private func advanceSleepOnRefresh(_ link: CADisplayLink) {
        advanceSleep(at: link.targetTimestamp)
    }

    private func advanceSleep(at time: TimeInterval) {
        guard snapshot.pose == "sleep", companion else { return }
        let progress = localSleepProgress(at: time)
        if progress < 1 { view.showSleepProgress(progress) }
        else { render() }
    }

    private func render() {
        let look = displayedLook
        let outfit = "\(look.companion.rawValue)-\(look.outfit)"
        if outfit != wornCostume {
            view.wear(look)
            wornCostume = outfit
        }
        let dressed = !look.usesOriginalAnimation
        let pose = PetAppearance.poses[snapshot.pose] ?? PetAppearance.poses["idle"]!
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let chatting = mode == .chat
        let thinking = chatting && desktopChat.thinking
        let sleeping = companion && snapshot.pose == "sleep"
        let progress = sleeping && !reduced ? localSleepProgress() : 1
        let settling = progress < 1
        let asset = reduced ? "still" : chatting ? (thinking ? "computer" : "idle") : pose.asset
        let fileExtension = reduced ? "jpg" : "gif"
        let original = asset == "think-once" ? "\(asset)-\(snapshot.revision)" : asset
        let presentation = dressed ? outfit : original
        if (!sleeping || dressed) && !working && presentation != displayedAsset {
            if dressed {
                view.artwork.image = DesktopLook.image(presentation)
            } else {
                let resource = Bundle.main.url(forResource: "kanshan-\(asset)", withExtension: fileExtension)
                view.artwork.image = resource.flatMap { NSImage(contentsOf: $0) }
            }
            view.artwork.animates = !dressed && fileExtension == "gif"
            view.artwork.imageScaling = .scaleProportionallyUpOrDown
            displayedAsset = presentation
        }
        view.showPose(sleeping: sleeping, progress: progress, working: working,
                      idle: chatting ? !thinking : snapshot.pose == "idle", reduced: reduced,
                      dressed: dressed, thinking: thinking,
                      cloudPose: companion && look.companion == .cloud ? snapshot : nil)
        updateTypingTimer()
        let restingLabel = snapshot.pose == "idle" && snapshot.lastAction == "feed" ? "小鱼干吃完啦" : pose.label
        let label: String
        switch mode {
        case .work: label = workLabel ?? WorkMood.focus.accessibility
        case .chat: label = thinking ? "\(look.companion.name)正在用电脑想回复" : "聊天模式，点\(look.companion.name)显示或收起输入框"
        case .companion:
            if look.companion == .cloud {
                let cloudLabels = ["idle": "团云在旁边", "hello": "软软地弹了起来", "wander": "轻轻飘过",
                                   "play": "抛小云团", "eating": "喝一滴露珠", "thinking": "望着小露珠发呆",
                                   "drowsy": "在打瞌睡", "sleep": "缩成一团睡着了"]
                label = settling ? "团云慢慢缩成一团" : cloudLabels[snapshot.pose] ?? restingLabel
            } else {
                label = settling ? "在打哈欠，准备睡觉" : restingLabel
            }
        }
        switch mode {
        case .chat: view.setAccessibilityHelp("点一下显示或收起输入框。可以拖动它，右键切换模式。")
        case .work: view.setAccessibilityHelp("点一下叫醒打盹的伙伴。可以拖动它，右键切换模式。")
        case .companion: view.setAccessibilityHelp("点一下打盹，再点一下叫醒。也可以拎起来轻晃叫醒。右键打开菜单。")
        }
        view.symbol.stringValue = settling || !companion ? "" : pose.symbol
        updateAccessibility(label.replacingOccurrences(of: "看山", with: look.companion == .cloud ? "团云" : "看山"))
        if settling {
            startSleepClock()
        } else {
            stopSleepClock?()
            stopSleepClock = nil
        }
    }

    private func updateAccessibility(_ label: String) {
        view.setAccessibilityValue("\(label)，小鱼干 \(snapshot.snacks)，玩球 \(snapshot.plays)，捉到 \(snapshot.catches) 次")
    }

    private func apply(_ result: PetSnapshot) {
        let next = result.settled()
        let poseChanged = next.pose != snapshot.pose
        if next.pose != "sleep" {
            sleepPresentationStart = nil
        } else if snapshot.pose != "sleep" || snapshot.sleepStartedAt != next.sleepStartedAt {
            // Polling can deliver a fresh sleep event after its first few frames would have passed.
            // Keep previously saved sleepers at rest, and play newly observed transitions from the start.
            let age = next.sleepStartedAt.map { Date().timeIntervalSince1970 * 1000 - $0 } ?? .infinity
            sleepPresentationStart = age <= 6_000 ? CACurrentMediaTime() : nil
        }
        let feeds = next.pose == "eating" && (snapshot.pose != "eating" || next.snacks > snapshot.snacks)
        let wakes = snapshot.pose == "sleep" && next.pose == "hello"
        let isCloud = wardrobe.look.companion == .cloud
        if next.pose != "eating" { view.stopFeeding() }
        snapshot = next
        render()
        if poseChanged && companion && !isCloud && !displayedLook.usesOriginalAnimation &&
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { view.animateDressedPose(next.pose) }
        if feeds && companion && !isCloud { view.showFeeding(reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) }
        if wakes && companion && !isCloud && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { view.showWake() }
        poseTimer?.invalidate()
        if let expiresAt = next.expiresAt {
            let delay = max(0, expiresAt / 1000 - Date().timeIntervalSince1970) + 0.006
            poseTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.snapshot.revision == next.revision else { return }
                    self.apply(self.snapshot.settled())
                }
            }
        }
    }

    private func request(action: String? = nil) async -> PetSnapshot? {
        guard base.scheme == "http" else { return nil }
        var request = URLRequest(url: base.appending(path: "api/pet"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2)
        if let action {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(["action": action])
        }
        guard let (data, result) = try? await URLSession.shared.data(for: request),
              (result as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(PetSnapshot.self, from: data)
    }

    private func sync() async {
        guard !changing, companion else { return }
        let revision = snapshot.revision
        let result = await request()
        guard !changing, companion, snapshot.revision == revision else { return }
        let next = result ?? snapshot.advancedOffline()
        if next != snapshot { apply(next) }
    }

    private func act(_ action: String) {
        guard !changing, companion else { return }
        changing = true
        Task {
            defer { changing = false }
            if let result = await request(action: action) {
                apply(result)
            } else {
                var next = snapshot
                let actionPoses = ["feed": "eating", "play": "play", "sleep": "sleep", "wake": "hello", "think": "thinking", "wander": "wander"]
                if action == "catch" {
                    next.pose = PetAppearance.poses.keys.filter { $0 != snapshot.pose && $0 != "idle" }.randomElement() ?? "hello"
                    next.catches += 1
                } else if let pose = actionPoses[action] {
                    next.pose = pose
                    if action == "feed" { next.snacks += 1 }
                    if action == "play" { next.plays += 1 }
                }
                let now = Date().timeIntervalSince1970 * 1000
                next.expiresAt = PetAppearance.durations[next.pose].map { now + $0 }
                next.idleUntil = nil
                next.sleepStartedAt = next.pose == "sleep" ? snapshot.pose == "sleep" ? snapshot.sleepStartedAt : now : nil
                next.lastAction = action
                next.revision += 1
                apply(next)
            }
            if action == "catch" && companion && wardrobe.look.companion != .cloud { moveAfterCatch() }
        }
    }

    private func moveAfterCatch() {
        guard let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
        let current = panel.frame
        let dx = current.midX > screen.midX ? -64.0 : 64.0
        let dy = current.midY > screen.midY ? -28.0 : 28.0
        let x = min(max(current.minX + dx, screen.minX + 7), screen.maxX - current.width - 7)
        let y = min(max(current.minY + dy, screen.minY + 7), screen.maxY - current.height - 7)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        followPet()
    }
}

@main
struct BuddyMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let buddy = DesktopBuddy()
        app.setActivationPolicy(.accessory)
        app.delegate = buddy
        withExtendedLifetime(buddy) { app.run() }
    }
}
