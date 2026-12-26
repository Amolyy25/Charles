import CharlesCore
import SwiftUI

enum CharlesButtonKind { case primary, secondary, destructive }

/// Où en est l'action lancée par un bouton. L'échec n'en fait pas partie : on revient à `idle`, avec `shake(when:)`.
enum ActionPhase { case idle, running, success }

// MARK: - Surface tactile

/// La matière commune à tous les gros boutons : une face posée sur une tranche plus sombre. À l'appui, la face s'enfonce
/// jusqu'à recouvrir la tranche ; au relâcher, elle remonte en ressort. La hauteur totale ne change jamais.
/// Inspiré de « Tactile Button » (dqnamo.com/lab).
private struct TactileSurface: ViewModifier {
    static let depth: CGFloat = 5
    static let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    let face: Color
    let edge: Color
    var border: Color = .clear
    /// Face enfoncée : doigt posé, bouton désactivé ou action en cours.
    let sunk: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .background(Self.shape.fill(face))
            .overlay(Self.shape.strokeBorder(border, lineWidth: 1.5))
            .offset(y: sunk && !reduceMotion ? Self.depth : 0)
            .padding(.bottom, Self.depth)
            .background { Self.shape.fill(edge).padding(.top, Self.depth) }
            .contentShape(Self.shape)
            .animation(reduceMotion ? nil : sunk ? .spring(duration: 0.12, bounce: 0) : .spring(duration: 0.4, bounce: 0.55), value: sunk)
    }
}

/// Style des boutons principaux : surface tactile, haptique léger, couleurs selon le rôle et l'avancement.
struct CharlesButtonStyle: ButtonStyle {
    var kind: CharlesButtonKind = .primary
    var phase: ActionPhase = .idle
    /// Pour montrer un bouton dans un thème qui n'est pas encore porté ; nil = le thème de l'app.
    var theme: Theme?

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityShowButtonShapes) private var showShapes
    @ScaledMetric(relativeTo: .body) private var minHeight = 52.0

    /// Désactivé « pour de vrai » : une action en cours ou réussie garde ses couleurs.
    private var dimmed: Bool { !isEnabled && phase == .idle }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)  // le libellé passe à la ligne et le bouton grandit (Dynamic Type)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: max(minHeight, 44))
            .padding(.horizontal, 16)
            .modifier(TactileSurface(face: face, edge: edge, border: border, sunk: configuration.isPressed || !isEnabled))
            .opacity(configuration.isPressed ? 0.92 : 1)
            .onChange(of: configuration.isPressed) { _, isDown in if isDown { Haptics.tap() } }
            .accessibilityAddTraits(phase == .running ? .updatesFrequently : [])
    }

    private var accent: Color { theme.map { Color($0.accent) } ?? Palette.accent }
    private var accentEdge: Color { theme.map { Color($0.accentEdge) } ?? Palette.accentEdge }

    private var foreground: Color {
        if phase == .success { return Palette.onAccent }
        if dimmed { return Palette.neutral }
        return switch kind {
        case .primary: Palette.onAccent
        case .secondary: accent
        case .destructive: Palette.danger
        }
    }
    private var face: Color {
        if phase == .success { return Palette.safe }
        if dimmed { return Palette.neutral.opacity(0.15) }  // lisible (AA), jamais juste « pâle »
        return kind == .primary ? accent : Palette.card
    }
    private var edge: Color {
        if phase == .success { return Palette.safeEdge }
        if dimmed { return .clear }
        return switch kind {
        case .primary: accentEdge
        case .secondary: accent.opacity(0.45)
        case .destructive: Palette.danger.opacity(0.45)
        }
    }
    private var border: Color {
        if phase == .success || dimmed { return .clear }
        return switch kind {
        case .primary: showShapes ? Palette.onAccent : .clear  // « Formes des boutons » : contour toujours visible
        case .secondary: accent.opacity(0.45)
        case .destructive: Palette.danger.opacity(0.6)
        }
    }
}

extension ButtonStyle where Self == CharlesButtonStyle {
    static func charles(_ kind: CharlesButtonKind = .primary, phase: ActionPhase = .idle, theme: Theme? = nil) -> CharlesButtonStyle {
        CharlesButtonStyle(kind: kind, phase: phase, theme: theme)
    }
}

// MARK: - Bouton d'action

/// Un bouton qui raconte son action : libellé → « en cours » → coche verte qui se dessine. Le libellé glisse d'un état à l'autre.
/// Inspiré de « Dynamic Button » (dqnamo.com/lab).
struct ActionButton: View {
    let title: LocalizedStringKey
    var symbol: String?
    let running: LocalizedStringKey
    var success: LocalizedStringKey = "C'est fait !"
    let phase: ActionPhase
    var kind: CharlesButtonKind = .primary
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            ZStack {
                switch phase {
                case .idle:
                    row(title) { if let symbol { Image(systemName: symbol) } }
                case .running:
                    row(running) { TraceRing().frame(width: 18, height: 18) }
                case .success:
                    row(success) { DrawnCheck().frame(width: 18, height: 18) }
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.16) : .spring(duration: 0.35, bounce: 0.25), value: phase)
        }
        .buttonStyle(.charles(kind, phase: phase))
        .disabled(phase != .idle)
    }

    private func row(_ text: LocalizedStringKey, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 8) { icon().accessibilityHidden(true); Text(text) }
            .transition(reduceMotion ? .opacity
                        : .asymmetric(insertion: .offset(y: 14).combined(with: .opacity), removal: .offset(y: -14).combined(with: .opacity)))
    }
}

/// Petit anneau qui tourne ; fixe si « Réduire les animations ».
private struct TraceRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { ctx in
            let turn = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.8) / 0.8
            Circle().trim(from: 0, to: 0.7)
                .stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(reduceMotion ? 0 : turn * 360))
                .padding(1.5)
        }
    }
}

private struct DrawnCheck: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false
    var body: some View {
        StatusGlyph(kind: .success)
            .trim(from: 0, to: drawn || reduceMotion ? 1 : 0)
            .stroke(style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3).delay(0.12)) { drawn = true } }
    }
}

// MARK: - Maintenir pour confirmer

/// Pour ce qui ne se rattrape pas : la couleur remplit le bouton tant que le doigt reste posé, et se retire s'il se lève.
/// VoiceOver / Contrôle de sélection : une activation simple suffit, donc à placer dans un écran de confirmation.
/// Inspiré de « Hold to Confirm » (dqnamo.com/lab).
struct HoldToConfirmButton: View {
    let title: LocalizedStringKey
    var symbol: String?
    var duration: TimeInterval = 1.2
    let action: () -> Void

    @ScaledMetric(relativeTo: .body) private var minHeight = 52.0
    @State private var holding = false
    @State private var confirmed = false

    var body: some View {
        label.foregroundStyle(Palette.danger)
            .overlay {
                label.foregroundStyle(Palette.onAccent)
                    .frame(maxHeight: .infinity)
                    .background(Palette.danger)
                    .mask(alignment: .leading) {
                        Rectangle().scaleEffect(x: holding || confirmed ? 1 : 0, anchor: .leading)
                    }
                    .clipShape(TactileSurface.shape)
                    .accessibilityHidden(true)
            }
            // Le remplissage EST la progression : conservé même avec « Réduire les animations ».
            .animation(holding ? .linear(duration: duration) : .easeOut(duration: 0.2), value: holding)
            .modifier(TactileSurface(face: Palette.card, edge: Palette.danger.opacity(0.45), border: Palette.danger.opacity(0.6), sunk: holding))
            .onLongPressGesture(minimumDuration: duration, maximumDistance: 40) { confirm() } onPressingChanged: { holding = $0 }
            .task(id: holding) { await tick() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(title))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { confirm() }
    }

    private var label: some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol) }
            Text(title).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .font(.headline)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: max(minHeight, 44))
    }

    private func confirm() {
        guard !confirmed else { return }
        confirmed = true
        action()
    }

    /// Haptique qui monte en puissance pendant l'appui : on sent l'action se charger.
    private func tick() async {
        guard holding else { return }
        for step in 1...8 {
            Haptics.tap(intensity: Double(step) / 8)
            try? await Task.sleep(for: .seconds(duration / 8))
            if Task.isCancelled { return }
        }
    }
}

// MARK: - Boutons légers

/// Petit bouton texte (≥ 44 pt).
struct CharlesLinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.accent)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .bouncePress(configuration.isPressed)
    }
}

/// Aucun habillage, seulement le rebond : cartes cliquables, lignes de réglages…
struct BouncyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .bouncePress(configuration.isPressed, depth: 0.95)
    }
}

/// Rebond des boutons sans tranche : on écrase à l'appui, on dépasse un peu au relâcher (ressort), haptique léger.
/// « Réduire les animations » : simple fondu d'opacité, pas de mouvement.
private struct BouncePress: ViewModifier {
    let pressed: Bool
    let depth: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed && !reduceMotion ? depth : 1)
            .opacity(pressed && reduceMotion ? 0.7 : 1)
            .animation(reduceMotion ? .easeOut(duration: 0.1)
                       : pressed ? .spring(duration: 0.18, bounce: 0.2) : .spring(duration: 0.45, bounce: 0.55),
                       value: pressed)
            .onChange(of: pressed) { _, isDown in if isDown { Haptics.tap() } }
    }
}

extension View {
    func bouncePress(_ pressed: Bool, depth: CGFloat = 0.92) -> some View { modifier(BouncePress(pressed: pressed, depth: depth)) }
}
