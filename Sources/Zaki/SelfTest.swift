import AppKit
import SwiftUI

/// XCTest needs full Xcode, so checks run from the binary: `Zaki --selftest` and `Zaki --render out.png`.
enum SelfTest {
    static func run() -> Never {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print(ok ? "ok    \(name)" : "FAIL  \(name)")
            if !ok { failures += 1 }
        }

        var c = SentenceChunker()
        var said: [String] = []
        for d in ["Hel", "lo there. It is 3.5 GB", "! Next\n```\nrm x. y\n", "```\nDone"] { said += c.feed(d) }
        if let r = c.flush() { said.append(r) }
        check("sentences split, decimals kept, code skipped", said == ["Hello there.", "It is 3.5 GB!", "Next", "Done"])
        check("markdown removed from speech",
              SentenceChunker.spoken("- **Hi** [site](https://a.b) `x`") == "Hi site x")

        let ask = #"{"type":"control_request","request_id":"r","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"touch a","description":"Make a"},"permission_suggestions":[{"type":"addRules","destination":"localSettings"},{"type":"setMode","mode":"acceptEdits"}]}}"#
        if case .permission(let r)? = Brain.parse(Data(ask.utf8)).first {
            check("permission shows the full command", r.detail == "touch a" && r.summary == "Make a")
            check("chat-wide allow is session-only and never changes mode",
                  r.sessionRules.count == 1 && r.sessionRules[0]["destination"] as? String == "session")
        } else { check("permission parsed", false) }
        check("garbage ignored", Brain.parse(Data("not json".utf8)).isEmpty)

        func tagged(_ parts: [String]) -> (Act?, String) {
            var t = TrickTag(), act: Act?, out = ""
            for p in parts { let (a, s) = t.feed(p); act = act ?? a; out += s }
            return (act, out + t.flush())
        }
        check("trick tag split across chunks", tagged(["[", "[dan", "ce]", "] Sure!"]) == (.dance, "Sure!"))
        check("ordinary brackets untouched", tagged(["[[1, 2]]", " is a matrix"]) == (nil, "[[1, 2]] is a matrix")
              && tagged(["[link](x)"]) == (nil, "[link](x)"))
        for a in Act.allCases {
            let e = CharacterEngine()
            e.play(a)
            for _ in 0..<Int((a.length + 1.5) * 60) { e.step(1 / 60) }
            let s = e.stage, rest = abs(s.lift) + abs(s.x) + abs(s.turn) + abs(s.flip) + abs(s.tall - 1) + abs(s.size - 1)
            check("\(a.rawValue) ends back at rest", e.act == nil && rest < 0.05 && e.pose.v.allSatisfy { $0.isFinite && abs($0) < 40 })
        }

        let thrown = CharacterEngine()
        thrown.tumble = 530
        thrown.step(1 / 60)
        thrown.tumble = nil
        thrown.play(.dizzy)
        for _ in 0..<60 { thrown.step(1 / 60) }
        check("sits up while dizzy after a throw", thrown.act == .dizzy && abs(thrown.stage.flip) < 1)

        if CommandLine.arguments.contains("--offline") { exit(failures == 0 ? 0 : 1) }
        // Real conversation: a denied write must not happen, an allowed one must, and Stop must stop.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zaki-test-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let brain = Brain()
        brain.config.folder = dir
        var allow = false, asked = 0, text = "", done = false, problem: String?, interruptOnText = false
        brain.onEvent = { e in
            switch e {
            case .permission(let r): asked += 1; brain.answer(r, allow: allow)
            case .textDelta(let t):
                text += t
                if interruptOnText { interruptOnText = false; brain.interrupt() }
            case .finished(let e): problem = e; done = true
            case .exited(let e): problem = e; done = true
            default: break
            }
        }
        func turn(_ s: String) {
            text = ""; done = false; problem = nil
            brain.send(s)
            let limit = Date().addingTimeInterval(60)
            while !done, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            if !done { problem = "timed out" }
        }
        let file = dir.appendingPathComponent("a.txt").path
        turn("Run exactly this with Bash: touch a.txt")
        check("deny blocks the action (asked \(asked)x)", asked > 0 && problem == nil && !FileManager.default.fileExists(atPath: file))
        allow = true
        turn("I changed my mind, I approve now. Run it again: touch a.txt")
        check("allow runs the action", problem == nil && FileManager.default.fileExists(atPath: file))
        interruptOnText = true
        turn("Without tools, write a 1500 word story about a lighthouse.")
        check("stop interrupts a reply (\(text.count) chars)", problem == nil && text.count < 3000)
        brain.stop(forget: false)
        turn("In one word: which command did I ask you to run at the start?")
        check("conversation resumes after a restart: \(text)", problem == nil && text.lowercased().contains("touch"))
        turn("Do a backflip for me!")
        check("asking for a trick triggers it: \(text.prefix(40))", tagged([text]).0 == .backflip)
        if let problem { print("last problem: \(problem)") }
        brain.stop(forget: true)
        try? FileManager.default.removeItem(at: dir)
        print(failures == 0 ? "all passed" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    /// Drives the real app model and chat window through a denied action, and saves pictures of the
    /// approval card and the finished chat.
    static func demo(to folder: String) -> Never {
        _ = NSApplication.shared
        let model = AppModel()
        let voice = model.voiceOn
        model.voiceOn = false
        let panel = FloatingPanel(size: CGSize(width: 370, height: 450))
        let view = NSHostingView(rootView: ChatView(model: model) {})
        panel.contentView = view
        var moods: [Mood] = []
        func spin(_ seconds: Double, until stop: () -> Bool) {
            let limit = Date().addingTimeInterval(seconds)
            while !stop(), Date() < limit {
                RunLoop.main.run(until: Date().addingTimeInterval(0.03))
                if moods.last != model.mood { moods.append(model.mood) }
            }
        }
        func shot(_ name: String) {
            spin(0.5) { false }
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
        }
        model.submit("Use Bash to run exactly: touch ~/zaki-demo-file.txt")
        spin(40) { !model.requests.isEmpty || !model.busy }
        let asked = model.requests.first
        shot("card.png")
        if let asked { model.answer(asked, allow: false) }
        spin(40) { !model.busy }
        shot("reply.png")
        spin(3) { model.mood == .idle }
        print("moods:", moods.map(\.rawValue).joined(separator: " > "))
        model.lines.forEach { print("\($0.kind): \($0.text)") }
        model.voiceOn = voice
        model.brain.stop(forget: true)
        let clean = !FileManager.default.fileExists(atPath: NSHomeDirectory() + "/zaki-demo-file.txt")
        let ok = asked != nil && !model.busy && clean && model.lines.last?.kind == .zaki
        print(ok ? "passed" : "FAILED")
        exit(ok ? 0 : 1)
    }

    /// Draws every mood into one picture.
    @MainActor static func render(to path: String) -> Never {
        let engines = Mood.allCases.map { mood -> (Mood, CharacterEngine) in
            let e = CharacterEngine()
            e.mood = mood
            e.micLevel = 0.6
            for i in 0..<(mood == .happy ? 14 : 100) {
                if i % 6 == 0, mood == .speaking { e.word() }
                e.step(1 / 60)
            }
            return (mood, e)
        }
        var cells = engines.map { ($0.0.rawValue, $0.1) }
        for (name, style) in [("search", WorkStyle.search), ("write", .write), ("web", .web)] {
            let e = CharacterEngine()
            e.work = style
            e.mood = .working
            for _ in 0..<150 { e.step(1 / 60) }
            cells.append((name, e))
        }
        let walker = CharacterEngine()
        walker.walking = 1
        for _ in 0..<70 { walker.step(1 / 60) }
        cells.append(("walk", walker))
        for act in Act.allCases {
            for part in [0.25, 0.5, 0.75] {
                let e = CharacterEngine()
                for _ in 0..<30 { e.step(1 / 60) }
                e.play(act)
                for _ in 0..<Int(act.length * part * 60) { e.step(1 / 60) }
                cells.append(("\(act.rawValue) \(Int(part * 100))%", e))
            }
        }
        let sheet = LazyVGrid(columns: Array(repeating: GridItem(.fixed(150)), count: 10)) {
            ForEach(cells, id: \.0) { name, e in
                VStack(spacing: 0) {
                    Canvas { c, s in e.draw(c, s) }.frame(width: 150, height: 150)
                    Text(name).font(.caption).foregroundColor(.white)
                }
            }
        }.padding().background(Color(red: 0.25, green: 0.28, blue: 0.38))
        let r = ImageRenderer(content: sheet)
        guard let cg = r.cgImage,
              let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { exit(1) }
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { print(error); exit(1) }
        exit(0)
    }
}
