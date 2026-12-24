import SwiftUI

enum Mood: String, CaseIterable {
    case idle, sleeping, listening, thinking, working, speaking, asking, happy, worried, dragged
}

/// Every animated quantity. Moods set targets; springs carry the drawing there.
struct Pose {
    static let count = 18
    var v = [Double](repeating: 0, count: Pose.count)
    subscript(_ k: Key) -> Double {
        get { v[k.rawValue] }
        set { v[k.rawValue] = newValue }
    }
    enum Key: Int {
        case squash, lift, tilt, eyeOpen, lookX, lookY, mouth, smile, brow, armL, armR
        case glow, laptop, joy, sway, warm, zzz, prop
    }
}

final class CharacterEngine {
    var mood: Mood = .idle {
        didSet {
            guard mood != oldValue else { return }
            moodSince = clock
            if ![.idle, .happy, .speaking, .thinking].contains(mood) { play(nil) }
        }
    }
    private(set) var act: Act?
    private var actTime = 0.0
    var onActChange: (Bool) -> Void = { _ in }
    var stage = Stage()
    var particles: [Particle] = []
    var work: WorkStyle = .laptop
    /// -1 or 1 while strolling left or right.
    var walking = 0.0
    /// Rotation in degrees while flying through the air after a throw.
    var tumble: Double?
    private var nextHeart = 0.0
    /// Cursor position relative to the face, each axis about -1...1.
    var cursor = CGPoint.zero
    var petted = false
    var micLevel = 0.0

    private(set) var pose = Pose()
    private var velocity = [Double](repeating: 0, count: Pose.count)
    private(set) var clock = 0.0
    private var moodSince = 0.0
    private var last: Date?
    private var nextBlink = 2.0
    private var glanceUntil = 0.0
    private var nextGlance = 6.0
    private var glance = CGPoint.zero
    private var mouthPulse = 0.0
    private var hopStart = -10.0

    init() { pose[.eyeOpen] = 1; pose[.smile] = 0.5 }

    func play(_ a: Act?) {
        guard a != nil || act != nil else { return }
        act = a
        actTime = 0
        onActChange(a != nil)
    }

    func word() { mouthPulse = Double.random(in: 0.65...1) }
    func hop() { hopStart = clock }

    func advance(to date: Date) {
        let dt = min(0.05, max(0, last.map { date.timeIntervalSince($0) } ?? 0))
        last = date
        step(dt)
    }

    func step(_ dt: Double) {
        guard dt > 0 else { return }
        clock += dt
        mouthPulse *= exp(-dt * 7)
        var goal = target()
        if let act {
            actTime += dt
            if actTime < act.length { perform(act, actTime, dt, &goal) } else { play(nil) }
        }
        // Dizzy starts where a throw ended, so he has to sit back up during it.
        if act == nil || act == .dizzy { stage.settle(dt, turnGoal: walking * 0.42) }
        if let tumble { stage.flip = tumble }
        for i in particles.indices { particles[i].step(dt) }
        particles.removeAll { $0.age >= $0.life }
        let n = max(1, Int((dt / 0.008).rounded(.up))), h = dt / Double(n)
        for _ in 0..<n {
            for i in 0..<Pose.count {
                // Eyes and mouth are snappy; the body and antenna are loose and overshoot.
                let (k, damping): (Double, Double)
                switch Pose.Key(rawValue: i)! {
                case .eyeOpen, .mouth: (k, damping) = (900, 52)
                case .sway: (k, damping) = (90, 5)
                case .squash, .lift, .tilt: (k, damping) = (260, 17)
                case .glow, .warm, .zzz: (k, damping) = (60, 15)
                default: (k, damping) = (170, 19)
                }
                velocity[i] += (k * (goal.v[i] - pose.v[i]) - damping * velocity[i]) * h
                pose.v[i] += velocity[i] * h
            }
        }
    }

    private func target() -> Pose {
        let t = clock, since = clock - moodSince
        var p = Pose()
        p[.eyeOpen] = 1
        p[.smile] = 0.5
        p[.squash] = sin(t * 2.1) * 0.018
        p[.lookX] = cursor.x
        p[.lookY] = cursor.y
        p[.glow] = 0.25

        switch mood {
        case .idle:
            if t > nextGlance {
                glance = CGPoint(x: .random(in: -1...1), y: .random(in: -0.5...0.4))
                glanceUntil = t + .random(in: 0.7...1.6)
                nextGlance = t + .random(in: 5...12)
            }
            if t < glanceUntil {
                p[.lookX] = glance.x
                p[.lookY] = glance.y
                p[.tilt] = glance.x * 4
            }
            if walking != 0 {
                p[.lookX] = walking * 0.8
                p[.lookY] = 0
                p[.lift] = abs(sin(t * 11)) * 4
                p[.tilt] = sin(t * 11) * 4
                p[.armL] = 0.2 + sin(t * 11) * 0.2
                p[.armR] = 0.2 - sin(t * 11) * 0.2
            } else if petted, act == nil {
                p[.joy] = 1
                p[.smile] = 1
                p[.tilt] = sin(t * 5) * 4
                if t > nextHeart {
                    nextHeart = t + 0.38
                    particles.append(Particle(kind: .heart, x: 100 + .random(in: -48...48), y: 66, vx: .random(in: -10...10),
                                              vy: -46, life: 1.3, size: .random(in: 13...21), color: Self.coral))
                }
            }
        case .sleeping:
            p[.eyeOpen] = 0
            p[.smile] = 0.25
            p[.squash] = -0.09 + sin(t * 1.2) * 0.035
            p[.tilt] = 5
            p[.lookX] = 0
            p[.lookY] = 0.3
            p[.glow] = 0
            p[.zzz] = 1
        case .listening:
            p[.tilt] = -7
            p[.brow] = 0.8
            p[.armR] = 0.75
            p[.glow] = 0.6 + micLevel * 0.4
            p[.squash] = 0.04 + micLevel * 0.05
            p[.smile] = 0.35
        case .thinking:
            p[.lookX] = 0.55 + sin(t * 0.9) * 0.3
            p[.lookY] = -0.9
            p[.brow] = 0.5
            p[.smile] = 0.05
            p[.tilt] = sin(t * 1.3) * 4
            p[.armL] = 0.62
            p[.glow] = 0.6 + sin(t * 5) * 0.4
        case .working:
            p[work == .laptop ? .laptop : .prop] = 1
            p[.lookX] = sin(t * 2.2) * (work == .search ? 0.9 : 0.35)
            p[.lookY] = work == .search ? 0.1 : work == .web ? -0.5 : 0.85
            if work == .web { p[.lookX] = 0.8; p[.armR] = 0.85 }
            if work == .search { p[.armR] = 0.5 }
            p[.smile] = 0.3
            p[.squash] = sin(t * 9) * 0.012
            p[.glow] = 0.7
        case .speaking:
            p[.mouth] = mouthPulse
            p[.smile] = 0.6
            p[.tilt] = sin(t * 2.3) * 3
            p[.armR] = max(0, sin(t * 1.7)) * 0.45
            p[.armL] = max(0, -sin(t * 1.7)) * 0.35
            p[.glow] = 0.5
        case .asking:
            p[.armR] = 1 + sin(t * 7) * 0.08
            p[.brow] = 1
            p[.smile] = 0.2
            p[.tilt] = 5
            p[.warm] = 1
            p[.glow] = 0.7 + sin(t * 4) * 0.3
            p[.lift] = max(0, sin(t * 3.5)) * 5
        case .happy:
            let hop = abs(sin(since * 7)) * exp(-since * 0.9)
            p[.lift] = hop * 24
            p[.squash] = (hop - 0.35) * 0.16 * exp(-since)
            p[.joy] = 1
            p[.smile] = 1
            p[.armL] = 0.9
            p[.armR] = 0.9
            p[.glow] = 1
        case .worried:
            p[.smile] = -0.7
            p[.brow] = 0.9
            p[.tilt] = sin(t * 14) * 1.4
            p[.squash] = -0.05
            p[.warm] = 1
        case .dragged:
            p[.squash] = 0.14
            p[.tilt] = sin(t * 8) * 7
            p[.armL] = 0.85 + sin(t * 17) * 0.12
            p[.armR] = 0.85 - sin(t * 17) * 0.12
            p[.mouth] = 0.5
            p[.brow] = 1
            p[.lift] = 6
        }

        let hopAge = clock - hopStart
        if hopAge < 0.9 {
            p[.lift] += abs(sin(hopAge * 7)) * 20 * (1 - hopAge / 0.9)
            p[.joy] = 1
            p[.smile] = 1
        }
        p[.sway] = -p[.tilt] * 0.9 + sin(t * 1.5) * 3

        if mood != .sleeping {
            if t > nextBlink + 0.13 { nextBlink = t + (Double.random(in: 0...1) < 0.18 ? 0.16 : .random(in: 2.2...5.5)) }
            else if t > nextBlink { p[.eyeOpen] = 0 }
        }
        return p
    }

    // MARK: drawing, in a 200 x 200 box with the feet at y = 178, inside a 300 x 300 stage
    // that leaves room for jumps, props and confetti

    static let bodyTop = Color(red: 0.36, green: 0.86, blue: 0.78)
    static let bodyLow = Color(red: 0.05, green: 0.52, blue: 0.62)
    private static let limb = Color(red: 0.07, green: 0.56, blue: 0.63)
    static let ink = Color(red: 0.05, green: 0.13, blue: 0.22)
    static let gold = Color(red: 1, green: 0.82, blue: 0.35)
    static let coral = Color(red: 1, green: 0.45, blue: 0.33)

    func draw(_ context: GraphicsContext, _ size: CGSize) {
        var root = context
        root.scaleBy(x: size.width / 300, y: size.width / 300)
        root.translateBy(x: 50, y: 100)
        let p = pose
        func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Path {
            Path(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
        }
        func lerp(_ a: Double, _ b: Double, _ f: Double) -> Double { a + (b - a) * f }

        let lift = max(0, p[.lift]) + stage.lift
        let held = mood == .dragged || tumble != nil
        let shade = held ? 0 : max(0.3, 1 - lift / 75) * min(1, stage.size)
        var shadow = root
        shadow.addFilter(.blur(radius: 4))
        shadow.fill(oval(100 + stage.x, 181, 84 * shade / max(0.6, stage.tall), 11 * shade), with: .color(.black.opacity(0.32 * shade)))

        if mood == .listening {
            for i in 0..<3 {
                let phase = (clock * 0.9 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let r = 58 + phase * 34
                root.stroke(oval(100, 122, r * 2, r * 2),
                            with: .color(Self.bodyTop.opacity((1 - phase) * (0.18 + micLevel * 0.7))),
                            lineWidth: 2 + micLevel * 4)
            }
        }

        var c = root
        c.translateBy(x: 100 + stage.x, y: 178 - lift)
        c.translateBy(x: 0, y: -58)
        c.rotate(by: .degrees(stage.flip))
        c.scaleBy(x: max(0.001, stage.size), y: max(0.001, stage.size))
        c.translateBy(x: 0, y: 58)
        c.rotate(by: .degrees(p[.tilt]))
        if stage.size < 0.02 { c.opacity = 0 }
        if let act { drawBack(act, actTime, c) }
        let facing = cos(stage.turn)
        let stepping = walking != 0 ? 1.0 : act == .dance ? 0.8 : 0
        for side in [-1.0, 1.0] {
            let step = sin(clock * 11 + side * .pi / 2) * stepping
            c.fill(oval(side * 21 * facing + step * 9 * walking, -4 - max(0, step) * 8, 27, 14), with: .color(Self.limb))
        }
        c.scaleBy(x: (1 - p[.squash] * 0.6) * (1 + (1 - stage.tall) * 0.6), y: (1 + p[.squash]) * stage.tall)

        // Antenna: its light is the status lamp.
        let tip = CGPoint(x: p[.sway] * 1.3, y: -139)
        var stem = Path()
        stem.move(to: CGPoint(x: 0, y: -106))
        stem.addQuadCurve(to: tip, control: CGPoint(x: -p[.sway] * 0.4, y: -124))
        c.stroke(stem, with: .color(Self.limb), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        let lamp = p[.warm] > 0.5 ? Self.coral : Self.gold
        let glow = min(1, max(0, p[.glow]))
        let halo = 20 + glow * 16
        c.fill(oval(tip.x, tip.y, halo * 2, halo * 2),
               with: .radialGradient(Gradient(colors: [lamp.opacity(0.65 * glow), lamp.opacity(0)]),
                                     center: tip, startRadius: 2, endRadius: halo))
        c.fill(oval(tip.x, tip.y, 17, 17), with: .color(lamp))
        c.fill(oval(tip.x - 2.5, tip.y - 3, 6, 5), with: .color(.white.opacity(0.75)))

        func arm(_ side: Double, _ raise: Double) {
            let shoulder = CGPoint(x: side * 47 * facing, y: -46)
            let side = facing < 0 ? -side : side
            let typing = p[.laptop]
            let jitter = typing * sin(clock * 24 + side * 1.7) * 2.5
            let a = lerp(1.15, -1.0, raise)
            let hand = CGPoint(x: lerp(shoulder.x + side * cos(a) * 27, side * 31, typing),
                               y: lerp(shoulder.y + sin(a) * 27, -13 + jitter, typing))
            var path = Path()
            path.move(to: shoulder)
            path.addQuadCurve(to: hand, control: CGPoint(x: lerp((shoulder.x + hand.x) / 2, side * 58, typing),
                                                         y: (shoulder.y + hand.y) / 2 + 5))
            c.stroke(path, with: .color(Self.limb), style: StrokeStyle(lineWidth: 13, lineCap: .round))
        }
        if p[.laptop] < 0.5 { arm(-1, p[.armL]); arm(1, p[.armR]) }

        var body = Path()
        body.move(to: CGPoint(x: 0, y: -110))
        body.addCurve(to: CGPoint(x: 55, y: -46), control1: CGPoint(x: 35, y: -110), control2: CGPoint(x: 55, y: -82))
        body.addCurve(to: CGPoint(x: 28, y: -5), control1: CGPoint(x: 55, y: -19), control2: CGPoint(x: 47, y: -5))
        body.addLine(to: CGPoint(x: -28, y: -5))
        body.addCurve(to: CGPoint(x: -55, y: -46), control1: CGPoint(x: -47, y: -5), control2: CGPoint(x: -55, y: -19))
        body.addCurve(to: CGPoint(x: 0, y: -110), control1: CGPoint(x: -55, y: -82), control2: CGPoint(x: -35, y: -110))
        c.fill(body, with: .linearGradient(Gradient(colors: [Self.bodyTop, Self.bodyLow]),
                                           startPoint: CGPoint(x: -18, y: -110), endPoint: CGPoint(x: 20, y: 0)))
        var inside = c
        inside.clip(to: body)
        inside.fill(oval(0, 2, 72, 54), with: .color(.white.opacity(0.16)))
        inside.fill(oval(-24, -94, 30, 15), with: .color(.white.opacity(0.32)))

        // The face slides across the body as it looks around, which reads as turning.
        // During a spin it travels round the side and disappears behind.
        var f = c
        f.clip(to: body)
        f.translateBy(x: p[.lookX] * 7 * facing + sin(stage.turn) * 50, y: p[.lookY] * 5)
        f.scaleBy(x: max(0.05, facing), y: 1)
        if facing <= 0.05 { f.opacity = 0 }
        for side in [-1.0, 1.0] {
            f.fill(oval(side * 33, -49, 15, 9), with: .color(Self.coral.opacity(0.32 + p[.joy] * 0.25)))
            let joy = min(1, max(0, p[.joy])), x = side * 19 + p[.lookX] * 2, y = -64 + p[.lookY] * 2
            let open = min(1.1, max(0, p[.eyeOpen]))
            if joy < 0.5, open > 0.15 {
                f.fill(oval(x, y, 15, 21 * open), with: .color(Self.ink))
                f.fill(oval(x - 2.5, y - 5 * open, 5.5, 6.5 * open), with: .color(.white))
                f.fill(oval(x + 3, y + 5 * open, 3, 3 * open), with: .color(.white.opacity(0.6)))
            } else {
                // Happy eyes arch up; closed eyes rest down.
                let bend = joy >= 0.5 ? -10.0 : 7.0
                var lid = Path()
                lid.move(to: CGPoint(x: x - 7.5, y: y - bend * 0.3))
                lid.addQuadCurve(to: CGPoint(x: x + 7.5, y: y - bend * 0.3), control: CGPoint(x: x, y: y + bend))
                f.stroke(lid, with: .color(Self.ink), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }
            let raise = max(0, p[.brow])
            if raise > 0.05 {
                let slope = p[.smile] < 0 ? 5.0 : -1.5
                var brow = Path()
                brow.move(to: CGPoint(x: side * 12, y: -79 - raise * 4 - max(0, slope)))
                brow.addLine(to: CGPoint(x: side * 25, y: -79 - raise * 4 + min(0, slope)))
                f.stroke(brow, with: .color(Self.ink.opacity(min(1, raise * 1.5))),
                         style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
            }
        }
        let mouth = min(1, max(0, p[.mouth])), smile = p[.smile]
        if mouth > 0.08 {
            let hole = oval(0, -42 + mouth * 2, 15 + mouth * 3, 4 + mouth * 15)
            f.fill(hole, with: .color(Self.ink))
            var tongue = f
            tongue.clip(to: hole)
            tongue.fill(oval(0, -34 + mouth * 6, 13, 11), with: .color(Self.coral))
        } else {
            var m = Path()
            m.move(to: CGPoint(x: -9, y: -44 - smile * 1.5))
            m.addQuadCurve(to: CGPoint(x: 9, y: -44 - smile * 1.5), control: CGPoint(x: 0, y: -44 + smile * 12))
            f.stroke(m, with: .color(Self.ink), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
        }

        if p[.laptop] > 0.03 {
            var l = c
            l.opacity = min(1, max(0, p[.laptop]))
            l.translateBy(x: 0, y: (1 - p[.laptop]) * 18)
            l.fill(Path(roundedRect: CGRect(x: -31, y: -37, width: 62, height: 36), cornerRadius: 5),
                   with: .color(Color(white: 0.86)))
            l.fill(Path(roundedRect: CGRect(x: -36, y: -4, width: 72, height: 6), cornerRadius: 3),
                   with: .color(Color(white: 0.7)))
            l.fill(oval(0, -19, 10, 10), with: .color(Self.gold.opacity(0.6 + 0.4 * sin(clock * 6))))
            if p[.laptop] >= 0.5 { arm(-1, 0); arm(1, 0) }
        }

        if p[.prop] > 0.05 { drawWork(p[.prop], c) }
        if let act { drawFront(act, actTime, c) }
        if act == .butterfly { drawButterfly(actTime, root) }
        for q in particles { q.draw(root) }

        if p[.zzz] > 0.4 {
            // A sleepy bubble that swells with each breath.
            let r = 4 + (sin(clock * 1.2) + 1) * 5
            c.fill(oval(9 + r * 0.6, -47 + r * 0.3, r * 2, r * 2), with: .color(.white.opacity(0.4)))
            c.stroke(oval(9 + r * 0.6, -47 + r * 0.3, r * 2, r * 2), with: .color(.white.opacity(0.75)), lineWidth: 1.2)
        }
        if mood == .thinking {
            for i in 0..<3 {
                let a = clock * 3 + Double(i) * 2.094
                let front = sin(a) * 0.5 + 0.5
                c.fill(oval(tip.x + cos(a) * 23, tip.y + sin(a) * 7, 4 + front * 3, 4 + front * 3),
                       with: .color(Self.gold.opacity(0.45 + front * 0.55)))
            }
        }
        if mood == .asking {
            root.draw(Text("?").font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundColor(Self.coral),
                      at: CGPoint(x: 44, y: 52 - lift))
        }
        if p[.zzz] > 0.05 {
            for i in 0..<3 {
                let phase = (clock * 0.32 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                root.draw(Text("z").font(.system(size: 13 + phase * 13, weight: .bold, design: .rounded))
                            .foregroundColor(.white.opacity(sin(phase * .pi) * p[.zzz])),
                          at: CGPoint(x: 142 + phase * 24 + sin(phase * 7) * 4, y: 78 - phase * 52))
            }
        }
    }
}

struct CharacterView: View {
    let engine: CharacterEngine
    @ObservedObject var model: AppModel
    var body: some View {
        // Slow down when asleep or hidden so an all-day companion costs little battery.
        TimelineView(.animation(minimumInterval: model.mood == .sleeping ? 1 / 12 : model.lively ? 1 / 60 : 1 / 30, paused: !model.visible)) { tl in
            Canvas { context, size in
                engine.advance(to: tl.date)
                engine.draw(context, size)
            }
        }
        .accessibilityLabel("Zaki, \(model.mood.rawValue)")
    }
}
