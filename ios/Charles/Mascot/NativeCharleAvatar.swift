import CharlesCore
import SwiftUI

// Le dessin vient de `ios/Mascot/art.mjs` (images `Charle/…`, une par pièce, vectorielles). Ici, on ne fait que
// poser, tourner et fondre ces images : aucune courbe n'est recalculée d'une image à l'autre, le GPU fait le reste.

// MARK: - Pose : tout ce qui change d'une humeur à l'autre

/// Chaque humeur est une pose, chaque valeur un nombre : SwiftUI interpole de l'une à l'autre en ressort.
/// Les pièces propres à une humeur (bouche, paupières, pattes…) ont un poids de 0 (rangée) à 1 (en place).
private struct CharlePose: VectorArithmetic {
    private var v = SIMD32<Double>(repeating: 0)

    static let zero = CharlePose()
    static func + (a: Self, b: Self) -> Self { var r = a; r.v += b.v; return r }
    static func - (a: Self, b: Self) -> Self { var r = a; r.v -= b.v; return r }
    mutating func scale(by k: Double) { v *= k }
    var magnitudeSquared: Double { (v * v).sum() }

    enum Channel: Int {
        case headTilt, headDrop, browTilt, browRaise, browRaiseRight, earPerk, gazeX, gazeY, eyeScale
        case eyesOpen, eyesJoy, eyesSleep, lidStern, lidSad
        case smile, pout, oh, joy, blush
        case sitting, legLeft, legRight, palms, mitts, chin, shield, curled, earsDown
        case ticks, question, zzz, tear
    }
    subscript(_ c: Channel) -> Double {
        get { v[c.rawValue] }
        set { v[c.rawValue] = newValue }
    }

    private init() {}

    init(_ mood: CharleMood) {
        for c in [Channel.eyeScale, .eyesOpen, .sitting, .legLeft, .legRight] { self[c] = 1 }
        var mouth = Channel.smile
        switch mood {
        case .idle: self[.headTilt] = -2
        case .happy:
            mouth = .joy; self[.blush] = 1; self[.browRaise] = 2; self[.browRaiseRight] = 2; self[.earPerk] = 0.3
        case .thinking:
            mouth = .pout; self[.headTilt] = -7; self[.gazeX] = 1.6; self[.gazeY] = -2.4; self[.browRaiseRight] = 4
            self[.chin] = 1; self[.legRight] = 0; self[.question] = 1
        case .alert:
            mouth = .oh; self[.headDrop] = -2; self[.browRaise] = 4; self[.browRaiseRight] = 4; self[.earPerk] = 1
            self[.eyeScale] = 1.06; self[.ticks] = 1
        case .protecting:
            self[.lidStern] = 1; self[.browTilt] = 22; self[.browRaise] = -1; self[.browRaiseRight] = -1; self[.earPerk] = 0.5
            self[.shield] = 1; self[.mitts] = 1; self[.legLeft] = 0; self[.legRight] = 0
        case .sleeping:
            self[.eyesOpen] = 0; self[.eyesSleep] = 1; self[.headDrop] = 44; self[.curled] = 1; self[.sitting] = 0
            self[.legLeft] = 0; self[.legRight] = 0; self[.zzz] = 1; self[.headTilt] = 0
        case .celebrating:
            mouth = .joy; self[.eyesOpen] = 0; self[.eyesJoy] = 1; self[.blush] = 1; self[.browRaise] = 2; self[.browRaiseRight] = 2
            self[.palms] = 1; self[.legLeft] = 0; self[.legRight] = 0; self[.earPerk] = 0.3; self[.ticks] = 1
        case .sad:
            mouth = .pout; self[.lidSad] = 1; self[.browTilt] = -14; self[.gazeY] = 1.2; self[.headDrop] = 3
            self[.earsDown] = 1; self[.tear] = 1
        }
        self[mouth] = 1
    }

    /// Une caresse : les yeux rient et les joues rosissent, le reste de l'humeur ne bouge pas.
    mutating func delight() {
        for c in [Channel.smile, .pout, .oh, .eyesOpen] { self[c] = 0 }
        for c in [Channel.joy, .eyesJoy, .blush] { self[c] = 1 }
    }
}

// MARK: - Vie : ce qui bouge tout seul, en fonction de l'heure seulement (aucun état, aucune tâche)

private struct CharleLife {
    let t: Double
    let running: Bool

    /// Nombre pseudo-aléatoire stable (0…1) pour la n-ième période : irrégulier, mais sans mémoire.
    private func noise(_ n: Double, _ salt: Double) -> Double {
        let x = sin(n * 12.9898 + salt * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }
    func wave(_ period: Double, lag: Double = 0) -> Double { running ? sin((t - lag) * 2 * .pi / period) : 0 }
    func phase(_ period: Double, offset: Double = 0) -> Double {
        let p = t / period + offset
        return p - p.rounded(.down)
    }
    /// Avancement (0…1) d'un geste bref qui tombe à un moment imprévisible de chaque période, sinon nil.
    private func moment(every period: Double, lasting d: Double, salt: Double) -> Double? {
        guard running else { return nil }
        let n = (t / period).rounded(.down), start = noise(n, salt) * (period - d)
        let p = (t - n * period - start) / d
        return (0...1).contains(p) ? p : nil
    }

    /// 1 = paupières fermées. Un clignement sur quatre environ est double.
    var blink: Double {
        guard let p = moment(every: 3.6, lasting: 0.42, salt: 1) else { return 0 }
        let double = noise((t / 3.6).rounded(.down), 2) < 0.25
        let q = p * 2
        guard q < 1 || double else { return 0 }
        return pow(sin(q.truncatingRemainder(dividingBy: 1) * .pi), 0.7)
    }
    /// Une oreille frémit, puis s'amortit.
    func earFlick(left: Bool) -> Double {
        guard let p = moment(every: 6.5, lasting: 0.55, salt: left ? 3 : 4) else { return 0 }
        return sin(p * .pi * 4) * (1 - p) * 9
    }
    /// Petits coups d'œil : le regard se pose ailleurs, y reste, revient.
    var glance: CGPoint {
        guard let p = moment(every: 7, lasting: 1.7, salt: 5) else { return .zero }
        let hold = smooth(p / 0.1) * (1 - smooth((p - 0.88) / 0.12))
        let n = (t / 7).rounded(.down)
        return CGPoint(x: (noise(n, 6) < 0.5 ? -2.6 : 2.6) * hold, y: (noise(n, 7) - 0.5) * 2 * hold)
    }
    func smooth(_ x: Double) -> Double { let c = min(max(x, 0), 1); return c * c * (3 - 2 * c) }
}

// MARK: - Le pantin : pièces, pivots, poids

private struct CharleRig: View, Animatable {
    var pose: CharlePose
    let mood: CharleMood
    let animating: Bool
    let dizzy: Bool
    let seed: Double
    /// Points d'écran par unité du dessin (200 × 200).
    let k: CGFloat
    var age = CharleAge.grown

    private var baby: Bool { age != .grown }

    var animatableData: CharlePose {
        get { pose }
        set { pose = newValue }
    }

    var body: some View {
        // Pause réelle : hors écran ou avec « Réduire les animations », le TimelineView ne tourne plus.
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !animating)) { ctx in
            figure(CharleLife(t: animating ? ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000) + seed : 0,
                              running: animating))
        }
        // La pose est déjà interpolée ici : sans ça, chaque pièce serait animée une deuxième fois.
        .transaction { $0.animation = nil }
    }

    private func figure(_ life: CharleLife) -> some View {
        let asleep = pose[.curled], party = mood == .celebrating ? 1.0 : 0
        // La respiration mène ; la tête, la houppette et la queue suivent avec un temps de retard.
        let period = mood == .sleeping ? 5.2 : 3.6
        let breath = life.wave(period), late = life.wave(period, lag: 0.18), later = life.wave(period, lag: 0.36)
        // Petits sauts de joie : arc de parabole, écrasement au sol.
        let hop = life.running ? life.phase(0.62) : 0.5
        let air = party * (life.running ? 4 * hop * (1 - hop) : 0)
        let squash = party * (life.running ? pow(1 - 4 * hop * (1 - hop), 3) : 0)
        let sit = pose[.sitting]

        return ZStack {
            part(.shadow).scaleEffect(1 - air * 0.2, anchor: at(100, 192))
            ZStack {
                if asleep > 0.01 { part(.curl).opacity(unit(asleep)) }
                if sit > 0.01 {
                    ZStack {
                        part(.tail).rotationEffect(.degrees(1.5 + (party > 0 ? life.wave(0.62) : later) * 5.5), anchor: at(62, 184))
                        part(.torso)
                        if pose[.legLeft] > 0.01 { part(.leg).opacity(unit(pose[.legLeft])) }
                        if pose[.legRight] > 0.01 { part(.leg, right: true).opacity(unit(pose[.legRight])) }
                    }
                    .scaleEffect(baby ? 0.76 : 1, anchor: at(100, 194))
                    .opacity(unit(sit))
                }
                head(life, later: later, hop: squash)
                    .rotationEffect(.degrees(pose[.headTilt] + late * 0.9 + (mood == .thinking ? life.wave(4.2) * 2 : 0)), anchor: at(100, 118))
                    .offset(y: (pose[.headDrop] - late * 1.1 + (baby ? 20 * sit : 0)) * k)
                if asleep > 0.01 { part(.arms).opacity(unit(asleep)) }
                hands(life, breath: breath).scaleEffect(baby ? 0.76 : 1, anchor: at(100, 194))
            }
            .scaleEffect(x: 1 - breath * 0.005 + squash * 0.045, y: 1 + breath * (asleep > 0.5 ? 0.016 : 0.008) - squash * 0.055, anchor: at(100, 194))
            .offset(y: -air * 10 * k)
            glyphs(life, lift: air * 10)
        }
        .frame(width: 200 * k, height: 200 * k)
    }

    private func head(_ life: CharleLife, later: Double, hop: Double) -> some View {
        let down = pose[.earsDown], blink = life.blink
        return ZStack {
            ForEach([false, true], id: \.self) { right in
                let side: Double = right ? 1 : -1, x: CGFloat = right ? 138 : 62
                if down > 0.01 {
                    part(.earSad, right: right)
                        .rotationEffect(.degrees(side * (life.wave(3.6, lag: 0.3) * 1.5 - (1 - down) * 34)), anchor: at(x, 56))
                        .opacity(unit(down * 2 - 0.4))
                }
                if down < 0.99 {
                    part(.ear, right: right)
                        .scaleEffect(y: 1 + pose[.earPerk] * 0.07 - hop * 0.08, anchor: at(x, 56))
                        .rotationEffect(.degrees(side * down * 40 + life.earFlick(left: !right) + side * later * 0.8), anchor: at(x, 56))
                        .opacity(unit(1.6 - down * 2))
                }
            }
            part(.face)
            ForEach([false, true], id: \.self) { right in
                if pose[.blush] > 0.01 { part(.blush, right: right).opacity(unit(pose[.blush])) }
                eye(life, right: right, blink: blink)
                part(.brow, right: right)
                    .rotationEffect(.degrees(pose[.browTilt] * (right ? -1 : 1)), anchor: at(right ? 125 : 75, 59))
                    .offset(y: (-pose[right ? .browRaiseRight : .browRaise] + blink * 1.2) * k)
            }
            part(.nose)
            mouth(.mouthSmile, pose[.smile])
            mouth(.mouthPout, pose[.pout])
            mouth(.mouthOh, pose[.oh])
            mouth(.mouthJoy, pose[.joy])
            part(.hair)
                .scaleEffect(y: 1 - hop * 0.16, anchor: at(100, 34))
                .rotationEffect(.degrees(later * 3.5), anchor: at(100, 34))
            if age == .cub {
                part(.eggTop)
                    .scaleEffect(0.62, anchor: at(100, 118))
                    .rotationEffect(.degrees(9 + later * 2.5), anchor: at(100, 118))
                    .offset(x: 5 * k, y: (-80 - hop * 4) * k)
            }
            if pose[.tear] > 0.01 { tear(life) }
        }
    }

    private func mouth(_ p: CharlePart, _ w: Double) -> some View {
        Group {
            if w > 0.01 { part(p).scaleEffect(0.5 + 0.5 * w, anchor: at(100, 103)).opacity(unit(w * 2 - 0.5)) }
        }
    }

    private func eye(_ life: CharleLife, right: Bool, blink: Double) -> some View {
        let c = CGPoint(x: right ? 125 : 75, y: 82), anchor = at(c.x, c.y)
        let open = pose[.eyesOpen], s = pose[.eyeScale] * (baby ? 1.14 : 1), glance = life.glance
        // En réflexion, le regard passe lentement d'un côté à l'autre.
        let ponder = mood == .thinking && life.running ? (life.smooth(life.wave(4.2) * 2 + 0.5) - 1) * 3.6 : 0
        // Le blanc de l'œil laisse 3 unités de jeu : la pupille n'en sort jamais.
        let gx = min(max(pose[.gazeX] + ponder + (mood == .thinking ? 0 : glance.x), -3.2), 3.2)
        let gy = min(max(pose[.gazeY] + 1 + glance.y, -2.4), 2.4)
        return ZStack {
            if open > 0.01 {
                ZStack {
                    part(.eyeWhite, right: right, at: c)
                    if dizzy {
                        SpiralShape().stroke(Color(red: 0.13, green: 0.08, blue: 0.1), style: StrokeStyle(lineWidth: 2.4 * k, lineCap: .round))
                            .frame(width: 22 * k, height: 22 * k)
                            .rotationEffect(.degrees(life.phase(1) * (right ? -360 : 360)))
                            .position(x: c.x * k, y: c.y * k)
                    } else {
                        part(.pupil, at: c).offset(x: gx * k, y: gy * k)
                    }
                    part(.eyeRing, right: right, at: c)
                    lid(.lidStern, pose[.lidStern], right: right, at: c)
                    lid(.lidSad, pose[.lidSad], right: right, at: c)
                }
                .scaleEffect(x: s * (1 + blink * 0.06), y: max(0.06, s * open * (1 - blink * 0.94)), anchor: anchor)
                .opacity(unit(open * 3))
            }
            if pose[.eyesJoy] > 0.01 {
                part(.eyeJoy, right: right, at: c).scaleEffect(y: max(0.1, pose[.eyesJoy]), anchor: anchor).opacity(unit(pose[.eyesJoy] * 2 - 0.6))
            }
            if pose[.eyesSleep] > 0.01 {
                part(.eyeSleep, right: right, at: CGPoint(x: c.x, y: c.y + 6)).opacity(unit(pose[.eyesSleep] * 2 - 0.6))
            }
        }
    }

    private func lid(_ p: CharlePart, _ w: Double, right: Bool, at c: CGPoint) -> some View {
        Group {
            if w > 0.01 { part(p, right: right, at: c).scaleEffect(y: 0.2 + 0.8 * w, anchor: at(c.x, c.y - 18)).opacity(unit(w * 3)) }
        }
    }

    private func hands(_ life: CharleLife, breath: Double) -> some View {
        let shield = pose[.shield], mitts = pose[.mitts], palms = pose[.palms], chin = pose[.chin]
        let guarding = life.wave(2.4) * 0.8
        // Trois petites tapes au menton, puis une pause.
        let tap = life.running ? max(0, sin(life.phase(2.8) * 6 * .pi)) * (life.phase(2.8) < 0.5 ? 1 : 0) * 4 : 0
        return ZStack {
            if shield > 0.01 {
                part(.shield).scaleEffect(1.12 * (0.4 + 0.6 * shield), anchor: at(100, 162)).offset(y: ((1 - shield) * 14 - guarding) * k).opacity(unit(shield * 2))
            }
            ForEach([false, true], id: \.self) { right in
                let side: Double = right ? 1 : -1
                if mitts > 0.01 {
                    part(.mitt, right: right).offset(x: -side * 4 * k, y: (26 + (1 - mitts) * 18 - guarding) * k).opacity(unit(mitts * 2))
                }
                if palms > 0.01 {
                    let wave = life.running ? life.wave(0.62, lag: right ? 0.31 : 0) : 0
                    part(.palm, right: right)
                        .rotationEffect(.degrees(wave * 11), anchor: at(right ? 126 : 74, 150))
                        .offset(y: ((1 - palms) * 24 - abs(wave) * 2) * k).opacity(unit(palms * 2))
                }
            }
            if chin > 0.01 {
                part(.chin).rotationEffect(.degrees(tap), anchor: at(132, 150)).offset(y: (1 - chin) * 24 * k).opacity(unit(chin * 2))
            }
        }
    }

    // MARK: Pictogrammes

    private func glyphs(_ life: CharleLife, lift: Double) -> some View {
        let ticks = pose[.ticks], question = pose[.question], party = mood == .celebrating
        let beat = life.wave(party ? 0.62 : 1.1)
        return ZStack {
            if ticks > 0.01 {
                glyph(.tick, x: 91, y: 1 - beat - lift, turn: -10, scale: ticks * (1.08 + beat * 0.12), opacity: ticks * 2)
                glyph(.tick, x: 109, y: 1 - beat - lift, turn: 16, scale: ticks * (1.08 + beat * 0.12), opacity: ticks * 2)
            }
            if party {
                ForEach(0..<2, id: \.self) { i in
                    let p = life.running ? life.phase(1.24, offset: Double(i) / 2) : 0.5
                    glyph(.star, x: i == 0 ? 14 : 188, y: i == 0 ? 44 : 58, turn: p * 90, scale: sin(p * .pi) * 1.2 * unit(pose[.palms]), opacity: 1)
                }
            }
            if question > 0.01 {
                glyph(.question, x: 180, y: 24 - life.wave(2.2) * 2, turn: 8 + life.wave(2.2, lag: 0.3) * 4, scale: 0.2 + 0.8 * question, opacity: question * 2)
            }
            if pose[.zzz] > 0.01 {
                // Les « z » montent en serpentant, grandissent et s'effacent.
                ForEach(0..<3, id: \.self) { i in
                    let p = life.phase(4.2, offset: Double(i) / 3 + 0.2)
                    glyph(.zed, x: 134 + p * 40 + sin(p * 9) * 4, y: 66 - p * 56, turn: sin(p * 7) * 10, scale: 0.45 + p * 0.75,
                          opacity: pose[.zzz] * sin(p * .pi) * 1.6)
                }
            }
        }
    }

    private func tear(_ life: CharleLife) -> some View {
        let p = life.running ? life.phase(3.6) : 0.3
        let fall = max(0, (p - 0.42) / 0.33)
        return glyph(.tear, x: 62 - fall * 4, y: 101 + fall * fall * 22, turn: 0, scale: life.smooth(p / 0.18), opacity: pose[.tear] * 2 * (1 - fall))
    }

    private func glyph(_ p: CharlePart, x: Double, y: Double, turn: Double, scale: Double, opacity: Double) -> some View {
        part(p, at: CGPoint(x: x, y: y))
            .rotationEffect(.degrees(turn), anchor: at(x, y)).scaleEffect(max(scale, 0.01), anchor: at(x, y)).opacity(unit(opacity))
    }

    // MARK: Outils

    private func at(_ x: CGFloat, _ y: CGFloat) -> UnitPoint { UnitPoint(x: x / 200, y: y / 200) }
    private func unit(_ x: Double) -> Double { min(max(x, 0), 1) }

    /// Une pièce, à sa place. `right` : la même en miroir. `at` : où poser une pièce dessinée autour de (0, 0).
    private func part(_ p: CharlePart, right: Bool = false, at c: CGPoint? = nil) -> some View {
        let b = p.box
        let x = c.map { $0.x + (right ? -b.midX : b.midX) } ?? (right ? 200 - b.midX : b.midX)
        return Image("Charle/\(p.rawValue)").resizable()
            .frame(width: b.width * k, height: b.height * k)
            .scaleEffect(x: right ? -1 : 1)
            .position(x: x * k, y: ((c?.y ?? 0) + b.midY) * k)
    }
}

private struct SpiralShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let steps = 60, turns = 2.5
        for i in 0...steps {
            let t = Double(i) / Double(steps), a = t * turns * 2 * .pi, rad = t * r.width / 2
            let pt = CGPoint(x: r.midX + CGFloat(cos(a) * rad), y: r.midY + CGFloat(sin(a) * rad))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        return p
    }
}

// MARK: - Avatar natif

struct NativeCharleAvatar: CharleAvatar {
    let mood: CharleMood
    let input: CharleInput

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.charleForceStatic) private var forceStatic
    @Environment(\.charleAge) private var age
    @State private var dizzy = false
    @State private var delighted = false
    /// Décale l'horloge de chaque Charle : deux avatars à l'écran ne clignent pas en chœur.
    @State private var seed = Double.random(in: 0..<1000)

    init(mood: CharleMood, input: CharleInput = CharleInput()) {
        self.mood = mood
        self.input = input
    }

    private var reduceMotion: Bool { systemReduceMotion || forceStatic }
    private var animating: Bool { input.isActive && !reduceMotion }

    private var pose: CharlePose {
        var p = CharlePose(mood)
        // Il ne rit que s'il n'a rien de sérieux à dire.
        if delighted, [.idle, .happy, .celebrating].contains(mood) { p.delight() }
        if age != .grown { p[.blush] = 1 }
        p[.gazeX] += input.gaze.x * 3
        p[.gazeY] += input.gaze.y * 2.4
        p[.headTilt] += input.gaze.x * 3
        return p
    }

    var body: some View {
        GeometryReader { geo in
            let k = geo.size.width / 200
            CharleRig(pose: pose, mood: mood, animating: animating, dizzy: dizzy, seed: seed, k: k, age: age)
                .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.35), value: pose)
                .modifier(Reactions(mood: mood, input: input, still: reduceMotion, k: k))
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: input.shakeCount) { await pulse($dizzy, after: input.shakeCount, for: 1.6) }
        .task(id: input.tapCount) { await pulse($delighted, after: input.tapCount, for: 1.1) }
    }

    private func pulse(_ flag: Binding<Bool>, after count: Int, for seconds: Double) async {
        guard count > 0, !reduceMotion else { return }
        flag.wrappedValue = true
        try? await Task.sleep(for: .seconds(seconds))
        if !Task.isCancelled { flag.wrappedValue = false }
    }
}

/// Gestes brefs du corps entier : rebond en changeant d'humeur, saut au toucher (avec un cœur), tête qui tourne quand on secoue.
struct Reactions: ViewModifier {
    let mood: CharleMood
    let input: CharleInput
    let still: Bool
    let k: CGFloat

    private struct Hop { var y = 0.0; var sx = 1.0; var sy = 1.0 }

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: Hop(), trigger: still ? .idle : mood) { view, v in
                view.scaleEffect(x: v.sx, y: v.sy, anchor: .bottom)
            } keyframes: { _ in
                KeyframeTrack(\.sy) { CubicKeyframe(0.93, duration: 0.1); CubicKeyframe(1.05, duration: 0.15); SpringKeyframe(1, duration: 0.4, spring: .bouncy) }
                KeyframeTrack(\.sx) { CubicKeyframe(1.05, duration: 0.1); CubicKeyframe(0.97, duration: 0.15); SpringKeyframe(1, duration: 0.4, spring: .bouncy) }
            }
            .keyframeAnimator(initialValue: Hop(), trigger: still ? 0 : input.tapCount) { view, v in
                view.scaleEffect(x: v.sx, y: v.sy, anchor: .bottom).offset(y: v.y * k)
            } keyframes: { _ in
                // Il s'accroupit, saute, retombe, amortit.
                KeyframeTrack(\.y) { LinearKeyframe(0, duration: 0.09); CubicKeyframe(-20, duration: 0.17); CubicKeyframe(0, duration: 0.17); LinearKeyframe(0, duration: 0.3) }
                KeyframeTrack(\.sy) { CubicKeyframe(0.88, duration: 0.09); CubicKeyframe(1.07, duration: 0.14); CubicKeyframe(1.02, duration: 0.18); CubicKeyframe(0.9, duration: 0.07); SpringKeyframe(1, duration: 0.4, spring: .bouncy) }
                KeyframeTrack(\.sx) { CubicKeyframe(1.08, duration: 0.09); CubicKeyframe(0.95, duration: 0.14); CubicKeyframe(0.99, duration: 0.18); CubicKeyframe(1.07, duration: 0.07); SpringKeyframe(1, duration: 0.4, spring: .bouncy) }
            }
            .overlay {
                if !still { hearts }
            }
            .keyframeAnimator(initialValue: 0.0, trigger: still ? 0 : input.shakeCount) { view, r in
                view.rotationEffect(.degrees(r), anchor: .bottom)
            } keyframes: { _ in
                KeyframeTrack { CubicKeyframe(-9, duration: 0.12); CubicKeyframe(9, duration: 0.2); CubicKeyframe(-7, duration: 0.2)
                    CubicKeyframe(6, duration: 0.2); CubicKeyframe(-3, duration: 0.2); CubicKeyframe(0, duration: 0.2) }
            }
    }

    private var hearts: some View {
        ForEach(0..<3, id: \.self) { i in
            let x = [38.0, 164, 178][i], size = [22.0, 26, 17][i], drift = [-12.0, 6, 14][i]
            Image("Charle/heart").resizable().frame(width: size * k, height: size * k)
                .keyframeAnimator(initialValue: 0.0, trigger: input.tapCount) { view, p in
                    view.scaleEffect(min(1, p * 5)).offset(x: drift * p * k, y: -34 * p * k).opacity(p > 0 ? min(1, (1 - p) * 2.5) : 0)
                } keyframes: { _ in
                    KeyframeTrack { MoveKeyframe(0); LinearKeyframe(0, duration: 0.15 + Double(i) * 0.09); CubicKeyframe(1, duration: 0.85) }
                }
                .position(x: x * k, y: 48 * k)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Previews : chaque humeur, clair/sombre, avec et sans « Réduire les animations »

private struct MoodGrid: View {
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], spacing: 16) {
            ForEach(CharleMood.allCases, id: \.self) { m in
                VStack(spacing: 4) {
                    CharleView(mood: m, size: 120)
                    Text(m.rawValue).font(.caption).foregroundStyle(Palette.secondaryText)
                }
            }
        }
        .padding()
        .background(Palette.background)
    }
}

#Preview("Humeurs · clair") { MoodGrid() }
#Preview("Humeurs · sombre") { MoodGrid().preferredColorScheme(.dark) }
#Preview("Humeurs · clair, Réduire les animations") { MoodGrid().environment(\.charleForceStatic, true) }
#Preview("Humeurs · sombre, Réduire les animations") {
    MoodGrid().preferredColorScheme(.dark).environment(\.charleForceStatic, true)
}
#Preview("Interactif") { CharleView(mood: .happy, size: 220).padding().background(Palette.background) }
