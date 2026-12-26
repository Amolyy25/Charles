import CharlesCore
import SwiftUI

/// Le nid de Charle : l'œuf qui remue, se fend, puis laisse voir deux yeux, et enfin le petit.
/// Décoratif pour VoiceOver, comme Charle : le texte voisin porte l'information.
struct NestlingView: View {
    let stage: Nest.Stage
    var size: CGFloat = 160
    /// L'éclosion est lancée : l'œuf tremble de toutes ses forces.
    var isHatching = false
    var onTap: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Touché la nuit, il se réveille un moment.
    @State private var wakeUps = 0
    @State private var awake = false

    var body: some View {
        ZStack {
            if stage == .hatched {
                CharleView(mood: isAsleep ? .sleeping : .happy, size: size, onTap: { wakeUps += 1; onTap?() })
                    .environment(\.charleAge, .cub)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.5, anchor: .bottom).combined(with: .opacity))
            } else {
                LivingFigure(size: size, onTap: onTap) { Egg(stage: stage, isHatching: isHatching, input: $0) }
                    .transition(.opacity)
            }
            Image("Charle/nest").resizable()
                .frame(width: CharlePart.nest.box.width * size / 200, height: CharlePart.nest.box.height * size / 200)
                .position(x: CharlePart.nest.box.midX * size / 200, y: CharlePart.nest.box.midY * size / 200)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: size, height: size)
        .task(id: wakeUps) {
            guard wakeUps > 0 else { return }
            awake = true
            try? await Task.sleep(for: .seconds(12))
            if !Task.isCancelled { awake = false }
        }
    }

    /// Il fait ses nuits, lui aussi.
    private var isAsleep: Bool {
        let hour = Calendar.current.component(.hour, from: Date())
        return !awake && (hour >= 22 || hour < 7)
    }
}

// MARK: - L'œuf

private struct Egg: View {
    let stage: Nest.Stage
    let isHatching: Bool
    let input: CharleInput

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.charleForceStatic) private var forceStatic
    @State private var beats = 0

    private var still: Bool { systemReduceMotion || forceStatic }
    private var friends: Int { if case .egg(let n) = stage { n } else { Nest.goal } }

    var body: some View {
        GeometryReader { geo in
            let k = geo.size.width / 200
            EggRig(open: friends < 2 ? 0 : friends == 2 ? 1 : 1.25, cracked: friends > 0,
                   energy: isHatching ? 6 : [1, 1.6, 1.6, 3][friends], trembling: stage == .ready,
                   input: input, animating: input.isActive && !still, k: k)
                .animation(still ? nil : .spring(duration: 0.7, bounce: 0.45), value: friends)
                .keyframeAnimator(initialValue: 1.0, trigger: still ? 0 : beats) { view, s in
                    view.scaleEffect(s, anchor: .bottom)
                } keyframes: { _ in  // boum-boum
                    KeyframeTrack { CubicKeyframe(1.05, duration: 0.09); CubicKeyframe(1, duration: 0.1); CubicKeyframe(1.035, duration: 0.09); CubicKeyframe(1, duration: 0.2) }
                }
                .modifier(Reactions(mood: .idle, input: jumping, still: still, k: k))
        }
        .task(id: input.isHeld) { await heartbeat() }
    }

    /// Chaque nouvel ami le fait sauter de joie, comme une caresse.
    private var jumping: CharleInput {
        var i = input
        i.tapCount += friends
        return i
    }

    /// Doigt posé : on sent son cœur battre dans la main.
    private func heartbeat() async {
        guard input.isHeld else { return }
        try? await Task.sleep(for: .milliseconds(350))
        while !Task.isCancelled {
            beats += 1
            Haptics.tap(intensity: 0.9)
            try? await Task.sleep(for: .milliseconds(180))
            if Task.isCancelled { return }
            Haptics.tap(intensity: 0.55)
            try? await Task.sleep(for: .milliseconds(620))
        }
    }
}

/// Même principe que `CharleRig` : des images posées et tournées en fonction de l'heure, rien d'autre.
private struct EggRig: View, Animatable {
    /// 0 = fermé ; 1 = la coquille se soulève et il regarde dehors.
    var open: Double
    let cracked: Bool
    /// Vigueur des balancements.
    let energy: Double
    let trembling: Bool
    let input: CharleInput
    let animating: Bool
    let k: CGFloat

    var animatableData: Double {
        get { open }
        set { open = newValue }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !animating)) { ctx in
            figure(animating ? ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000) : 0)
        }
        .transaction { $0.animation = nil }
    }

    private func figure(_ t: Double) -> some View {
        // Il se balance par à-coups, s'arrête, recommence ; prêt à éclore, il ne tient plus en place.
        let p = (t / 3.4).truncatingRemainder(dividingBy: 1)
        let burst = p < 0.35 ? sin(p / 0.35 * .pi) : 0
        let rock = animating ? sin(t * 15) * burst * 3.2 * energy.squareRoot() + (trembling ? sin(t * 38) * 0.5 * energy : 0) : 0
        let breath = animating ? sin(t * 2.1) * 0.008 : 0
        // De temps en temps, il se cache puis ressort.
        let hide = (t / 7.3).truncatingRemainder(dividingBy: 1)
        let shy = animating && !trembling && hide > 0.82 ? sin((hide - 0.82) / 0.18 * .pi) : 0
        let peek = max(0, open * (1 - shy * 0.8))

        return ZStack {
            Group {
                if open > 0.01 {
                    piece(.eggInside)
                    NativeCharleAvatar(mood: .idle, input: input.withoutTaps)
                        .environment(\.charleAge, .unhatched)
                        .frame(width: 124 * k, height: 124 * k)
                        .position(x: 100 * k, y: (103 + (1 - min(peek, 1)) * 24) * k)
                        .opacity(min(open * 4, 1))
                }
                if cracked {
                    piece(.eggBottom)
                    piece(.eggTop)
                        .rotationEffect(.degrees(peek * 7 + rock * 0.4 * peek), anchor: UnitPoint(x: 0.5, y: 0.6))
                        .offset(y: -peek * 30 * k)
                } else {
                    piece(.egg)
                }
            }
            .rotationEffect(.degrees(rock), anchor: UnitPoint(x: 0.5, y: 0.96))
            .scaleEffect(x: 1 - breath, y: 1 + breath, anchor: .bottom)
        }
        .frame(width: 200 * k, height: 200 * k)
    }

    private func piece(_ p: CharlePart) -> some View {
        Image("Charle/\(p.rawValue)").resizable()
            .frame(width: p.box.width * k, height: p.box.height * k)
            .position(x: p.box.midX * k, y: p.box.midY * k)
    }
}

private extension CharleInput {
    /// L'œuf entier saute déjà : le petit, dedans, ne saute pas une seconde fois.
    var withoutTaps: CharleInput {
        var i = self
        i.tapCount = 0
        i.shakeCount = 0
        return i
    }
}

// MARK: - Éclosion

/// Coquilles, cœurs et étoiles projetés une seule fois.
struct HatchBurst: View {
    let size: CGFloat
    @State private var flown = false
    @State private var faded = false

    var body: some View {
        ZStack {
            ForEach(0..<18, id: \.self) { i in
                // Angle d'or : bien réparti, sans hasard à stocker.
                let angle = Double(i) * 2.39996, reach = size * (0.6 + 0.35 * abs(sin(Double(i) * 7.13)))
                Image(i % 3 == 0 ? "Charle/star" : "Charle/heart").resizable()
                    .frame(width: size * (i % 2 == 0 ? 0.13 : 0.09), height: size * (i % 2 == 0 ? 0.13 : 0.09))
                    .rotationEffect(.degrees(flown ? angle * 20 : 0))
                    .scaleEffect(flown ? 1 : 0.2)
                    .offset(x: flown ? cos(angle) * reach : 0, y: flown ? sin(angle) * reach : 0)
            }
            ForEach([-1.0, 1], id: \.self) { side in
                Image("Charle/eggBottom").resizable()
                    .frame(width: size * 0.58, height: size * 0.445)
                    .mask(alignment: side < 0 ? .leading : .trailing) { Rectangle().frame(width: size * 0.29) }
                    .rotationEffect(.degrees(flown ? side * 70 : 0))
                    .offset(x: flown ? side * size * 0.55 : 0, y: size * (flown ? 0.4 : 0.26))
            }
        }
        .opacity(faded ? 0 : 1)
        .onAppear {
            withAnimation(.easeOut(duration: 1.5)) { flown = true }
            withAnimation(.easeIn(duration: 0.7).delay(1)) { faded = true }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview("Nid") {
    LazyVGrid(columns: [GridItem(), GridItem()], spacing: 24) {
        NestlingView(stage: .egg(friends: 0))
        NestlingView(stage: .egg(friends: 1))
        NestlingView(stage: .egg(friends: 2))
        NestlingView(stage: .ready)
        NestlingView(stage: .hatched)
    }
    .padding().background(Palette.background)
}
