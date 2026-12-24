import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// Floats over every app and Space, and never takes focus from the app the user is in.
final class FloatingPanel: NSPanel {
    var allowsKey = false
    var onEscape: () -> Void = {}
    init(size: CGSize) {
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { allowsKey }
    override func cancelOperation(_ sender: Any?) { onEscape() }
}

/// Takes clicks and drags on the body only, so the empty corners stay click-through.
final class CharacterHost: NSView {
    var onClick: () -> Void = {}
    var onDrag: (Bool) -> Void = { _ in }
    var onGrab: () -> Void = {}
    /// Released while moving: the velocity in points per second.
    var onThrow: (CGVector) -> Void = { _ in }
    private var trail: [(time: TimeInterval, at: CGPoint)] = []
    var onMoved: () -> Void = {}
    var makeMenu: () -> NSMenu = { NSMenu() }
    private var grab: CGPoint?
    private var moved = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview), w = bounds.width
        return CGRect(x: w * 0.3, y: w * 0.06, width: w * 0.4, height: w * 0.46).contains(p) ? self : nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { 
        onGrab()
        grab = event.locationInWindow
        moved = false
        trail = []
    }
    override func mouseDragged(with event: NSEvent) {
        guard let grab, let window else { return }
        let m = NSEvent.mouseLocation, to = CGPoint(x: m.x - grab.x, y: m.y - grab.y)
        if !moved {
            guard hypot(to.x - window.frame.minX, to.y - window.frame.minY) > 4 else { return }
            moved = true
            onDrag(true)
        }
        window.setFrameOrigin(to)
        trail.append((event.timestamp, m))
        trail.removeAll { event.timestamp - $0.time > 0.1 }
        onMoved()
    }
    override func mouseUp(with event: NSEvent) {
        if moved {
            var v = CGVector.zero
            if let a = trail.first, event.timestamp - a.time > 0.01, event.timestamp - (trail.last?.time ?? 0) < 0.06 {
                let m = NSEvent.mouseLocation, dt = event.timestamp - a.time
                v = CGVector(dx: (m.x - a.at.x) / dt, dy: (m.y - a.at.y) / dt)
            }
            if hypot(v.dx, v.dy) > 900 { onThrow(v) } else { onDrag(false) }
        } else if grab != nil { onClick() }
        grab = nil
    }
    override func rightMouseDown(with event: NSEvent) { NSMenu.popUpContextMenu(makeMenu(), with: event, for: self) }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = AppModel()
    private let pet = FloatingPanel(size: CGSize(width: 240, height: 240))
    private let chat = FloatingPanel(size: CGSize(width: 370, height: 450))
    private var statusItem: NSStatusItem!
    private var hotKey: EventHotKeyRef?
    private var holdTimer: Timer?
    private var holding = false

    func applicationDidFinishLaunching(_ note: Notification) {
        let host = CharacterHost(frame: CGRect(origin: .zero, size: pet.frame.size))
        let view = NSHostingView(rootView: CharacterView(engine: model.engine, model: model))
        view.frame = host.bounds
        view.autoresizingMask = [.width, .height]
        host.addSubview(view)
        host.onClick = { [weak self] in self?.model.engine.hop(); self?.model.touch(); self?.toggleChat() }
        host.onDrag = { [weak self] on in self?.model.setDragging(on); if !on { self?.dropped() } }
        host.onGrab = { [weak self] in self?.stopMotion() }
        host.onThrow = { [weak self] in self?.fly($0) }
        host.onMoved = { [weak self] in self?.placeChat() }
        host.makeMenu = { [weak self] in self?.menu() ?? NSMenu() }
        pet.contentView = host
        pet.setFrameOrigin(savedOrigin())
        keepOnScreen()
        pet.orderFrontRegardless()

        chat.allowsKey = true
        chat.hasShadow = true
        chat.contentView = NSHostingView(rootView: ChatView(model: model) { [weak self] in self?.chat.orderOut(nil) })
        chat.onEscape = { [weak self] in
            guard let self else { return }
            if self.model.busy || self.model.listening { self.model.stopEverything() } else { self.chat.orderOut(nil) }
        }
        model.showChat = { [weak self] focus in self?.openChat(focus: focus) }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "face.smiling.inverse", accessibilityDescription: "Zaki")
        let m = NSMenu()
        m.delegate = self
        statusItem.menu = m

        registerHotKey()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.keepOnScreen() }
        // Polling the pointer needs no Accessibility permission, unlike a global event monitor.
        let look = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.lookAtCursor() }
        look.tolerance = 0.03
        RunLoop.main.add(look, forMode: .common)
        let tricks = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.maybeTrick() }
        tricks.tolerance = 0.3
        RunLoop.main.add(tricks, forMode: .common)
        model.engine.poof()
        model.engine.play(.wave)
        if !UserDefaults.standard.bool(forKey: "greeted") {
            UserDefaults.standard.set(true, forKey: "greeted")
            openChat(focus: false)
        }
    }

    func applicationWillTerminate(_ note: Notification) { model.brain.stop(forget: true) }

    // MARK: windows

    private func toggleChat() { chat.isVisible ? chat.orderOut(nil) : openChat(focus: true) }

    private func openChat(focus: Bool) {
        if !model.visible { setVisible(true) }
        placeChat()
        if focus {
            chat.makeKeyAndOrderFront(nil)
            DispatchQueue.main.async { NotificationCenter.default.post(name: .focusZakiInput, object: nil) }
        } else if !chat.isVisible {
            chat.orderFrontRegardless()
        }
    }

    private func placeChat() {
        guard let area = (pet.screen ?? NSScreen.main)?.visibleFrame else { return }
        let p = pet.frame, s = chat.frame.size
        let x = p.midX > area.midX ? p.minX - s.width + 52 : p.maxX - 52
        chat.setFrameOrigin(CGPoint(x: min(max(x, area.minX + 8), area.maxX - s.width - 8),
                                    y: min(max(p.minY + 12, area.minY + 8), area.maxY - s.height - 8)))
    }

    private func savedOrigin() -> CGPoint {
        if let s = UserDefaults.standard.string(forKey: "stageOrigin") { return NSPointFromString(s) }
        let a = NSScreen.main?.visibleFrame ?? .zero
        return CGPoint(x: a.maxX - pet.frame.width + 24, y: a.minY + 4)
    }

    private func dropped() {
        keepOnScreen()
        UserDefaults.standard.set(NSStringFromPoint(pet.frame.origin), forKey: "stageOrigin")
        model.engine.hop()
    }

    private func keepOnScreen() {
        let center = CGPoint(x: pet.frame.midX, y: pet.frame.midY)
        guard let a = (NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main)?.visibleFrame else { return }
        let r = roam(a), o = pet.frame.origin
        pet.setFrameOrigin(CGPoint(x: min(max(o.x, r.minX), r.maxX), y: min(max(o.y, r.minY), r.maxY)))
        placeChat()
    }

    /// Where the window's origin may go so the body stays on screen; its empty margins may hang off the edge.
    private func roam(_ a: CGRect) -> CGRect {
        CGRect(x: a.minX - 60, y: a.minY - 6, width: a.width - pet.frame.width + 120, height: a.height - pet.frame.height + 86)
    }

    // MARK: moving about

    private var motion: Timer?
    private var nextTrick = Date().addingTimeInterval(20)

    private func stopMotion() {
        motion?.invalidate()
        motion = nil
        model.engine.walking = 0
        model.engine.tumble = nil
    }

    private func move(_ step: @escaping (Double) -> Void) {
        stopMotion()
        var last = Date()
        let t = Timer(timeInterval: 1 / 60, repeats: true) { _ in
            let now = Date(), dt = min(0.05, now.timeIntervalSince(last))
            last = now
            step(dt)
        }
        motion = t
        RunLoop.main.add(t, forMode: .common)
    }

    /// Thrown: fall, bounce off the screen edges, and sit up dizzy.
    private func fly(_ v0: CGVector) {
        guard let area = (pet.screen ?? NSScreen.main)?.visibleFrame else { return model.setDragging(false) }
        let r = roam(area)
        var v = CGVector(dx: min(max(v0.dx, -3200), 3200), dy: min(max(v0.dy, -3200), 3200)), angle = 0.0
        move { [weak self] dt in
            guard let self else { return }
            v.dy -= 2600 * dt
            var o = self.pet.frame.origin
            o.x += v.dx * dt
            o.y += v.dy * dt
            if o.x < r.minX || o.x > r.maxX { v.dx *= -0.7; o.x = min(max(o.x, r.minX), r.maxX) }
            if o.y > r.maxY { v.dy = -abs(v.dy) * 0.5; o.y = r.maxY }
            var landed = false
            if o.y < r.minY {
                o.y = r.minY
                v.dy = abs(v.dy) * 0.55
                v.dx *= 0.72
                landed = v.dy < 130
            }
            angle += v.dx * dt * 0.75
            self.model.engine.tumble = angle
            self.pet.setFrameOrigin(o)
            self.placeChat()
            if landed {
                self.stopMotion()
                self.model.setDragging(false)
                self.dropped()
                self.model.engine.play(.dizzy)
            }
        }
    }

    /// Walks a little way along the screen and comes back.
    private func stroll() {
        guard let area = (pet.screen ?? NSScreen.main)?.visibleFrame else { return }
        let r = roam(area), home = pet.frame.origin.x
        var way = home > r.midX ? -1.0 : 1.0
        let far = min(max(home + way * .random(in: 140...380), r.minX), r.maxX)
        var returning = false, pause = 0.0
        move { [weak self] dt in
            guard let self else { return }
            guard self.model.mood == .idle, !self.chat.isVisible, !self.model.engine.petted else { return self.stopMotion() }
            if pause > 0 { pause -= dt; self.model.engine.walking = 0; return }
            self.model.engine.walking = way
            var o = self.pet.frame.origin
            o.x += way * 62 * dt
            let goal = returning ? home : far
            if (goal - o.x) * way <= 0 {
                o.x = goal
                if returning { self.stopMotion() } else { returning = true; way = -way; pause = 1.6 }
            }
            self.pet.setFrameOrigin(o)
        }
    }

    private func maybeTrick() {
        guard model.tricks, model.visible, model.mood == .idle, !chat.isVisible, motion == nil, model.engine.act == nil,
              !model.engine.petted, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        if model.idleSeconds > 170 { return model.engine.play(.yawn) }
        guard Date() > nextTrick else { return }
        nextTrick = Date().addingTimeInterval(.random(in: 18...40))
        if Int.random(in: 0..<4) == 0 { stroll() } else { model.engine.play(Act.spontaneous.randomElement()!) }
    }

    private func setVisible(_ on: Bool) {
        model.visible = on
        if on { pet.orderFrontRegardless() } else { pet.orderOut(nil); chat.orderOut(nil) }
    }

    private var lastMouse = CGPoint.zero
    private func lookAtCursor() {
        guard model.visible else { return }
        let m = NSEvent.mouseLocation
        let dx = m.x - pet.frame.midX, dy = pet.frame.minY + 68 - m.y, d = max(1, hypot(dx, dy))
        let reach = min(1, d / 220)
        model.engine.cursor = CGPoint(x: dx / d * reach, y: dy / d * reach)
        model.engine.petted = d < 45 && !chat.isVisible
        // Coming close wakes it up.
        if m != lastMouse, d < 140 { model.touch() }
        lastMouse = m
    }

    // MARK: hotkey: tap to type, hold to talk

    private func registerHotKey() {
        var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            let app = Unmanaged<AppDelegate>.fromOpaque(me!).takeUnretainedValue()
            GetEventKind(event) == UInt32(kEventHotKeyPressed) ? app.keyDown() : app.keyUp()
            return noErr
        }, 2, &types, Unmanaged.passUnretained(self).toOpaque(), nil)
        let status = RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey | shiftKey),
                                         EventHotKeyID(signature: 0x5A414B49, id: 1),
                                         GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr {
            model.lines.append(ChatLine(kind: .problem, text: "Another app already uses ⇧⌥Space, so click me instead."))
        }
    }

    private func keyDown() {
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            guard let self, !self.model.busy, !self.model.listening else { return }
            self.holding = true
            self.openChat(focus: false)
            self.model.startListening(autoStop: false)
        }
    }

    private func keyUp() {
        if holding { holding = false; model.finishListening() }
        else if holdTimer?.isValid == true { toggleChat() }
        holdTimer?.invalidate()
    }

    // MARK: menu

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        for item in menu().items { item.menu?.removeItem(item); m.addItem(item) }
    }

    private func menu() -> NSMenu {
        let m = NSMenu()
        func add(_ title: String, on: Bool = false, to menu: NSMenu, _ run: @escaping () -> Void) {
            let i = BlockItem(title, run)
            i.state = on ? .on : .off
            menu.addItem(i)
        }
        func submenu(_ title: String, _ options: [(String, String)], _ current: String, _ pick: @escaping (String) -> Void) {
            let sub = NSMenu()
            for (name, value) in options { add(name, on: value == current, to: sub) { pick(value) } }
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            i.submenu = sub
            m.addItem(i)
        }
        add("Talk to Zaki  (⇧⌥Space)", to: m) { [weak self] in self?.openChat(focus: true) }
        add(model.visible ? "Hide Zaki" : "Show Zaki", to: m) { [weak self] in self.map { $0.setVisible(!$0.model.visible) } }
        let show = NSMenu()
        for a in Act.allCases where a != .dizzy {
            add(a.rawValue.capitalized, to: show) { [weak self] in self?.model.touch(); self?.model.engine.play(a) }
        }
        show.addItem(.separator())
        add("Go for a Walk", to: show) { [weak self] in self?.chat.orderOut(nil); self?.model.touch(); self?.stroll() }
        add("Confetti", to: show) { [weak self] in self?.model.touch(); self?.model.engine.celebrate() }
        let showItem = NSMenuItem(title: "Do a Trick", action: nil, keyEquivalent: "")
        showItem.submenu = show
        m.addItem(showItem)
        add("Tricks on His Own", on: model.tricks, to: m) { [weak self] in self?.model.tricks.toggle() }
        add("New Chat", to: m) { [weak self] in self?.model.newChat() }
        m.addItem(.separator())
        add("Read Replies Aloud", on: model.voiceOn, to: m) { [weak self] in self?.model.voiceOn.toggle() }
        submenu("I Speak", [("English", "en-US"), ("Arabic (Egypt)", "ar-EG")], model.language) { [weak self] in self?.model.language = $0 }
        submenu("Brain", [("Haiku (fastest)", "haiku"), ("Sonnet", "sonnet"), ("Opus (smartest)", "opus")],
                model.chatModel) { [weak self] in self?.model.chatModel = $0 }
        add("Use My Claude Connectors (Gmail, Calendar…)", on: model.connectors, to: m) { [weak self] in self?.model.connectors.toggle() }
        m.addItem(.separator())
        add("Open at Login", on: SMAppService.mainApp.status == .enabled, to: m) { [weak self] in
            do {
                if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
                else { try SMAppService.mainApp.register() }
            } catch {
                self?.model.lines.append(ChatLine(kind: .problem, text: "Couldn't change that: \(error.localizedDescription)"))
                self?.openChat(focus: false)
            }
        }
        add("Quit Zaki", to: m) { NSApp.terminate(nil) }
        return m
    }
}

final class BlockItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("not used") }
    @objc private func fire() { run() }
}

@main
enum Main {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--selftest") { SelfTest.run() }
        if let i = args.firstIndex(of: "--render"), i + 1 < args.count { SelfTest.render(to: args[i + 1]) }
        if let i = args.firstIndex(of: "--demo"), i + 1 < args.count { SelfTest.demo(to: args[i + 1]) }
        let app = NSApplication.shared
        // Without this, a write racing the CLI's exit would kill the app.
        signal(SIGPIPE, SIG_IGN)
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
