import AppKit
import SwiftUI

// Renders one scene of the film as raw BGRA frames on stdout. See make.sh.

let W = 1920.0, H = 1080.0, FPS = 60.0
func rgb(_ h: Int) -> Color { Color(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }
let navy = rgb(0x10233A), cream = rgb(0xFFF3DC), sun = rgb(0xFFD15C), coral = rgb(0xFF7F61), lilac = rgb(0xCDBBFF)
let rose = rgb(0xFFB3C6)
let mint = rgb(0xBFF1E3), sky = rgb(0xA9DBFF), ink = rgb(0x0F2033), teal = rgb(0x0D8599)

func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
func smooth(_ x: Double) -> Double { let u = clamp(x); return u * u * (3 - 2 * u) }
func spring(_ t: Double) -> Double { t <= 0 ? 0 : 1 - exp(-8 * t) * cos(12 * t) }

/// A scene advances with `tick` (once per frame) and then draws; drawing must not change state.
struct Shot {
    let length: Double
    let tick: (_ t: Double, _ dt: Double) -> Void
    let draw: (GraphicsContext, _ t: Double) -> Void
}

func fill(_ c: GraphicsContext, _ color: Color) { c.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .color(color)) }

/// New background colour opens as a circle over the old one.
func iris(_ c: GraphicsContext, _ t: Double, from: Color, to: Color, at: CGPoint = CGPoint(x: W / 2, y: H / 2)) {
    fill(c, from)
    let r = smooth(t / 0.4) * 2300
    c.fill(Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2)), with: .color(to))
}

func zaki(_ c: GraphicsContext, _ e: CharacterEngine, x: Double, feet: Double, scale s: Double) {
    var z = c
    z.translateBy(x: x - 150 * s, y: feet - 278 * s)
    e.draw(z, CGSize(width: 300 * s, height: 300 * s))
}

func face(_ size: Double, _ w: Font.Weight = .heavy) -> Font { .system(size: size, weight: w, design: .rounded) }

/// Words spring up one after another. `x` is the left edge, or the centre when `centered`.
func words(_ c: GraphicsContext, _ s: String, size: Double, x: Double, y: Double, color: Color, t: Double,
           centered: Bool = false, gap: Double = 0.07, weight: Font.Weight = .heavy) {
    let parts = s.split(separator: " ").map { c.resolve(Text($0).font(face(size, weight)).foregroundColor(color)) }
    let widths = parts.map { $0.measure(in: CGSize(width: 4000, height: 1000)).width }
    let space = size * 0.25
    var at = centered ? x - (widths.reduce(0, +) + space * Double(parts.count - 1)) / 2 : x
    for (i, p) in parts.enumerated() {
        let u = t - Double(i) * gap
        if u > 0 {
            var w = c
            w.opacity = clamp(u * 9)
            w.translateBy(x: at + widths[i] / 2, y: y + (1 - spring(u)) * size * 0.55)
            w.scaleBy(x: 0.8 + 0.2 * spring(u), y: 0.8 + 0.2 * spring(u))
            w.draw(p, at: .zero, anchor: .center)
        }
        at += widths[i] + space
    }
}

func popped(_ c: GraphicsContext, _ t: Double, at p: CGPoint) -> GraphicsContext? {
    guard t > 0 else { return nil }
    var w = c
    let s = 0.6 + 0.4 * spring(t)
    w.opacity = clamp(t * 9)
    w.translateBy(x: p.x, y: p.y); w.scaleBy(x: s, y: s); w.translateBy(x: -p.x, y: -p.y)
    return w
}

func panel(_ c: GraphicsContext, _ r: CGRect, _ radius: Double, _ color: Color, shadow: Bool = true) {
    var p = c
    if shadow { p.addFilter(.shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 14)) }
    p.fill(Path(roundedRect: r, cornerRadius: radius, style: .continuous), with: .color(color))
}

func bubble(_ c: GraphicsContext, _ s: String, x: Double, y: Double, mine: Bool, t: Double) {
    guard let w = popped(c, t, at: CGPoint(x: x, y: y + 45)) else { return }
    let text = w.resolve(Text(s).font(face(47, .semibold)).foregroundColor(mine ? .white : ink))
    let m = text.measure(in: CGSize(width: 1200, height: 400))
    panel(w, CGRect(x: x, y: y, width: m.width + 72, height: m.height + 44), 40, mine ? teal : .white)
    w.draw(text, at: CGPoint(x: x + 36, y: y + 22), anchor: .topLeading)
}

func pointer(_ c: GraphicsContext, _ p: CGPoint, pressed: Bool) {
    var w = c
    w.translateBy(x: p.x, y: p.y)
    let s = pressed ? 2.5 : 3.0
    w.scaleBy(x: s, y: s)
    var a = Path()
    a.move(to: .zero)
    for q in [(0.0, 17.0), (4, 13.4), (6.8, 19.6), (9.6, 18.4), (6.9, 12.4), (12.2, 12.2)] { a.addLine(to: CGPoint(x: q.0, y: q.1)) }
    a.closeSubpath()
    w.addFilter(.shadow(color: .black.opacity(0.35), radius: 2, x: 0, y: 1))
    w.fill(a, with: .color(.black))
    w.stroke(a, with: .color(.white), lineWidth: 1.4)
}

func ready(_ mood: Mood, _ work: WorkStyle = .laptop, seconds: Double = 1.5) -> CharacterEngine {
    let e = CharacterEngine()
    e.work = work
    e.mood = mood
    for _ in 0..<Int(seconds * 60) { e.step(1 / 60) }
    return e
}

func crossed(_ t: Double, _ dt: Double, _ moment: Double) -> Bool { t >= moment && t - dt < moment }

// MARK: scenes

func desktop(_ c: GraphicsContext) {
    c.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
           with: .linearGradient(Gradient(colors: [rgb(0x1B2A5B), rgb(0x6A4C93), rgb(0xE07A7A)]), startPoint: .zero, endPoint: CGPoint(x: W, y: H)))
    func window(_ r: CGRect, _ seed: Int) {
        panel(c, r, 18, rgb(0x18233B).opacity(0.88))
        for i in 0..<3 {
            c.fill(Path(ellipseIn: CGRect(x: r.minX + 22 + Double(i) * 26, y: r.minY + 18, width: 15, height: 15)),
                   with: .color([rgb(0xFF5F57), rgb(0xFEBC2E), rgb(0x28C840)][i]))
        }
        let tints = [rgb(0x7FDBCA), rgb(0xC792EA), rgb(0x82AAFF), rgb(0xFFCB6B)]
        for row in 0..<Int((r.height - 90) / 34) {
            var x = r.minX + 34 + Double((row * 7 + seed) % 4) * 30
            for k in 0..<(2 + (row * 5 + seed) % 3) {
                let w = 50.0 + Double((row * 37 + k * 53 + seed * 11) % 130)
                guard x + w < r.maxX - 30 else { break }
                c.fill(Path(roundedRect: CGRect(x: x, y: r.minY + 62 + Double(row) * 34, width: w, height: 12), cornerRadius: 6),
                       with: .color(tints[(row + k + seed) % 4].opacity(0.55)))
                x += w + 16
            }
        }
    }
    window(CGRect(x: 120, y: 110, width: 900, height: 640), 1)
    window(CGRect(x: 760, y: 300, width: 860, height: 600), 3)
    c.fill(Path(CGRect(x: 0, y: 0, width: W, height: 40)), with: .color(.black.opacity(0.35)))
}

func home() -> Shot {
    let e = CharacterEngine()
    return Shot(length: 5, tick: { t, dt in
        if crossed(t, dt, 3.125) { e.poof(); e.play(.wave) }
        if t >= 3.125 { e.step(dt) }
    }, draw: { c, t in
        desktop(c)
        fill(c, .black.opacity(0.42 * smooth(t / 0.4)))
        words(c, "Your Mac has been", size: 150, x: W / 2, y: 420, color: .white, t: t - 0.4, centered: true, gap: 0.11)
        words(c, "missing someone.", size: 150, x: W / 2, y: 590, color: sun, t: t - 1.1, centered: true, gap: 0.14)
        if t >= 3.125 { zaki(c, e, x: 1660, feet: 1040, scale: 1.75) }
    })
}

func meet() -> Shot {
    let e = CharacterEngine()
    // Falls in and bounces twice.
    func height(_ t: Double) -> Double {
        if t < 0.625 { return 1100 * (1 - (t / 0.625) * (t / 0.625)) }
        if t < 1.05 { let u = (t - 0.625) / 0.425; return 150 * 4 * u * (1 - u) }
        if t < 1.25 { let u = (t - 1.05) / 0.2; return 34 * 4 * u * (1 - u) }
        return 0
    }
    return Shot(length: 5, tick: { t, dt in
        e.mood = t < 1.0 ? .dragged : .idle
        if crossed(t, dt, 0.625) { e.burst(.puff, 12, x: 100, y: 176, speed: 150, size: 14...26, life: 0.4...0.7, colors: [.white]) }
        if crossed(t, dt, 1.875) { e.play(.wave) }
        e.step(dt)
    }, draw: { c, t in
        iris(c, t, from: navy, to: rose)
        words(c, "Meet Zaki.", size: 230, x: W / 2, y: 210, color: ink, t: t - 0.625, centered: true, gap: 0.5)
        words(c, "The helper who lives on your Mac.", size: 74, x: W / 2, y: 390, color: ink.opacity(0.75), t: t - 1.875, centered: true, weight: .bold)
        zaki(c, e, x: W / 2, feet: 1000 - height(t), scale: 3.3)
    })
}

func how() -> Shot {
    let cast = [ready(.idle), ready(.idle), ready(.idle)]
    let cards: [(String, String, String, Color, Double)] = [("1", "You talk.", "Hold ⇧ ⌥ space, in any app.", sky, 0.625),
                                                            ("2", "He does it.", "On your Mac, with Claude Code.", lilac, 2.5),
                                                            ("3", "You stay in charge.", "He asks before he changes things.", cream, 5)]
    return Shot(length: 7.5, tick: { t, dt in
        cast[0].mood = t > 0.9 && t < 3.0 ? .listening : .idle
        cast[0].micLevel = 0.35 + 0.35 * abs(sin(t * 9) * sin(t * 3.1))
        cast[1].mood = t > 2.8 && t < 5.5 ? .working : .idle
        cast[2].mood = t > 5.2 && t < 6.7 ? .asking : t >= 6.7 ? .happy : .idle
        cast.forEach { $0.step(dt) }
    }, draw: { c, t in
        iris(c, t, from: rose, to: navy)
        words(c, "How it works", size: 120, x: W / 2, y: 135, color: .white, t: t - 0.1, centered: true)
        for (i, k) in cards.enumerated() {
            let x = 90.0 + Double(i) * 590
            guard let w = popped(c, t - k.4, at: CGPoint(x: x + 280, y: 640)) else { continue }
            panel(w, CGRect(x: x, y: 260, width: 560, height: 740), 48, k.3)
            zaki(w, cast[i], x: x + 280, feet: 760, scale: 2.1)
            w.fill(Path(ellipseIn: CGRect(x: x + 36, y: 296, width: 76, height: 76)), with: .color(ink))
            w.draw(Text(k.0).font(face(44)).foregroundColor(.white), at: CGPoint(x: x + 74, y: 334))
            w.draw(Text(k.1).font(face(52)).foregroundColor(ink), at: CGPoint(x: x + 280, y: 850))
            w.draw(Text(k.2).font(face(33, .semibold)).foregroundColor(ink.opacity(0.75)), at: CGPoint(x: x + 280, y: 925))
        }
    })
}

/// What he runs, shown as it happens. `allowed` marks a step that needed the user's OK.
struct Step { var verb: String; var what: String; var at: Double; var allowed = false }

func stepRow(_ c: GraphicsContext, _ s: Step, y: Double, t: Double) {
    guard let w = popped(c, t - s.at, at: CGPoint(x: 130, y: y + 42)) else { return }
    let what = w.resolve(Text(s.what).font(.system(size: 37, weight: .medium, design: .monospaced)).foregroundColor(.white))
    let verb = w.resolve(Text(s.verb).font(face(30, .bold)).foregroundColor(ink))
    let a = verb.measure(in: CGSize(width: 900, height: 90)).width + 40, b = what.measure(in: CGSize(width: 1200, height: 90)).width
    panel(w, CGRect(x: 130, y: y, width: a + b + 66, height: 84), 26, rgb(0x1B3350))
    w.fill(Path(roundedRect: CGRect(x: 144, y: y + 14, width: a, height: 56), cornerRadius: 18), with: .color(rgb(0x5CDCC8)))
    w.draw(verb, at: CGPoint(x: 144 + a / 2, y: y + 42))
    w.draw(what, at: CGPoint(x: 168 + a, y: y + 42), anchor: .leading)
    if s.allowed, let k = popped(c, t - s.at - 0.625, at: CGPoint(x: 330 + a + b, y: y + 42)) {
        let x = 220 + a + b
        k.fill(Path(roundedRect: CGRect(x: x, y: y + 10, width: 236, height: 64), cornerRadius: 32), with: .color(rgb(0x1E9E62)))
        k.draw(Text("✓ You allow it").font(face(29, .bold)).foregroundColor(.white), at: CGPoint(x: x + 118, y: y + 42))
    }
}

func useCase(_ title: String, ask: String, steps: [Step], answer: String, answerAt: Double, result: [String] = [],
             work: WorkStyle, from: Color, to: Color, dark: Bool = false, length: Double = 7.5, card: Bool = false) -> Shot {
    let e = ready(.idle)
    let okAt = steps.first { $0.allowed }.map { $0.at }
    return Shot(length: length, tick: { t, dt in
        e.work = work
        if card, t >= 5 { e.mood = t < 7.5 ? .asking : t < 9 ? .happy : .idle }
        else if t < 0.5 { e.mood = .idle }
        else if t < 2.1 { e.mood = .listening }
        else if let okAt, t > okAt, t < okAt + 0.625 { e.mood = .asking }
        else if t < answerAt { e.mood = .working }
        else if t < answerAt + 1.6 { e.mood = .speaking }
        else { e.mood = card ? .speaking : .happy }
        e.micLevel = t < 1.9 ? 0.35 + 0.35 * abs(sin(t * 9) * sin(t * 3.1)) : 0
        if e.mood == .speaking, Int(t / 0.16) != Int((t - dt) / 0.16) { e.word() }
        if card, crossed(t, dt, 7.5) { e.celebrate(); e.celebrate() }
        e.step(dt)
    }, draw: { c, t in
        iris(c, t, from: from, to: to)
        words(c, title, size: 116, x: 130, y: 140, color: dark ? .white : ink, t: t - 0.1)
        if t > 0.625 {
            let n = max(1, Int(Double(ask.count) * clamp((t - 0.625) / 1.1)))
            bubble(c, String(ask.prefix(n)), x: 130, y: 250, mine: true, t: t - 0.625)
        }
        for (i, s) in steps.enumerated() { stepRow(c, s, y: 392 + Double(i) * 104, t: t) }
        let y = 404 + Double(steps.count) * 104
        bubble(c, answer, x: 130, y: y, mine: false, t: t - answerAt)
        if !result.isEmpty, let w = popped(c, t - answerAt - 0.625, at: CGPoint(x: 500, y: y + 230)) {
            panel(w, CGRect(x: 130, y: y + 124, width: 860, height: 56 + Double(result.count) * 66), 34, .white)
            for (i, line) in result.enumerated() {
                let u = t - answerAt - 0.625 - Double(i) * 0.3125
                guard u > 0 else { continue }
                w.draw(Text(line).font(face(42, .semibold)).foregroundColor(ink.opacity(clamp(u * 8))),
                       at: CGPoint(x: 176, y: y + 185 + Double(i) * 66), anchor: .leading)
            }
        }
        if card { approval(c, t, y: 650) }
        zaki(c, e, x: 1570, feet: 985, scale: 3)
        if card, t > 5.6, t < 8.2 {
            let u = smooth((t - 5.8) / 1.3)
            pointer(c, CGPoint(x: 1250 - 390 * u, y: 1120 - 174 * u - sin(u * .pi) * 40), pressed: t > 7.4 && t < 7.55)
        }
    })
}

/// The app's approval card, allowed at 7.5 s.
func approval(_ c: GraphicsContext, _ t: Double, y: Double) {
    let gone = smooth((t - 7.55) / 0.25)
    if gone < 1, var w = popped(c, t - 5, at: CGPoint(x: 580, y: y + 170)) {
        w.opacity *= 1 - gone
        w.translateBy(x: 0, y: -gone * 40)
        panel(w, CGRect(x: 130, y: y, width: 900, height: 350), 40, .white)
        w.draw(Text("Can I do this? Delete old installers").font(face(42, .bold)).foregroundColor(ink), at: CGPoint(x: 175, y: y + 36), anchor: .topLeading)
        w.fill(Path(roundedRect: CGRect(x: 175, y: y + 108, width: 810, height: 96), cornerRadius: 18), with: .color(rgb(0xE8EDF2)))
        w.draw(Text("rm ~/Downloads/*.dmg").font(.system(size: 38, weight: .medium, design: .monospaced)).foregroundColor(ink),
               at: CGPoint(x: 205, y: y + 156), anchor: .leading)
        let press = t > 7.4 ? 6.0 : 0
        w.fill(Path(roundedRect: CGRect(x: 175, y: y + 240, width: 190, height: 78), cornerRadius: 24), with: .color(rgb(0xE8EDF2)))
        w.draw(Text("Deny").font(face(36, .bold)).foregroundColor(ink), at: CGPoint(x: 270, y: y + 279))
        w.fill(Path(roundedRect: CGRect(x: 705 + press, y: y + 240 + press, width: 280 - press * 2, height: 78 - press * 2), cornerRadius: 24), with: .color(teal))
        w.draw(Text("Allow once").font(face(36, .bold)).foregroundColor(.white), at: CGPoint(x: 845, y: y + 279))
    }
    bubble(c, "Done! You got 14 GB back.", x: 130, y: y, mine: false, t: t - 7.9)
}

func cleanUp() -> Shot {
    useCase("Free up space.", ask: "What's filling up my Downloads?", steps: [Step(verb: "Checks", what: "du -sh ~/Downloads/*", at: 2.5)],
            answer: "Three old installers, 14 GB. Delete them?", answerAt: 3.75, work: .laptop, from: navy, to: cream, length: 10, card: true)
}
func invoice() -> Shot {
    useCase("Find anything.", ask: "What was the total on my March invoice?",
            steps: [Step(verb: "Finds", what: "~/Documents/2026", at: 2.5), Step(verb: "Reads", what: "invoice-march.txt", at: 3.125)],
            answer: "It was 420 dollars.", answerAt: 4.375, result: ["Invoice, March 2026", "Total: $420"], work: .search, from: cream, to: sky)
}
func notes() -> Shot {
    useCase("Turn notes into a plan.", ask: "Make a to-do list from my meeting notes.",
            steps: [Step(verb: "Reads", what: "meeting-notes.md", at: 2.5), Step(verb: "Writes", what: "to-do.md", at: 3.125, allowed: true)],
            answer: "Done, it's next to your notes.", answerAt: 4.375, result: ["☐  Send Sara the budget", "☐  Book the demo room", "☐  Fix the sign-up page"],
            work: .write, from: sky, to: lilac)
}
func commits() -> Shot {
    useCase("Recap your day.", ask: "What did I commit today?",
            steps: [Step(verb: "Finds", what: "your projects", at: 2.5), Step(verb: "Runs", what: "git log --since=midnight", at: 3.125, allowed: true)],
            answer: "Four commits in two projects.", answerAt: 4.375, result: ["shop:  search page, cart total", "blog:  new theme, faster images"],
            work: .laptop, from: lilac, to: navy, dark: true)
}

func tricks() -> Shot {
    // Each trick is joined at its best second.
    let list: [(Act, String, Double, Color)] = [(.dance, "Dances.", 0.7, coral), (.backflip, "Backflips.", 0.3, sky), (.juggle, "Juggles.", 1, lilac),
                                               (.jetpack, "Flies.", 0.9, navy), (.hula, "Hulas.", 1, rose)]
    let cast = list.map { item -> CharacterEngine in
        let e = ready(.idle, seconds: 0.4)
        e.play(item.0)
        for _ in 0..<Int(item.2 * 60) { e.step(1 / 60) }
        return e
    }
    let opener = ready(.idle)
    return Shot(length: 7.5, tick: { t, dt in
        opener.cursor = CGPoint(x: -0.2, y: -0.8)
        if t < 1.25 { opener.step(dt) } else { cast[min(4, Int(t / 1.25) - 1)].step(dt) }
    }, draw: { c, t in
        if t < 1.25 {
            iris(c, t, from: navy, to: cream)
            words(c, "And he does tricks.", size: 130, x: W / 2, y: 260, color: ink, t: t - 0.05, centered: true, gap: 0.06)
            zaki(c, opener, x: W / 2, feet: 980, scale: 3.3)
            return
        }
        let i = min(4, Int(t / 1.25) - 1), u = t - 1.25 * Double(i + 1)
        iris(c, u * 1.8, from: i == 0 ? cream : list[i - 1].3, to: list[i].3)
        words(c, list[i].1, size: 170, x: W / 2, y: 150, color: i == 3 ? .white : ink, t: u + 0.03, centered: true)
        zaki(c, cast[i], x: W / 2, feet: 1000, scale: 3.6)
    })
}

func toss() -> Shot {
    let e = ready(.idle)
    let s = 2.2
    var x = 420.0, up = 0.0, vx = 0.0, vy = 0.0, angle = 0.0, flying = false, landed = false
    return Shot(length: 5, tick: { t, dt in
        if t < 0.9 {
            e.mood = t > 0.25 ? .dragged : .idle
            let u = smooth((t - 0.25) / 0.3), v = smooth((t - 0.6) / 0.3)
            x = 420 - 120 * u + 400 * v
            up = 160 * u + 190 * v
        } else if !flying, !landed { flying = true; vx = 1900; vy = 1250 }
        if flying {
            vy -= 3900 * dt
            x += vx * dt; up += vy * dt
            if x > W - 130 { x = W - 130; vx *= -0.75 }
            if x < 130 { x = 130; vx *= -0.75 }
            if up < 0 {
                up = 0; vy = abs(vy) * 0.55; vx *= 0.72
                if vy < 190 { flying = false; landed = true; e.tumble = nil; e.mood = .idle; e.play(.dizzy) }
            }
            angle += vx * dt * 0.5
            if flying { e.tumble = angle }
        }
        e.step(dt)
    }, draw: { c, t in
        iris(c, t, from: rose, to: coral)
        words(c, "You can throw him.", size: 150, x: W / 2, y: 200, color: .white, t: t - 0.1, centered: true)
        words(c, "He's fine.", size: 150, x: W / 2, y: 380, color: ink, t: t - 2.7, centered: true, gap: 0.12)
        zaki(c, e, x: x, feet: 1010 - up, scale: s)
        if t < 1.5 { pointer(c, CGPoint(x: min(x, 740) + 10, y: 1010 - min(up, 350) - 130), pressed: t > 0.2 && t < 0.9) }
    })
}

func end() -> Shot {
    let e = ready(.idle, seconds: 0.5)
    return Shot(length: 5, tick: { t, dt in
        if crossed(t, dt, 0.3) { e.play(.wave) }
        if crossed(t, dt, 1.25) { e.celebrate(); e.celebrate() }
        if t > 2.6 { e.petted = true }
        e.step(dt)
    }, draw: { c, t in
        iris(c, t, from: coral, to: rose)
        words(c, "Zaki", size: 250, x: W / 2, y: 180, color: ink, t: t - 0.1, centered: true)
        zaki(c, e, x: W / 2, feet: 780, scale: 2.7)
        if let w = popped(c, t - 0.8, at: CGPoint(x: W / 2, y: 890)) {
            panel(w, CGRect(x: W / 2 - 480, y: 835, width: 960, height: 110), 55, ink, shadow: false)
            w.draw(Text(verbatim: "github.com/Youssef-joe/zaki").font(face(54, .bold)).foregroundColor(.white), at: CGPoint(x: W / 2, y: 890))
        }
        if let w = popped(c, t - 1.2, at: CGPoint(x: W / 2, y: 1005)) {
            w.draw(Text("Free and open source. macOS 14 or later, with Claude Code.").font(face(36, .semibold)).foregroundColor(ink.opacity(0.75)), at: CGPoint(x: W / 2, y: 1005))
        }
    })
}

@main
enum Film {
    /// `film <scene>` streams every frame; `film <scene> <t> <file.png>` saves one.
    @MainActor static func main() {
        let all = [home, meet, how, cleanUp, invoice, notes, commits, tricks, toss, end]
        let a = CommandLine.arguments
        guard a.count > 1, let n = Int(a[1]), all.indices.contains(n) else { fatalError("scene 0...\(all.count - 1)") }
        let shot = all[n](), still = a.count > 3 ? Double(a[2]) : nil
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: Int(W) * 4, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        for f in 0..<Int(shot.length * FPS) {
            let t = Double(f) / FPS
            shot.tick(t, 1 / FPS)
            if let still, t < still { continue }
            autoreleasepool {
                let r = ImageRenderer(content: Canvas { c, _ in shot.draw(c, t) }.frame(width: W, height: H))
                guard let image = r.cgImage else { fatalError("no image") }
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: W, height: H))
            }
            if still != nil {
                try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[3]))
                return
            }
            FileHandle.standardOutput.write(Data(bytesNoCopy: ctx.data!, count: Int(W) * Int(H) * 4, deallocator: .none))
        }
    }
}
