import AppKit

struct ScreenRestClock {
    private(set) var deadline: TimeInterval?

    mutating func update(awake: Bool, minutes: Int, now: TimeInterval) -> Bool {
        guard awake, minutes > 0 else {
            deadline = nil
            return false
        }
        if deadline == nil { postpone(minutes: minutes, now: now) }
        return deadline.map { now >= $0 } ?? false
    }

    mutating func postpone(minutes: Int, now: TimeInterval) {
        deadline = now + TimeInterval(minutes * 60)
    }

    mutating func reset() { deadline = nil }
}

@MainActor
private final class CompanionCard: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
        NSColor.windowBackgroundColor.setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

@MainActor
private final class CompanionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
private final class CompanionShortcutButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class CompanionTools: NSObject {
    private enum Tool: Int, CaseIterable {
        case meal, outfit

        var key: String { self == .meal ? "meal" : "outfit" }
        var title: String { self == .meal ? "一会儿吃什么" : "今天穿什么" }
        var art: CompanionShortcutArt { self == .meal ? .meal : .outfit }
    }

    private struct Daily: Decodable {
        struct Item: Decodable { let title: String; let detail: String }
        struct City: Decodable { let id: String; let label: String }
        struct Location: Decodable { let label: String; let source: String }
        struct Weather: Decodable {
            let temperature: Int
            let feelsLike: Int
            let chance: Int?
            let time: String
        }
        let items: [Item]
        let cities: [City]?
        let location: Location?
        let weather: Weather?
    }

    private let base: URL
    private let toolsPanel: NSPanel
    private let cardPanel: NSPanel
    private let cardWidth: CGFloat = 284
    private weak var petWindow: NSWindow?
    private var selected: Tool?
    private var result: Daily?
    private var choices: [Daily.City] = []
    private var request: Task<Void, Never>?
    private var loading = false
    private var restClock = ScreenRestClock()
    private var timer: Timer?
    private var restVisible = false
    private var nextRestIsSnoozed = false
    private var screenLocked = false
    private var sessionActive = true
    private var displayAwake = true
    private var systemAwake = true
    private let restIntervals = [25, 50, 90, 0]
    private var place = UserDefaults.standard.string(forKey: "companionWeatherCity") ?? "auto"
    var onWeatherPlaceChange: ((String) -> Void)?
    private var nickname = "看山"
    private var restMinutes = UserDefaults.standard.object(forKey: "companionRestMinutes") as? Int ?? 50

    init(base: URL) {
        self.base = base
        toolsPanel = Self.panel(title: "看山的陪伴工具", shadow: false)
        cardPanel = Self.panel(title: "看山的陪伴建议", shadow: true)
        super.init()
        configureTools()
        observeScreen()
    }

    private static func panel(title: String, shadow: Bool) -> NSPanel {
        let panel = CompanionPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = title
        panel.setAccessibilityLabel(title)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.hasShadow = shadow
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }

    private func configureTools() {
        let buttonSize = NSSize(width: 36, height: 36)
        let step = buttonSize.width + 3
        let size = NSSize(width: step * CGFloat(Tool.allCases.count) - 3, height: buttonSize.height)
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        for tool in Tool.allCases {
            let x = CGFloat(tool.rawValue) * step
            let button = CompanionShortcutButton(title: "", target: self, action: #selector(toggleTool(_:)))
            button.tag = tool.rawValue
            button.frame = NSRect(origin: NSPoint(x: x, y: 0), size: buttonSize)
            button.isBordered = false
            button.setButtonType(.momentaryChange)
            button.image = tool.art.image()
            button.alternateImage = tool.art.image(pressed: true)
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.toolTip = tool.title
            button.setAccessibilityLabel(tool.title)
            root.addSubview(button)
        }
        toolsPanel.contentView = root
        toolsPanel.setContentSize(size)
    }

    func setCompanion(_ companion: DesktopLook.Companion) {
        nickname = companion == .cloud ? "团云" : "看山"
        toolsPanel.title = "\(nickname)的陪伴工具"
        cardPanel.title = "\(nickname)的陪伴建议"
        renderCard()
    }

    func show(nextTo pet: NSWindow) {
        petWindow = pet
        followPet()
        toolsPanel.orderFrontRegardless()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkRest() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        checkRest()
    }

    func hide() {
        petWindow = nil
        timer?.invalidate()
        timer = nil
        restClock.reset()
        restVisible = false
        nextRestIsSnoozed = false
        cancelAdvice()
        toolsPanel.orderOut(nil)
        cardPanel.orderOut(nil)
    }

    func followPet() {
        guard let petWindow, let screen = petWindow.screen ?? NSScreen.main else { return }
        let pet = petWindow.frame
        let safe = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let tools = Self.panelFrame(size: toolsPanel.frame.size, around: pet, within: safe)
        toolsPanel.setFrameOrigin(tools.origin)
        let card = Self.panelFrame(size: cardPanel.frame.size, around: pet.union(tools), within: safe)
        cardPanel.setFrameOrigin(card.origin)
    }

    static func panelFrame(size: NSSize, around anchor: NSRect, within safe: NSRect) -> NSRect {
        let gap: CGFloat = 8
        let alignedX = anchor.maxX - size.width
        let alignedY = anchor.maxY - size.height
        func frame(_ x: CGFloat, _ y: CGFloat) -> NSRect {
            NSRect(x: max(safe.minX, min(x, safe.maxX - size.width)),
                   y: max(safe.minY, min(y, safe.maxY - size.height)),
                   width: size.width, height: size.height)
        }
        let candidates = [
            frame(alignedX, anchor.maxY + gap),
            frame(alignedX, anchor.minY - size.height - gap),
            frame(anchor.minX - size.width - gap, alignedY),
            frame(anchor.maxX + gap, alignedY),
        ]
        if let clear = candidates.first(where: { !$0.intersects(anchor) }) { return clear }
        func overlap(_ candidate: NSRect) -> CGFloat {
            let shared = candidate.intersection(anchor)
            return shared.width * shared.height
        }
        return candidates.min(by: { overlap($0) < overlap($1) }) ?? candidates[0]
    }

    func reminderMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "休息提醒", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: item.title)
        for minutes in restIntervals {
            let duration = NSMenuItem(title: minutes == 0 ? "关闭" : "\(minutes) 分钟",
                                      action: #selector(setRestInterval(_:)), keyEquivalent: "")
            duration.target = self
            duration.tag = minutes
            duration.state = minutes == restMinutes ? .on : .off
            menu.addItem(duration)
        }
        item.submenu = menu
        return item
    }

    @objc private func setRestInterval(_ sender: NSMenuItem) {
        restMinutes = sender.tag
        UserDefaults.standard.set(restMinutes, forKey: "companionRestMinutes")
        for option in sender.menu?.items ?? [] { option.state = option == sender ? .on : .off }
        let hadReminder = restVisible
        restVisible = false
        nextRestIsSnoozed = false
        restClock.reset()
        checkRest()
        if hadReminder { renderCard() }
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func observeScreen() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(screenChanged(_:)), name: name, object: nil)
        }
        let session = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            session.addObserver(self, selector: #selector(screenChanged(_:)), name: Notification.Name(name), object: nil)
        }
    }

    @objc private func screenChanged(_ event: Notification) {
        switch event.name {
        case NSWorkspace.screensDidSleepNotification: displayAwake = false
        case NSWorkspace.screensDidWakeNotification: displayAwake = true
        case NSWorkspace.willSleepNotification: systemAwake = false
        case NSWorkspace.didWakeNotification: systemAwake = true
        case NSWorkspace.sessionDidResignActiveNotification: sessionActive = false
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionActive = true
        case Notification.Name("com.apple.screenIsLocked"): screenLocked = true
        case Notification.Name("com.apple.screenIsUnlocked"): screenLocked = false
        default: return
        }
        checkRest()
    }

    private func checkRest() {
        guard let petWindow else { return }
        let screenNumber = petWindow.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        let display = screenNumber?.uint32Value ?? CGMainDisplayID()
        let awake = displayAwake && systemAwake && sessionActive && !screenLocked && CGDisplayIsAsleep(display) == 0
        let due = restClock.update(awake: awake, minutes: restMinutes, now: now)
        if !awake { nextRestIsSnoozed = false }
        guard restVisible != due else { return }
        restVisible = due
        renderCard()
    }

    @objc private func acknowledgeRest() { dismissRest(snooze: false) }
    @objc private func snoozeRest() { dismissRest(snooze: true) }

    private func dismissRest(snooze: Bool) {
        restVisible = false
        nextRestIsSnoozed = snooze
        restClock.postpone(minutes: snooze ? 10 : restMinutes, now: now)
        renderCard()
    }

    @objc private func toggleTool(_ sender: NSButton) {
        guard let tool = Tool(rawValue: sender.tag) else { return }
        if selected == tool {
            closeAdvice()
        } else {
            selected = tool
            refresh()
        }
    }

    @objc private func closeAdvice() {
        cancelAdvice()
        renderCard()
    }

    private func cancelAdvice() {
        request?.cancel()
        request = nil
        selected = nil
        result = nil
        loading = false
    }

    @objc private func changeCity(_ sender: NSPopUpButton) {
        let selectedPlace = sender.selectedItem?.representedObject as? String ?? "auto"
        guard place != selectedPlace else { return }
        setWeatherPlace(selectedPlace)
        onWeatherPlaceChange?(selectedPlace)
    }

    func setWeatherPlace(_ selectedPlace: String) {
        guard place != selectedPlace else { return }
        place = selectedPlace
        UserDefaults.standard.set(place, forKey: "companionWeatherCity")
        if selected == .outfit { refresh() }
    }

    @objc private func reroll() { refresh(previous: result?.items.map(\.title) ?? []) }

    private func refresh(previous: [String] = []) {
        guard let selected else { return }
        request?.cancel()
        result = nil
        loading = true
        renderCard()
        var components = URLComponents(url: base.appending(path: "api/daily"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "kind", value: selected.key)]
        if selected == .outfit { components.queryItems?.append(URLQueryItem(name: "place", value: place)) }
        components.queryItems?.append(contentsOf: previous.map { URLQueryItem(name: "previous", value: $0) })
        let urlRequest = URLRequest(url: components.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request = Task {
            var reply: Daily?
            if let (data, response) = try? await URLSession.shared.data(for: urlRequest),
               (response as? HTTPURLResponse)?.statusCode == 200 {
                reply = try? JSONDecoder().decode(Daily.self, from: data)
            }
            guard !Task.isCancelled else { return }
            loading = false
            result = reply
            if let cities = reply?.cities { choices = cities }
            renderCard()
        }
    }

    private func iconButton(_ icon: String, label: String, action: Selector) -> NSButton {
        let button = NSButton(title: "", target: self, action: action)
        let image = NSImage(systemSymbolName: icon, accessibilityDescription: label)
        button.image = image?.withSymbolConfiguration(.init(pointSize: 15, weight: .semibold))
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.toolTip = label
        button.setAccessibilityLabel(label)
        return button
    }

    private func label(_ text: String, size: CGFloat = 12, weight: NSFont.Weight = .regular) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.preferredMaxLayoutWidth = cardWidth - 28
        return label
    }

    private func hint(_ text: String) -> NSTextField {
        let hint = label(text)
        hint.textColor = .secondaryLabelColor
        return hint
    }

    private func stack(_ views: [NSView], spacing: CGFloat = 5, horizontal: Bool = false) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = horizontal ? .horizontal : .vertical
        stack.alignment = horizontal ? .centerY : .leading
        stack.spacing = spacing
        return stack
    }

    private func toolViews(_ tool: Tool) -> [NSView] {
        let close = iconButton("xmark", label: "关闭建议", action: #selector(closeAdvice))
        close.widthAnchor.constraint(equalToConstant: 22).isActive = true
        close.heightAnchor.constraint(equalToConstant: 22).isActive = true
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let header = stack([label(tool.title, size: 15, weight: .semibold), spacer, close], horizontal: true)
        header.widthAnchor.constraint(equalToConstant: cardWidth - 28).isActive = true
        var views: [NSView] = [header]
        if tool == .outfit {
            let city = NSPopUpButton(frame: .zero)
            city.controlSize = .small
            city.target = self
            city.action = #selector(changeCity(_:))
            city.setAccessibilityLabel("属地定位")
            for item in [Daily.City(id: "auto", label: "属地定位")] + choices {
                city.addItem(withTitle: item.label)
                city.lastItem?.representedObject = item.id
                if item.id == place { city.select(city.lastItem) }
            }
            city.isEnabled = !choices.isEmpty
            views.append(city)
        }
        if loading {
            views.append(hint(tool == .meal ? "\(nickname)在想吃什么…" : "\(nickname)在查天气…"))
            return views
        }
        if let result {
            if let location = result.location {
                if location.source == "ip" { views.append(hint("按网络出口估算，可手动选择城市")) }
                if location.source == "fallback" { views.append(hint("属地暂时无法识别，先看香港")) }
                if let weather = result.weather {
                    let rain = weather.chance.map { " · 降雨概率最高 \($0)%" } ?? ""
                    views.append(hint("\(location.label) \(weather.time) · \(weather.temperature)°C · 体感 \(weather.feelsLike)°C\(rain)"))
                } else {
                    views.append(hint("暂时查不到\(location.label)天气，先看看方便添减的穿搭。"))
                }
            }
            for item in result.items {
                views.append(stack([label(item.title, weight: .semibold), hint(item.detail)], spacing: 2))
            }
            if result.weather != nil { views.append(hint("天气来源 Open-Meteo")) }
        } else {
            views.append(hint("暂时连不上 Aurora，等会儿再试一下。"))
        }
        let more = NSButton(title: result == nil ? "重试" : "换一组", target: self, action: #selector(reroll))
        more.controlSize = .small
        views.append(more)
        return views
    }

    private func restViews() -> [NSView] {
        let title = label("和\(nickname)休息一下", size: 15, weight: .semibold)
        let message = nextRestIsSnoozed ? "又过了 10 分钟。起来走走，看看远处吧。"
            : "屏幕连续亮了 \(restMinutes) 分钟。起来走走，看看远处吧。"
        let snooze = NSButton(title: "10 分钟后再提醒", target: self, action: #selector(snoozeRest))
        let done = NSButton(title: "知道啦", target: self, action: #selector(acknowledgeRest))
        for button in [snooze, done] { button.controlSize = .small }
        return [title, hint(message), stack([snooze, done], horizontal: true)]
    }

    private func renderCard() {
        guard petWindow != nil, selected != nil || restVisible else {
            cardPanel.orderOut(nil)
            return
        }
        var sections: [NSView] = []
        if restVisible { sections.append(stack(restViews(), spacing: 7)) }
        if let selected { sections.append(stack(toolViews(selected), spacing: 8)) }
        let content = stack(sections, spacing: 14)
        let root = CompanionCard()
        content.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            content.widthAnchor.constraint(equalToConstant: cardWidth - 28),
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: 13),
        ])
        cardPanel.contentView = root
        let size = NSSize(width: cardWidth, height: ceil(content.fittingSize.height) + 26)
        cardPanel.setContentSize(size)
        cardPanel.invalidateShadow()
        followPet()
        cardPanel.orderFrontRegardless()
    }
}
