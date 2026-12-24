import AppKit
import SwiftUI

struct ChatLine: Identifiable {
    enum Kind { case user, zaki, action, problem }
    let id = UUID()
    let kind: Kind
    var text: String
}

final class AppModel: ObservableObject {
    @Published var lines: [ChatLine] = []
    @Published var draft = ""
    @Published var requests: [PermissionRequest] = []
    @Published var busy = false
    @Published var listening = false
    @Published var mood: Mood = .idle { didSet { engine.mood = mood } }
    @Published var visible = true
    @Published var voiceOn: Bool { didSet { defaults.set(voiceOn, forKey: "voice"); if !voiceOn { speaker.stop() } } }
    @Published var language: String { didSet { defaults.set(language, forKey: "language") } }
    @Published var chatModel: String { didSet { defaults.set(chatModel, forKey: "model"); reconfigure() } }
    @Published var connectors: Bool { didSet { defaults.set(connectors, forKey: "connectors"); reconfigure() } }

    @Published var lively = false
    @Published var tricks: Bool { didSet { defaults.set(tricks, forKey: "tricks") } }

    let engine = CharacterEngine()
    let brain = Brain()
    let listener = Listener()
    let speaker = Speaker()
    var showChat: (_ focus: Bool) -> Void = { _ in }

    private let defaults = UserDefaults.standard
    private var speaking = false
    private var working = false
    private var dragging = false
    private var momentary: Mood?
    private var momentaryToken = 0
    private var lastActivity = Date()
    private var replyOpen = false
    /// Used a tool this turn and was not refused: worth a victory hop.
    private var achieved = false
    private var refused = false
    private var tag = TrickTag()
    var idleSeconds: Double { Date().timeIntervalSince(lastActivity) }
    private var frontApp = ""

    init() {
        voiceOn = defaults.object(forKey: "voice") as? Bool ?? true
        language = defaults.string(forKey: "language") ?? "en-US"
        chatModel = defaults.string(forKey: "model") ?? "sonnet"
        connectors = defaults.bool(forKey: "connectors")
        tricks = defaults.object(forKey: "tricks") as? Bool ?? true
        engine.onActChange = { [weak self] on in DispatchQueue.main.async { self?.lively = on } }
        brain.config.model = chatModel
        brain.config.useConnectors = connectors
        brain.onEvent = { [weak self] in self?.handle($0) }
        listener.onPartial = { [weak self] in self?.draft = $0 }
        listener.onLevel = { [weak self] l in
            guard let e = self?.engine else { return }
            e.micLevel += (l - e.micLevel) * 0.4
        }
        listener.onDone = { [weak self] text in
            guard let self else { return }
            self.listening = false
            if text.isEmpty { self.draft = ""; self.refreshMood() } else { self.submit(text) }
        }
        listener.onProblem = { [weak self] why in
            self?.listening = false
            self?.problem(why)
        }
        speaker.onChange = { [weak self] on in
            self?.speaking = on
            self?.touch()
        }
        speaker.onWord = { [weak self] in self?.engine.word() }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.refreshMood() }
    }

    func submit(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        speaker.stop()
        draft = ""
        lines.append(ChatLine(kind: .user, text: text))
        if lines.count > 200 { lines.removeFirst(lines.count - 200) }
        busy = true
        working = false
        achieved = false
        refused = false
        replyOpen = false
        if let app = NSWorkspace.shared.frontmostApplication, app != .current { frontApp = app.localizedName ?? "" }
        let now = Date().formatted(date: .abbreviated, time: .shortened)
        touch()
        brain.send("<context>In front: \(frontApp.isEmpty ? "unknown" : frontApp). Time: \(now).</context>\n\(text)")
    }

    func startListening(autoStop: Bool) {
        guard !busy, !listening else { return }
        speaker.stop()
        draft = ""
        listening = true
        touch()
        listener.start(locale: language, autoStop: autoStop)
    }

    func finishListening() { listener.finish() }

    /// Stops whatever is happening: speech, recording, or the task itself.
    func stopEverything() {
        speaker.stop()
        if listening { listener.cancel(); listening = false; draft = "" }
        if busy {
            refused = true
            requests.forEach { brain.answer($0, allow: false) }
            requests = []
            brain.interrupt()
        }
        touch()
    }

    func newChat() {
        stopEverything()
        brain.stop(forget: true)
        lines = []
        busy = false
        touch()
    }

    func answer(_ r: PermissionRequest, allow: Bool, forSession: Bool = false) {
        guard requests.contains(where: { $0.id == r.id }) else { return }
        requests.removeAll { $0.id == r.id }
        if !allow { refused = true }
        brain.answer(r, allow: allow, forSession: forSession)
        touch()
    }

    func setDragging(_ on: Bool) { dragging = on; touch() }

    /// Any sign of life resets the sleep timer.
    func touch() { lastActivity = Date(); refreshMood() }

    private func reconfigure() {
        brain.config.model = chatModel
        brain.config.useConnectors = connectors
        if busy { stopEverything(); busy = false }
        brain.stop(forget: false)
    }

    private func handle(_ event: BrainEvent) {
        switch event {
        case .ready: break
        case .textStart:
            // Text after a tool call is a new bubble; finish speaking the previous sentence first.
            speaker.flush()
            replyOpen = false
            tag = TrickTag()
        case .textDelta(let delta):
            working = false
            let (trick, t) = tag.feed(delta)
            if let trick { engine.play(trick) }
            if t.isEmpty { break }
            say(t)
        case .tool(let name, let what):
            engine.work = WorkStyle(tool: name)
            achieved = true
            working = true
            replyOpen = false
            lines.append(ChatLine(kind: .action, text: what))
        case .permission(let r):
            requests.append(r)
            showChat(false)
        case .permissionCancelled(let id):
            requests.removeAll { $0.id == id }
        case .finished(let error):
            let held = tag.flush()
            if !held.isEmpty { say(held) }
            speaker.flush()
            settle()
            if let error { problem(error) } else {
                showChat(false)
                if achieved, !refused, engine.act == nil { flash(.happy, 1.8); engine.celebrate() }
            }
        case .exited(let why):
            settle()
            problem(why)
        }
        touch()
    }

    private func say(_ t: String) {
        if replyOpen, let i = lines.indices.last, lines[i].kind == .zaki { lines[i].text += t }
        else { lines.append(ChatLine(kind: .zaki, text: t)); replyOpen = true }
        if voiceOn, busy { speaker.feed(t) }
    }

    private func settle() {
        busy = false
        working = false
        replyOpen = false
        requests = []
    }

    private func problem(_ text: String) {
        lines.append(ChatLine(kind: .problem, text: text))
        showChat(false)
        flash(.worried, 3)
    }

    private func flash(_ m: Mood, _ seconds: Double) {
        momentary = m
        momentaryToken += 1
        let mine = momentaryToken
        refreshMood()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            if self.momentaryToken == mine { self.momentary = nil; self.refreshMood() }
        }
    }

    private func refreshMood() {
        let next: Mood
        if dragging { next = .dragged }
        else if !requests.isEmpty { next = .asking }
        else if listening { next = .listening }
        else if let momentary { next = momentary }
        else if speaking { next = .speaking }
        else if busy { next = working ? .working : .thinking }
        else if Date().timeIntervalSince(lastActivity) > 180 { next = .sleeping }
        else { next = .idle }
        if next != mood { mood = next }
    }
}
