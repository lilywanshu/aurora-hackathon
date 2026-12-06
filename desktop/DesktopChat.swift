import AppKit

struct ChatBubblePlacement {
    static let barWidth: CGFloat = 286
    static let barHeight: CGFloat = 42

    let frame: NSRect
    let bar: NSRect
    let reply: NSRect?
    let facingLeft: Bool
    let pointerY: CGFloat

    init(pet: NSRect, screen: NSRect, replyHeight: CGFloat, prefersLeft: Bool) {
        let safe = screen.insetBy(dx: 8, dy: 8)
        let width = min(Self.barWidth, safe.width)
        let rightMouth = pet.minX + 115
        let leftMouth = pet.maxX - 115
        let mouthY = pet.minY + 104
        let rightSpace = safe.maxX - rightMouth - 5
        let leftSpace = leftMouth - safe.minX - 5
        if rightSpace >= width && leftSpace >= width {
            facingLeft = prefersLeft
        } else if rightSpace >= width {
            facingLeft = false
        } else if leftSpace >= width {
            facingLeft = true
        } else {
            facingLeft = leftSpace > rightSpace
        }

        let x = facingLeft ? leftMouth - 5 - width : rightMouth + 5
        let y = mouthY - Self.barHeight / 2
        let barFrame = NSRect(x: max(safe.minX, min(x, safe.maxX - width)),
                              y: max(safe.minY, min(y, safe.maxY - Self.barHeight)),
                              width: width, height: Self.barHeight)
        let gap: CGFloat = 6
        let above = safe.maxY - barFrame.maxY - gap
        let below = barFrame.minY - safe.minY - gap
        let onTop = above >= replyHeight || above >= below
        let height = min(replyHeight, onTop ? above : below)
        let replyFrame = height > 0
            ? NSRect(x: barFrame.minX, y: onTop ? barFrame.maxY + gap : barFrame.minY - height - gap,
                     width: width, height: height)
            : nil
        let windowFrame = replyFrame.map { barFrame.union($0) } ?? barFrame
        frame = windowFrame
        bar = barFrame.offsetBy(dx: -windowFrame.minX, dy: -windowFrame.minY)
        reply = replyFrame.map { $0.offsetBy(dx: -windowFrame.minX, dy: -windowFrame.minY) }
        pointerY = replyFrame.map { mouthY - $0.minY } ?? 0
    }
}

@MainActor
private final class ChatBubblePanel: NSPanel {
    var onDismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 && event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            onDismiss?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
private final class ChatComposerView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 20, yRadius: 20)
        NSColor.windowBackgroundColor.setFill()
        outline.fill()
        NSColor.separatorColor.setStroke()
        outline.lineWidth = 1
        outline.stroke()
    }
}

@MainActor
private final class ChatBubbleView: NSView {
    static let pointerWidth: CGFloat = 12
    var pointerY: CGFloat = 80
    var pointsLeft = true

    override func draw(_ dirtyRect: NSRect) {
        let left = Self.pointerWidth, right = bounds.maxX - 1
        let bottom: CGFloat = 1, top = bounds.maxY - 1
        let radius: CGFloat = 18, curve = radius * 0.55
        let tipY = max(bottom + radius + 9, min(pointerY, top - radius - 9))

        let shape = NSBezierPath()
        shape.move(to: NSPoint(x: left + radius, y: bottom))
        shape.line(to: NSPoint(x: right - radius, y: bottom))
        shape.curve(to: NSPoint(x: right, y: bottom + radius),
                    controlPoint1: NSPoint(x: right - radius + curve, y: bottom),
                    controlPoint2: NSPoint(x: right, y: bottom + radius - curve))
        shape.line(to: NSPoint(x: right, y: top - radius))
        shape.curve(to: NSPoint(x: right - radius, y: top),
                    controlPoint1: NSPoint(x: right, y: top - radius + curve),
                    controlPoint2: NSPoint(x: right - radius + curve, y: top))
        shape.line(to: NSPoint(x: left + radius, y: top))
        shape.curve(to: NSPoint(x: left, y: top - radius),
                    controlPoint1: NSPoint(x: left + radius - curve, y: top),
                    controlPoint2: NSPoint(x: left, y: top - radius + curve))
        shape.line(to: NSPoint(x: left, y: tipY + 8))
        shape.curve(to: NSPoint(x: 1, y: tipY),
                    controlPoint1: NSPoint(x: left - 2, y: tipY + 4),
                    controlPoint2: NSPoint(x: 2, y: tipY + 2))
        shape.curve(to: NSPoint(x: left, y: tipY - 8),
                    controlPoint1: NSPoint(x: 2, y: tipY - 2),
                    controlPoint2: NSPoint(x: left - 2, y: tipY - 4))
        shape.line(to: NSPoint(x: left, y: bottom + radius))
        shape.curve(to: NSPoint(x: left + radius, y: bottom),
                    controlPoint1: NSPoint(x: left, y: bottom + radius - curve),
                    controlPoint2: NSPoint(x: left + radius - curve, y: bottom))
        shape.close()
        if !pointsLeft {
            shape.transform(using: AffineTransform(m11: -1, m12: 0, m21: 0, m22: 1, tX: bounds.width, tY: 0))
        }
        NSColor.windowBackgroundColor.setFill()
        shape.fill()
        NSColor.separatorColor.setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }
}

@MainActor
final class DesktopChat: NSObject, NSTextFieldDelegate {
    private enum Intent: Int, CaseIterable {
        case listen, step

        var label: String { self == .listen ? "先听我说" : "一起想一步" }
        var key: String { self == .listen ? "listen" : "step" }
    }

    private struct Message: Codable {
        let role: String
        let content: String
    }

    private struct Prompt: Encodable {
        let messages: [Message]
        let intent: String
        let companion: String
        let conversation: ConversationTurn?
        let startTurnId: String?
    }

    private struct Conversation: Decodable {
        let id: String
        let revision: Int
    }

    private struct ConversationTurn: Encodable {
        let id: String
        let revision: Int
        let turnId: String
    }

    private struct Retry: Equatable {
        let text: String
        let intent: Intent
        let companion: DesktopLook.Companion
        let turnId: String
    }

    private struct Reply: Decodable {
        let text: String
        let conversation: Conversation?
    }

    private let base: URL
    private let panel = ChatBubblePanel(contentRect: NSRect(x: 0, y: 0, width: ChatBubblePlacement.barWidth,
                                                           height: ChatBubblePlacement.barHeight),
                                       styleMask: .borderless, backing: .buffered, defer: false)
    private let composer = ChatComposerView(frame: NSRect(x: 0, y: 0, width: ChatBubblePlacement.barWidth,
                                                         height: ChatBubblePlacement.barHeight))
    private let bubble = ChatBubbleView(frame: NSRect(x: 0, y: 48, width: ChatBubblePlacement.barWidth, height: 56))
    private weak var petWindow: NSWindow?
    private var replyLeading: NSLayoutConstraint!
    private var replyTrailing: NSLayoutConstraint!
    private var facingLeft = false
    private let replyText = NSTextView()
    private let input = NSTextField()
    private let sendButton = NSButton(title: "发送", target: nil, action: nil)
    private let modeButton = NSButton(title: "对话方式", target: nil, action: nil)
    private let replyFont = NSFont.systemFont(ofSize: 14)
    private var intent: Intent = .listen
    private var history: [Message] = []
    private var visibleReply: String?
    private var pending: Message?
    private var request: Task<Void, Never>?
    private var sendFailed = false
    private lazy var desktopKey = DesktopAccount.savedKey()
    private var pairing: DesktopAccount.Pairing?
    private var connection: Task<Void, Never>?
    private var savedChat: Conversation?
    private var retry: Retry?
    private var companion: DesktopLook.Companion = .kanshan
    var onThinking: (() -> Void)?
    var onFacing: ((Bool) -> Void)?
    var thinking: Bool { pending != nil }

    func setCompanion(_ next: DesktopLook.Companion) {
        companion = next
        panel.title = "和\(companion.name)聊聊"
        panel.setAccessibilityLabel(panel.title)
        replyText.setAccessibilityLabel("\(companion.name)的回复")
        updateControls()
    }

    init(base: URL) {
        self.base = base
        super.init()
        configure()
        updateControls()
    }

    private func configure() {
        panel.title = "和刘看山聊聊"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.setAccessibilityLabel("和刘看山聊聊")
        panel.onDismiss = { [weak self] in self?.hide() }

        let root = NSView()
        root.addSubview(composer)
        root.addSubview(bubble)
        panel.contentView = root
        configureBar()
        configureReply()
        panel.initialFirstResponder = input
    }

    private func configureBar() {
        input.isBordered = false
        input.drawsBackground = false
        input.focusRingType = .none
        input.cell?.usesSingleLineMode = true
        input.font = .systemFont(ofSize: 14)
        input.setAccessibilityLabel("消息")
        input.delegate = self
        input.target = self
        input.action = #selector(send)

        modeButton.target = self
        modeButton.action = #selector(showOptions)
        modeButton.toolTip = "对话方式"
        setIcon("text.bubble", on: modeButton, label: "对话方式")
        sendButton.target = self
        sendButton.action = #selector(send)
        sendButton.keyEquivalent = "\r"
        for button in [modeButton, sendButton] {
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.widthAnchor.constraint(equalToConstant: 28).isActive = true
            button.heightAnchor.constraint(equalToConstant: 27).isActive = true
        }

        let stack = NSStackView(views: [modeButton, input, sendButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        composer.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: composer.leadingAnchor, constant: 7),
            stack.trailingAnchor.constraint(equalTo: composer.trailingAnchor, constant: -7),
            stack.centerYAnchor.constraint(equalTo: composer.centerYAnchor),
        ])
    }

    private func configureReply() {
        bubble.isHidden = true
        replyText.isEditable = false
        replyText.isSelectable = true
        replyText.isRichText = false
        replyText.font = replyFont
        replyText.textColor = .labelColor
        replyText.drawsBackground = false
        replyText.setAccessibilityLabel("刘看山的回复")
        replyText.isVerticallyResizable = true
        replyText.autoresizingMask = [.width]
        replyText.textContainerInset = .zero
        replyText.textContainer?.lineFragmentPadding = 1
        replyText.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 244, height: 50))
        scroll.borderType = .noBorder
        replyText.frame = NSRect(origin: .zero, size: scroll.contentSize)
        scroll.documentView = replyText
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(scroll)
        replyLeading = scroll.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 24)
        replyTrailing = scroll.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -12)
        NSLayoutConstraint.activate([
            replyLeading, replyTrailing,
            scroll.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 10),
            scroll.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -10),
        ])
    }

    func toggle(nextTo pet: NSWindow) {
        if panel.isVisible { hide() }
        else { show(nextTo: pet) }
    }

    func show(nextTo pet: NSWindow) {
        petWindow = pet
        reposition()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        if !thinking { panel.makeFirstResponder(input) }
    }

    func followPet() {
        if panel.isVisible { reposition() }
    }

    private func reposition() {
        guard let pet = petWindow, let screen = pet.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let width = min(ChatBubblePlacement.barWidth, visible.width - 16) - 36
        let replyHeight: CGFloat
        if let reply = visibleReply {
            let text = (reply as NSString).boundingRect(with: NSSize(width: width - 5, height: 5_000),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: replyFont])
            replyHeight = min(152, max(56, ceil(text.height) + 23))
        } else {
            replyHeight = 0
        }
        let layout = ChatBubblePlacement(pet: pet.frame, screen: visible, replyHeight: replyHeight, prefersLeft: facingLeft)
        facingLeft = layout.facingLeft
        if panel.frame != layout.frame { panel.setFrame(layout.frame, display: false) }
        composer.frame = layout.bar
        composer.needsDisplay = true
        bubble.isHidden = layout.reply == nil
        if let replyFrame = layout.reply {
            bubble.frame = replyFrame
            bubble.pointsLeft = !facingLeft
            bubble.pointerY = layout.pointerY
            replyLeading.constant = 12 + (bubble.pointsLeft ? ChatBubbleView.pointerWidth : 0)
            replyTrailing.constant = -12 - (bubble.pointsLeft ? 0 : ChatBubbleView.pointerWidth)
            bubble.needsDisplay = true
        }
        onFacing?(facingLeft)
    }

    func hide() {
        panel.orderOut(nil)
        petWindow = nil
        visibleReply = nil
        cancel()
        onFacing?(false)
    }

    @objc private func showOptions() {
        let menu = NSMenu()
        for choice in Intent.allCases {
            let item = NSMenuItem(title: choice.label, action: #selector(selectIntent(_:)), keyEquivalent: "")
            item.target = self
            item.tag = choice.rawValue
            item.state = intent == choice ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        addMenuItem("新聊天", action: #selector(startNewChat), to: menu, enabled: !thinking && connection == nil)
        if pairing != nil {
            addMenuItem("查看连接码…", action: #selector(showPairingCode), to: menu)
        } else if desktopKey != nil {
            addMenuItem("在网页查看聊天记录", action: #selector(openChatHistory), to: menu)
            addMenuItem("断开知乎账号", action: #selector(disconnect), to: menu, enabled: !thinking && connection == nil)
        } else {
            addMenuItem("连接知乎账号…", action: #selector(connect), to: menu, enabled: !thinking && connection == nil)
        }
        menu.addItem(.separator())
        addMenuItem("收起聊天", action: #selector(dismiss), to: menu)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: modeButton.bounds.maxY + 4), in: modeButton)
    }

    private func addMenuItem(_ title: String, action: Selector, to menu: NSMenu, enabled: Bool = true) {
        menu.autoenablesItems = false
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
        menu.addItem(item)
    }

    @objc private func startNewChat() {
        history.removeAll()
        savedChat = nil
        retry = nil
        visibleReply = nil
        sendFailed = false
        updateControls()
        followPet()
    }

    private func showNotice(_ text: String) {
        visibleReply = text
        replyText.string = text
        replyText.scrollRangeToVisible(NSRange(location: 0, length: 0))
        followPet()
    }

    @objc private func openChatHistory() {
        NSWorkspace.shared.open(DesktopAccount.page("chat"))
    }

    private func openPairing(_ pairing: DesktopAccount.Pairing) -> Bool {
        let alert = NSAlert()
        alert.messageText = "桌宠连接码  \(pairing.code)"
        alert.informativeText = "打开 Aurora 网页，用知乎账号登录并输入这组连接码。之后，桌宠的新聊天会出现在网页聊天记录里。"
        alert.addButton(withTitle: "打开网页")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        return NSWorkspace.shared.open(DesktopAccount.page("desktop-link/" + pairing.id))
    }

    @objc private func showPairingCode() {
        if let pairing { _ = openPairing(pairing) }
    }

    @objc private func connect() {
        guard connection == nil, !thinking else { return }
        connection = Task { [weak self] in
            guard let self else { return }
            defer { pairing = nil; connection = nil; updateControls() }
            do {
                let started = try await DesktopAccount.start()
                pairing = started
                let deadline = Date.now.addingTimeInterval(TimeInterval(started.expiresIn))
                guard openPairing(started) else { return }
                showNotice("正在等待网页确认，可从聊天菜单重新查看连接码。")
                while Date.now < deadline {
                    try await Task.sleep(for: .seconds(3))
                    do {
                        if try await DesktopAccount.isLinked(started.key) {
                            do { try DesktopAccount.saveKey(started.key) }
                            catch {
                                try? await DesktopAccount.unlink(started.key)
                                throw error
                            }
                            desktopKey = started.key
                            startNewChat()
                            showNotice("知乎账号已连接。接下来发送的聊天会自动保存。")
                            return
                        }
                    } catch DesktopAccount.ConnectionError.keychain {
                        showNotice("无法将连接保存到钥匙串，请重新连接。")
                        return
                    } catch {
                        try Task.checkCancellation()
                    }
                }
                showNotice("连接码已过期，请从菜单重新连接。")
            } catch is CancellationError {
                return
            } catch {
                showNotice("暂时无法连接知乎账号，请稍后重试。")
            }
        }
        updateControls()
    }

    @objc private func disconnect() {
        guard let key = desktopKey, connection == nil, !thinking else { return }
        connection = Task { [weak self] in
            guard let self else { return }
            defer { connection = nil; updateControls() }
            do {
                try await DesktopAccount.unlink(key)
                DesktopAccount.clearKey()
                desktopKey = nil
                startNewChat()
                showNotice("已断开知乎账号。")
            } catch {
                showNotice("暂时无法断开连接，请稍后重试。")
            }
        }
        updateControls()
    }

    @objc private func selectIntent(_ item: NSMenuItem) {
        guard let choice = Intent(rawValue: item.tag) else { return }
        intent = choice
        updateControls()
    }

    @objc private func dismiss() { hide() }

    func controlTextDidChange(_ notification: Notification) {
        sendFailed = false
        updateControls()
    }

    private var draft: String { input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func setIcon(_ name: String, on button: NSButton, label: String) {
        button.image = NSImage(systemSymbolName: name, accessibilityDescription: label)
        button.setAccessibilityLabel(label)
    }

    private func updateControls() {
        let tooLong = draft.utf16.count > 360
        modeButton.setAccessibilityLabel("对话方式，\(intent.label)")
        modeButton.toolTip = intent.label + " · 点此切换"
        // Keep the mode menu reachable so the user can close the bar during a reply.
        input.isEnabled = !thinking
        let nickname = companion == .cloud ? "团云" : "看山"
        input.placeholderString = thinking ? "\(nickname)在想…" : "和\(nickname)说句话…"
        input.toolTip = tooLong ? "每条消息最多 360 字。" : "请用虚构的大学生活情节体验。"
        input.setAccessibilityHelp(input.toolTip)
        sendButton.isEnabled = !thinking && connection == nil && !draft.isEmpty && !tooLong
        sendButton.toolTip = sendFailed ? "暂时连不上\(nickname)，点这里重试。" : "发送"
        setIcon(sendFailed ? "arrow.clockwise" : "arrow.up.circle.fill", on: sendButton,
                label: sendFailed ? "重试发送" : "发送")
        sendButton.contentTintColor = sendFailed ? .systemOrange : .controlAccentColor
    }

    @objc private func send() {
        guard !thinking, connection == nil, !draft.isEmpty, draft.utf16.count <= 360 else { return }
        let message = Message(role: "user", content: draft)
        let key = desktopKey
        var turnId: String?
        if key != nil {
            if let previous = retry, previous.text == message.content,
               previous.intent == intent, previous.companion == companion {
                turnId = previous.turnId
            } else {
                let id = UUID().uuidString.lowercased()
                retry = Retry(text: message.content, intent: intent, companion: companion, turnId: id)
                turnId = id
            }
        }
        let ticket: ConversationTurn?
        if let savedChat, let turnId {
            ticket = ConversationTurn(id: savedChat.id, revision: savedChat.revision, turnId: turnId)
        } else {
            ticket = nil
        }
        let payload = Prompt(messages: (key == nil ? Array(history.suffix(8)) : []) + [message],
                             intent: intent.key, companion: companion.rawValue, conversation: ticket,
                             startTurnId: ticket == nil ? turnId : nil)
        pending = message
        visibleReply = nil
        sendFailed = false
        input.stringValue = ""
        updateControls()
        followPet()
        onThinking?()
        request = Task { [weak self] in
            guard let self else { return }
            // Play through the moment when the laptop opens, even after a fast response.
            async let opening: Void = Self.playLaptopOpening()
            let (reply, status) = await fetch(payload, key: key)
            await opening
            guard !Task.isCancelled else { return }
            pending = nil
            request = nil
            if let reply {
                if let conversation = reply.conversation { savedChat = conversation }
                else { history += [message, Message(role: "assistant", content: reply.text)] }
                retry = nil
                showNotice(reply.text)
            } else {
                input.stringValue = message.content
                sendFailed = true
                if status == 401, key != nil {
                    showNotice("知乎连接已失效。请从聊天菜单断开后重新连接，再发送这条消息。")
                } else if status == 409, key != nil {
                    showNotice("这段聊天已在网页更新。可以从聊天菜单新开一段，再发送这条消息。")
                }
            }
            updateControls()
            followPet()
            onThinking?()
            if panel.isKeyWindow { panel.makeFirstResponder(input) }
        }
    }

    private nonisolated static func playLaptopOpening() async {
        try? await Task.sleep(for: .milliseconds(1400))
    }

    private func cancel() {
        guard let pending else { return }
        request?.cancel()
        request = nil
        self.pending = nil
        input.stringValue = pending.content
        updateControls()
        onThinking?()
    }

    private func fetch(_ prompt: Prompt, key: String?) async -> (Reply?, Int?) {
        guard let body = try? JSONEncoder().encode(prompt) else { return (nil, nil) }
        let result: (Data, Int)
        do {
            if let key {
                result = try await DesktopAccount.send(body, using: key)
            } else {
                var call = URLRequest(url: base.appending(path: "api/chat"), cachePolicy: .reloadIgnoringLocalCacheData,
                                      timeoutInterval: 30)
                call.httpMethod = "POST"
                call.setValue("application/json", forHTTPHeaderField: "Content-Type")
                call.httpBody = body
                let (data, response) = try await URLSession.shared.data(for: call)
                guard let http = response as? HTTPURLResponse else { return (nil, nil) }
                result = (data, http.statusCode)
            }
        } catch {
            return (nil, nil)
        }
        let (data, status) = result
        guard status == 200, let reply = try? JSONDecoder().decode(Reply.self, from: data),
              !reply.text.isEmpty, key == nil || reply.conversation != nil else { return (nil, status) }
        return (reply, status)
    }
}
