import SwiftUI

/// Short performances layered over a mood. Add a case, its length, and its choreography in `perform`.
enum Act: String, CaseIterable {
    case wave, dance, spin, backflip, juggle, bubblegum, yawn, sneeze, butterfly, jetpack, magic, melt, hula, meditate, dizzy

    var length: Double {
        switch self {
        case .wave: return 2.2
        case .dance: return 6
        case .spin: return 1.7
        case .backflip: return 1.5
        case .juggle: return 5.5
        case .bubblegum: return 4.4
        case .yawn: return 3
        case .sneeze: return 2.8
        case .butterfly: return 8.5
        case .jetpack: return 5.5
        case .magic: return 4.4
        case .melt: return 3.6
        case .hula: return 5
        case .meditate: return 6
        case .dizzy: return 2.6
        }
    }
    /// Tricks he picks by himself; the others have their own cue.
    static let spontaneous = allCases.filter { ![.wave, .yawn, .dizzy].contains($0) }
}

/// Whole-body transforms that acts drive directly, without springs.
struct Stage {
    var turn = 0.0      // radians around the vertical axis
    var flip = 0.0      // degrees in the picture plane
    var lift = 0.0
    var x = 0.0
    var tall = 1.0
    var size = 1.0

    mutating func settle(_ dt: Double, turnGoal: Double) {
        turn = remainder(turn, 2 * .pi)
        flip = remainder(flip, 360)
        let f = 1 - exp(-dt * 11)
        turn += (turnGoal - turn) * f
        flip -= flip * f
        lift -= lift * f
        x -= x * f
        tall += (1 - tall) * f
        size += (1 - size) * f
    }
}

enum WorkStyle { case laptop, search, write, web
    init(tool: String) {
        switch tool {
        case "Read", "Glob", "Grep": self = .search
        case "Write", "Edit", "NotebookEdit": self = .write
        case "WebSearch", "WebFetch": self = .web
        default: self = .laptop
        }
    }
}

struct Particle {
    enum Kind { case confetti, heart, note, spark, puff, flame, drop }
    var kind: Kind
    var x, y, vx, vy: Double
    var life: Double
    var size: Double
    var color: Color
    var age = 0.0
    var angle = Double.random(in: 0...360)
    var whirl = Double.random(in: -260...260)

    mutating func step(_ dt: Double) {
        age += dt
        x += vx * dt
        y += vy * dt
        angle += whirl * dt
        switch kind {
        case .confetti: vy += 190 * dt; vx *= exp(-dt * 1.4); vy *= exp(-dt * 0.9)
        case .drop: vy += 260 * dt
        case .heart, .note: vx += sin(age * 6) * 60 * dt
        case .puff: vx *= exp(-dt * 3); vy *= exp(-dt * 3)
        case .spark: vx *= exp(-dt * 2); vy *= exp(-dt * 2)
        case .flame: break
        }
    }

    func draw(_ root: GraphicsContext) {
        let u = min(1, age / life)
        var c = root
        c.opacity = min(1, (1 - u) * 2.2)
        c.translateBy(x: x, y: y)
        let box = CGRect(x: -size / 2, y: -size / 2, width: size, height: size)
        switch kind {
        case .confetti:
            c.rotate(by: .degrees(angle))
            c.scaleBy(x: 1, y: cos(age * 9 + angle))
            c.fill(Path(CGRect(x: -size / 2, y: -size / 4, width: size, height: size / 2)), with: .color(color))
        case .heart:
            let s = size * (0.6 + 0.4 * min(1, age * 5)) / 20
            c.scaleBy(x: s, y: s)
            var p = Path()
            p.move(to: CGPoint(x: 0, y: 9))
            p.addCurve(to: CGPoint(x: 0, y: -4), control1: CGPoint(x: -18, y: -4), control2: CGPoint(x: -7, y: -15))
            p.addCurve(to: CGPoint(x: 0, y: 9), control1: CGPoint(x: 7, y: -15), control2: CGPoint(x: 18, y: -4))
            c.fill(p, with: .color(color))
        case .note:
            c.draw(Text(whirl > 0 ? "♪" : "♫").font(.system(size: size, weight: .bold)).foregroundColor(color), at: .zero)
        case .spark:
            c.rotate(by: .degrees(angle))
            let r = size / 2 * (1 - u * 0.5)
            var p = Path()
            for i in 0..<8 {
                let a = Double(i) * .pi / 4, d = i % 2 == 0 ? r : r * 0.32
                let q = CGPoint(x: cos(a) * d, y: sin(a) * d)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
            c.fill(p, with: .color(color))
        case .puff:
            c.scaleBy(x: 0.6 + u, y: 0.6 + u)
            c.opacity *= 0.7
            c.fill(Path(ellipseIn: box), with: .color(color))
        case .flame:
            c.scaleBy(x: 1 - u * 0.7, y: 1 - u * 0.4)
            c.fill(Path(ellipseIn: box), with: .color(u < 0.35 ? .yellow : u < 0.7 ? .orange : .red))
        case .drop:
            c.fill(Path(ellipseIn: box), with: .color(color))
        }
    }
}

/// Removes a leading `[[trick]]` from a streamed reply and reports which trick it was.
struct TrickTag {
    private var held = ""
    private var done = false

    mutating func feed(_ delta: String) -> (Act?, String) {
        if done { return (nil, delta) }
        held += delta
        let t = held.drop { $0.isWhitespace }
        if t.isEmpty || t == "[" { return (nil, "") }
        guard t.hasPrefix("[[") else { return (nil, flush()) }
        if let end = t.range(of: "]]") {
            let name = t[t.index(t.startIndex, offsetBy: 2)..<end.lowerBound]
            guard let act = Act(rawValue: name.lowercased()) else { return (nil, flush()) }
            let rest = String(t[end.upperBound...].drop { $0.isWhitespace })
            done = true
            held = ""
            return (act, rest)
        }
        return t.count > 24 ? (nil, flush()) : (nil, "")
    }

    mutating func flush() -> String {
        done = true
        defer { held = "" }
        return held
    }
}

extension CharacterEngine {
    static let party: [Color] = [gold, coral, bodyTop, .pink, .purple, .blue]

    func burst(_ kind: Particle.Kind, _ n: Int, x: Double, y: Double, speed: Double, size: ClosedRange<Double>,
               life: ClosedRange<Double>, colors: [Color], up: Double = 0) {
        for _ in 0..<n {
            let a = Double.random(in: 0...(2 * .pi)), v = speed * .random(in: 0.35...1)
            particles.append(Particle(kind: kind, x: x, y: y, vx: cos(a) * v, vy: sin(a) * v - up,
                                      life: .random(in: life), size: .random(in: size), color: colors.randomElement()!))
        }
        if particles.count > 160 { particles.removeFirst(particles.count - 160) }
    }

    func celebrate() {
        burst(.confetti, 46, x: 100, y: 70, speed: 120, size: 6...10, life: 1.4...2.4, colors: Self.party, up: 90)
    }
    func poof() {
        burst(.puff, 16, x: 100, y: 118, speed: 130, size: 20...36, life: 0.4...0.8, colors: [.white, Color(white: 0.85)])
        burst(.spark, 12, x: 100, y: 118, speed: 170, size: 8...15, life: 0.5...1, colors: [Self.gold, .white])
    }
    private func dust() {
        burst(.puff, 7, x: 100 + stage.x, y: 176, speed: 70, size: 9...16, life: 0.3...0.6, colors: [Color(white: 0.9)])
    }

    private func ease(_ x: Double) -> Double { let u = min(1, max(0, x)); return u * u * (3 - 2 * u) }

    /// Choreography: `a` is seconds into the act. Pose changes go through springs, `stage` is exact.
    func perform(_ act: Act, _ a: Double, _ dt: Double, _ p: inout Pose) {
        /// True on the single step in which the act passes `moment`.
        func at(_ moment: Double) -> Bool { a >= moment && a - dt < moment }
        func every(_ gap: Double) -> Bool { Int(a / gap) != Int((a - dt) / gap) }
        let left = act.length - a
        let fade = min(1, min(a / 0.35, left / 0.35))
        stage.size = 1

        switch act {
        case .wave:
            p[.armR] = 0.95 + sin(a * 15) * 0.28
            p[.joy] = 1; p[.smile] = 1; p[.tilt] = -6
        case .dance:
            let b = a * 6.2
            p[.tilt] = sin(b) * 12
            stage.lift = abs(sin(b)) * 11 * fade
            stage.x = sin(b / 2) * 22 * fade
            p[.armL] = 0.55 + sin(b) * 0.45
            p[.armR] = 0.55 - sin(b) * 0.45
            p[.squash] = -abs(cos(b)) * 0.07
            p[.joy] = 1; p[.smile] = 1; p[.glow] = 0.6 + abs(sin(b)) * 0.4
            stage.turn = a > 2.9 && a < 3.9 ? ease(a - 2.9) * 2 * .pi : 0
            if every(0.38) {
                particles.append(Particle(kind: .note, x: 100 + .random(in: -62...62), y: 78, vx: .random(in: -12...12),
                                          vy: -42, life: 1.5, size: .random(in: 18...27), color: Self.party.randomElement()!))
            }
        case .spin:
            stage.turn = ease(a / 1.45) * 6 * .pi
            p[.armL] = 0.6; p[.armR] = 0.6; p[.smile] = 1
            stage.lift = sin(min(1, a / 1.45) * .pi) * 12
            if every(0.12) { burst(.spark, 1, x: 100, y: 120, speed: 110, size: 7...12, life: 0.4...0.8, colors: [Self.gold]) }
        case .backflip:
            let air = min(1, max(0, (a - 0.35) / 0.75))
            if a < 0.35 { p[.squash] = -0.24; p[.lookY] = -0.6 }
            stage.lift = sin(air * .pi) * 74
            stage.flip = -360 * ease(air)
            p[.armL] = a < 0.35 ? 0.1 : 0.9; p[.armR] = p[.armL]
            if at(0.35) { dust() }
            if at(1.1) { dust(); p[.squash] = -0.5 }
            if a > 1.1 { p[.joy] = 1; p[.smile] = 1 }
        case .juggle:
            p[.armL] = 0.42 + sin(a * 9) * 0.14
            p[.armR] = 0.42 - sin(a * 9) * 0.14
            p[.lookY] = -0.9; p[.lookX] = sin(a * 4.5) * 0.7
            p[.smile] = 0.8; p[.brow] = 0.6
        case .bubblegum:
            if a < 3.1 {
                p[.mouth] = 0.12; p[.lookY] = 0.6; p[.lookX] = 0; p[.brow] = a / 4
                p[.squash] = 0.05 * a / 3
            } else {
                p[.brow] = 1; p[.mouth] = a < 3.6 ? 0.7 : 0; p[.eyeOpen] = 1; p[.joy] = a > 3.7 ? 1 : 0
            }
            if at(3.1) { burst(.drop, 14, x: 100, y: 134, speed: 120, size: 4...8, life: 0.4...0.8, colors: [.pink]) }
        case .yawn:
            let y = sin(min(1, a / 2.6) * .pi)
            p[.mouth] = y; p[.eyeOpen] = 1 - ease(y * 1.6); p[.armL] = y; p[.armR] = y
            p[.squash] = y * 0.13; p[.tilt] = -y * 6; p[.lookY] = -y
        case .sneeze:
            if a < 1.3 {
                p[.tilt] = -a * 9; p[.mouth] = 0.25 + a * 0.35; p[.eyeOpen] = 0.55; p[.brow] = 1
                p[.squash] = a * 0.1; p[.lookY] = -0.6
            } else if a < 1.7 {
                p[.tilt] = 20; p[.squash] = -0.24; p[.eyeOpen] = 0; p[.mouth] = 0.9
            } else { p[.smile] = 0.3; p[.brow] = 0.5; p[.eyeOpen] = a < 2 ? 0 : 1 }
            if at(1.38) {
                for _ in 0..<16 {
                    particles.append(Particle(kind: .drop, x: 112, y: 134, vx: .random(in: 60...210), vy: .random(in: -70...50),
                                              life: 0.7, size: .random(in: 3...7), color: .cyan))
                }
                stage.x = -10
            }
            stage.x *= exp(-dt * 5)
        case .butterfly:
            let b = butterfly(a)
            p[.lookX] = max(-1, min(1, (b.x - 100) / 60)); p[.lookY] = max(-1, min(0.6, (b.y - 110) / 60))
            p[.smile] = 1; p[.tilt] = p[.lookX] * 5
            if a > 3, a < 6 { p[.squash] = 0; p[.brow] = 0.7; p[.tilt] = 0 }
        case .jetpack:
            let up = ease(a / 1.1) * ease(left / 0.9)
            stage.lift = up * 62 + sin(a * 5) * 5 * up
            stage.x = sin(a * 1.9) * 30 * up
            p[.tilt] = cos(a * 1.9) * 11 * up
            p[.armL] = 0.45; p[.armR] = 0.45; p[.joy] = a > 1 ? 1 : 0; p[.smile] = 1
            if up > 0.03 {
                for side in [-1.0, 1.0] {
                    particles.append(Particle(kind: .flame, x: 100 + stage.x + side * 54, y: 172 - stage.lift,
                                              vx: .random(in: -14...14), vy: .random(in: 90...150), life: 0.28,
                                              size: .random(in: 9...16), color: .orange))
                }
            }
            if at(0.15) || at(act.length - 0.25) { dust() }
        case .magic:
            p[.armR] = a < 1.2 ? 0.6 + sin(a * 9) * 0.3 : 0.9
            p[.brow] = a < 1.2 ? 0.8 : 0
            if a < 1.2, every(0.07) {
                burst(.spark, 1, x: 152, y: 88, speed: 40, size: 6...11, life: 0.4...0.8, colors: Self.party)
            }
            if at(1.25) || at(2.5) { poof() }
            stage.size = a < 1.25 ? 1 : a < 2.5 ? 0 : min(1, (a - 2.5) / 0.12)
            if a > 1.4, a < 2.4, every(0.16) {
                burst(.spark, 1, x: .random(in: 60...140), y: .random(in: 70...160), speed: 10, size: 7...12,
                      life: 0.4...0.7, colors: [Self.gold])
            }
            if at(2.65) { celebrate() }
            if a > 2.5 { p[.joy] = 1; p[.smile] = 1; p[.armL] = 0.9 }
        case .melt:
            if a < 2.4 { stage.tall = 1 - ease(a / 1.7) * 0.72 }
            else { let r = a - 2.4; stage.tall = 1 - 0.72 * exp(-r * 4.5) * cos(r * 17) }
            p[.smile] = a < 2.4 ? 0.1 : 1; p[.eyeOpen] = a < 2.4 ? 0.55 : 1
            p[.joy] = a > 2.8 ? 1 : 0; p[.armL] = 0; p[.armR] = 0
        case .hula:
            stage.x = sin(a * 7) * 9 * fade
            p[.tilt] = cos(a * 7) * 6
            p[.armL] = 0.85; p[.armR] = 0.85; p[.joy] = 1; p[.smile] = 1
        case .meditate:
            stage.lift = ease(a / 1.4) * ease(left / 0.9) * 30 + sin(a * 2) * 3 * fade
            p[.eyeOpen] = 0; p[.smile] = 0.7; p[.lookX] = 0; p[.lookY] = 0; p[.tilt] = 0
            p[.armL] = 0.3; p[.armR] = 0.3; p[.glow] = 0.8 + sin(a * 3) * 0.2
        case .dizzy:
            p[.tilt] = sin(a * 7) * 11 * left / act.length
            p[.lookX] = cos(a * 11); p[.lookY] = sin(a * 11)
            p[.mouth] = 0.25; p[.brow] = 0.7
        }
    }

    func butterfly(_ a: Double) -> CGPoint {
        let perch = CGPoint(x: 100 + pose[.sway] * 1.3, y: 27)
        if a > 3, a < 6 { return perch }
        let u = a <= 3 ? 1 - ease(a / 3) : ease((a - 6) / 2.5)
        let side = a <= 3 ? 1.0 : -1.0
        return CGPoint(x: perch.x + side * u * 145 + sin(a * 3.4) * 32 * min(1, u * 3),
                       y: perch.y + sin(a * 4.6) * 34 * min(1, u * 3) - u * 30)
    }

    /// Props behind the body. Coordinates are the 200-wide character box.
    func drawBack(_ act: Act, _ a: Double, _ c: GraphicsContext) {
        switch act {
        case .hula: hoop(a, front: false, c)
        case .jetpack:
            for side in [-1.0, 1.0] {
                c.fill(Path(roundedRect: CGRect(x: side * 54 - 10, y: -62, width: 20, height: 52), cornerRadius: 9),
                       with: .linearGradient(Gradient(colors: [Color(white: 0.92), Color(white: 0.55)]),
                                             startPoint: CGPoint(x: side * 54 - 10, y: 0), endPoint: CGPoint(x: side * 54 + 10, y: 0)))
                c.fill(Path(ellipseIn: CGRect(x: side * 54 - 10, y: -72, width: 20, height: 22)), with: .color(Self.coral))
            }
        case .meditate:
            let r = 78 + sin(a * 3) * 5
            c.fill(Path(ellipseIn: CGRect(x: -r, y: -58 - r, width: r * 2, height: r * 2)),
                   with: .radialGradient(Gradient(colors: [Self.gold.opacity(0.5 * min(1, a)), .clear]),
                                         center: CGPoint(x: 0, y: -58), startRadius: 30, endRadius: r))
        default: break
        }
    }

    /// Props in front of the body, in body coordinates (feet at 0, up is negative).
    func drawFront(_ act: Act, _ a: Double, _ c: GraphicsContext) {
        func dot(_ x: Double, _ y: Double, _ r: Double, _ color: Color) {
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color))
        }
        switch act {
        case .hula: hoop(a, front: true, c)
        case .juggle:
            let shown = min(1, min(a, act.length - a) * 4)
            for i in 0..<3 {
                let q = a * 1.1 + Double(i) / 3, u = q.truncatingRemainder(dividingBy: 1)
                let way = Int(q) % 2 == 0 ? 1.0 : -1.0
                let x = way * (u * 2 - 1) * 64, y = -58 - 4 * u * (1 - u) * 108
                dot(x, y, 10 * shown, [Self.coral, Self.gold, .purple][i])
                dot(x - 3, y - 4, 3 * shown, .white.opacity(0.7))
            }
        case .bubblegum where a < 3.1:
            let r = 3 + a / 3.1 * 26 + sin(a * 8) * 1.2
            dot(0, -42 + r * 0.35, r, .pink.opacity(0.82))
            dot(-r * 0.35, -42 - r * 0.1, r * 0.22, .white.opacity(0.75))
        case .magic where a < 1.25 || a > 2.6:
            var w = Path()
            w.move(to: CGPoint(x: 56, y: -58)); w.addLine(to: CGPoint(x: 72, y: -92))
            c.stroke(w, with: .color(Self.ink), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            dot(72, -92, 4, .white)
        case .meditate, .dizzy:
            let flat = act == .dizzy ? 9.0 : 13.0, wide = act == .dizzy ? 40.0 : 74.0, y = act == .dizzy ? -112.0 : -58.0
            for i in 0..<5 {
                let q = a * (act == .dizzy ? 6 : 1.8) + Double(i) * 2 * .pi / 5
                var s = Particle(kind: .spark, x: cos(q) * wide, y: y + sin(q) * flat, vx: 0, vy: 0, life: 1,
                                 size: 11 + sin(q) * 4, color: Self.gold)
                s.angle = a * 90
                s.draw(c)
            }
        default: break
        }
    }

    private func hoop(_ a: Double, front: Bool, _ c: GraphicsContext) {
        var h = c
        h.translateBy(x: -sin(a * 7) * 13, y: -34 + sin(a * 14) * 2)
        h.rotate(by: .degrees(cos(a * 7) * 7))
        h.scaleBy(x: 1, y: 0.27)
        var arc = Path()
        arc.addArc(center: .zero, radius: 76, startAngle: .degrees(front ? 0 : 180), endAngle: .degrees(front ? 180 : 360), clockwise: false)
        h.stroke(arc, with: .linearGradient(Gradient(colors: [.pink, Self.gold, .purple]), startPoint: CGPoint(x: -76, y: 0),
                                            endPoint: CGPoint(x: 76, y: 0)), lineWidth: 9)
    }

    func drawButterfly(_ a: Double, _ root: GraphicsContext) {
        let at = butterfly(a), resting = a > 3 && a < 6
        var b = root
        b.translateBy(x: at.x, y: at.y - 7)
        b.rotate(by: .degrees(resting ? 0 : sin(a * 5) * 16))
        let flap = 0.25 + 0.75 * abs(sin(a * (resting ? 3 : 17)))
        for side in [-1.0, 1.0] {
            var w = b
            w.scaleBy(x: side * flap, y: 1)
            w.fill(Path(ellipseIn: CGRect(x: 0, y: -15, width: 17, height: 16)), with: .color(.purple))
            w.fill(Path(ellipseIn: CGRect(x: 0, y: -2, width: 13, height: 12)), with: .color(.pink))
            w.fill(Path(ellipseIn: CGRect(x: 6, y: -11, width: 6, height: 6)), with: .color(Self.gold))
        }
        b.fill(Path(roundedRect: CGRect(x: -1.7, y: -10, width: 3.4, height: 18), cornerRadius: 1.7), with: .color(Self.ink))
    }

    /// The tool in hand while working on something other than a shell command.
    func drawWork(_ shown: Double, _ c: GraphicsContext) {
        var w = c
        w.opacity = min(1, max(0, shown))
        func oval(_ x: Double, _ y: Double, _ d: Double, _ e: Double? = nil) -> Path {
            Path(ellipseIn: CGRect(x: x - d / 2, y: y - (e ?? d) / 2, width: d, height: e ?? d))
        }
        switch work {
        case .laptop: break
        case .search:
            // The lens sits over one eye and blows it up.
            let x = 21 + pose[.lookX] * 9, y = -62 + pose[.lookY] * 5
            var handle = Path()
            handle.move(to: CGPoint(x: x + 14, y: y + 15)); handle.addLine(to: CGPoint(x: x + 32, y: y + 34))
            w.stroke(handle, with: .color(Self.coral), style: StrokeStyle(lineWidth: 8, lineCap: .round))
            w.fill(oval(x, y, 42), with: .color(Color(red: 0.86, green: 0.98, blue: 1)))
            w.fill(oval(x + pose[.lookX] * 5, y, 24, 31), with: .color(Self.ink))
            w.fill(oval(x - 4 + pose[.lookX] * 5, y - 8, 9, 10), with: .color(.white))
            w.stroke(oval(x, y, 42), with: .color(Color(white: 0.35)), lineWidth: 4.5)
        case .write:
            w.fill(Path(roundedRect: CGRect(x: -26, y: -40, width: 52, height: 40), cornerRadius: 4), with: .color(.white))
            for i in 0..<4 {
                let full = min(1, max(0, (clock * 0.9).truncatingRemainder(dividingBy: 5) - Double(i)))
                guard full > 0 else { continue }
                w.fill(Path(roundedRect: CGRect(x: -20, y: -33 + Double(i) * 8, width: 40 * full, height: 3), cornerRadius: 1.5),
                       with: .color(Self.bodyLow.opacity(0.6)))
            }
            let q = (clock * 0.9).truncatingRemainder(dividingBy: 5), row = min(3, Int(q))
            let tip = CGPoint(x: -20 + 40 * min(1, q - Double(row)), y: -31 + Double(row) * 8 + sin(clock * 30))
            var pencil = Path()
            pencil.move(to: tip); pencil.addLine(to: CGPoint(x: tip.x + 15, y: tip.y - 25))
            w.stroke(pencil, with: .color(Self.gold), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            w.fill(oval(tip.x + 1, tip.y - 1, 5), with: .color(Self.ink))
        case .web:
            w.translateBy(x: 72, y: -96 + sin(clock * 3) * 4)
            w.fill(oval(0, 0, 44), with: .linearGradient(Gradient(colors: [.cyan, .blue]), startPoint: CGPoint(x: -14, y: -20),
                                                         endPoint: CGPoint(x: 14, y: 20)))
            for i in 0..<4 {
                let q = (clock * 0.6 + Double(i) / 4).truncatingRemainder(dividingBy: 1)
                w.stroke(oval(0, 0, 44 * abs(cos(q * .pi)), 44), with: .color(.white.opacity(0.7)), lineWidth: 1.6)
            }
            for y in [-10.0, 10] {
                var l = Path(); l.move(to: CGPoint(x: -19, y: y)); l.addLine(to: CGPoint(x: 19, y: y))
                w.stroke(l, with: .color(.white.opacity(0.7)), lineWidth: 1.6)
            }
        }
    }
}
