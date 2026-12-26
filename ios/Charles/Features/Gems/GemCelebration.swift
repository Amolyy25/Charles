import CharlesCore
import SwiftUI

/// L'écran d'une gemme gagnée : elle arrive en toupie dans une gerbe d'éclats, déjà entourée de ses couleurs.
/// Plusieurs gagnées d'un coup : la plus rare est montrée, les autres sont annoncées en une ligne.
private struct GemCelebration: View {
    let gem: Gem
    let others: Int
    let onWear: () -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false

    var body: some View {
        let theme = gem.theme
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 24) {
                    GemView(gem: gem, size: 230, motion: .entrance)
                        .scaleEffect(landed || reduceMotion ? 1 : 0.05)
                        .background { if !reduceMotion { GemBurst(stops: gem.look.stops).frame(width: 460, height: 460) } }
                    VStack(spacing: 8) {
                        Text("Nouvelle gemme !").font(.headline).foregroundStyle(Color(theme.accent))
                        Text(gem.name).charlesDisplay(.largeTitle, theme: theme).accessibilityAddTraits(.isHeader)
                        Text(gem.goalText).font(.title3).foregroundStyle(Color(theme.secondaryText))
                        if others > 0 {
                            Text(others == 1 ? String(localized: "Une autre t'attend dans ta collection.")
                                             : String(localized: "\(others) autres t'attendent dans ta collection."))
                                .font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                        }
                    }
                    .staggered(0, delay: 0.7)
                    VStack(spacing: 4) {
                        Button("Porter cette gemme", action: onWear)
                            .buttonStyle(.charles(theme: theme))
                            .accessibilityIdentifier("celebrationWear")
                        Button(action: onClose) {
                            Text("Plus tard").font(.body.weight(.semibold)).foregroundStyle(Color(theme.accent))
                                .padding(.horizontal, 24).frame(minHeight: 44)
                        }
                        .buttonStyle(BouncyButtonStyle())
                        .accessibilityIdentifier("celebrationLater")
                    }
                    .staggered(1, delay: 0.9)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .fontDesign(theme.text.fontDesign)
        .background {
            Color(theme.background)
                .overlay {  // s'arrête avant les boutons : un texte sur dégradé fausse la mesure de contraste de l'audit
                    RadialGradient(colors: [Color(theme.backgroundGlow), Color(theme.backgroundGlow).opacity(0)],
                                   center: UnitPoint(x: 0.5, y: 0.36), startRadius: 0, endRadius: 300)
                }
                .ignoresSafeArea()
        }
        .accessibilityAddTraits(.isModal)
        .task { await land() }
    }

    /// Le suspense se sent dans la main : l'haptique monte pendant que la gemme tournoie, puis elle se pose.
    private func land() async {
        AccessibilityNotification.ScreenChanged().post()
        guard !reduceMotion else { Haptics.success(); return }
        withAnimation(.spring(duration: 0.9, bounce: 0.35)) { landed = true }
        for step in 1...6 {
            Haptics.tap(intensity: Double(step) / 6)
            try? await Task.sleep(for: .milliseconds(90))
            if Task.isCancelled { return }
        }
        Haptics.success()
    }
}

/// Éclats projetés une seule fois, puis plus rien ne tourne.
private struct GemBurst: View {
    let stops: [RGB]

    private static let count = 44
    private static let life = 2.2
    @State private var born = Date()
    @State private var finished = false

    var body: some View {
        TimelineView(.animation(paused: finished)) { timeline in
            let t = timeline.date.timeIntervalSince(born) - 0.25
            Canvas { context, size in
                guard t > 0, t < Self.life else { return }
                let reach = 1 - exp(-3.2 * t)  // part vite, puis flotte
                for i in 0..<Self.count {
                    // Suite de l'angle d'or : bien répartie, sans hasard à stocker.
                    let angle = Double(i) * 2.39996, speed = 0.55 + 0.45 * abs(sin(Double(i) * 7.13))
                    let center = CGPoint(x: size.width / 2 + cos(angle) * speed * reach * size.width * 0.5,
                                         y: size.height / 2 + sin(angle) * speed * reach * size.height * 0.5 + 26 * t * t)
                    let side = (5 + 7 * abs(cos(Double(i) * 3.7))) * (1 - t / Self.life)
                    var shard = context
                    shard.translateBy(x: center.x, y: center.y)
                    shard.rotate(by: .radians(angle + t * 3))
                    let diamond = Path { p in
                        p.addLines([CGPoint(x: 0, y: -side), CGPoint(x: side * 0.6, y: 0), CGPoint(x: 0, y: side), CGPoint(x: -side * 0.6, y: 0)])
                        p.closeSubpath()
                    }
                    shard.fill(diamond, with: .color(Color(stops[i % stops.count])))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            try? await Task.sleep(for: .seconds(Self.life + 0.4))
            finished = true
        }
    }
}

private struct GemCelebrationHost: ViewModifier {
    let cabinet: GemCabinet
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let gem = cabinet.celebrating.first
        content
            .accessibilityHidden(gem != nil)
            .overlay {
                if let gem {
                    GemCelebration(gem: gem, others: cabinet.celebrating.count - 1,
                                   onWear: { cabinet.wear(gem); cabinet.endCelebration() },
                                   onClose: cabinet.endCelebration)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.04)))
                }
            }
            .animation(.easeInOut(duration: 0.35), value: gem)
    }
}

/// Retient les fêtes tant que la vue est visible et `active`.
private struct GemCelebrationHold: ViewModifier {
    let active: Bool
    @Environment(AppModel.self) private var model
    @State private var id = UUID()
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .onAppear { visible = true; model.gems.setHold(id, active) }
            .onDisappear { visible = false; model.gems.setHold(id, false) }
            .onChange(of: active) { model.gems.setHold(id, visible && active) }
    }
}

extension View {
    /// À poser sur ce qu'une fête ne doit pas recouvrir, et sur chaque feuille (elle passerait derrière sans être vue).
    func holdsGemCelebration(when active: Bool = true) -> some View { modifier(GemCelebrationHold(active: active)) }
    /// Posé à la racine, au-dessus des onglets.
    func gemCelebrationHost(_ cabinet: GemCabinet) -> some View { modifier(GemCelebrationHost(cabinet: cabinet)) }
}

#Preview("Nouvelle gemme") { GemCelebration(gem: .amethyst, others: 2, onWear: {}, onClose: {}) }
