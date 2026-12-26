import CharlesCore
import Observation
import SwiftUI
import UIKit

/// Le thème affiché (celui de la gemme portée, sinon l'original). Observé : une vue qui lit `Palette` ou `charlesDisplay`
/// se redessine d'elle-même quand il change.
@Observable
final class Appearance {
    static let shared = Appearance()

    /// Couleurs calculées une fois par thème, pas à chaque lecture.
    struct Colors {
        let accent, accentEdge, secondaryText, background, backgroundGlow, card: Color
        init(_ theme: Theme) {
            accent = Color(theme.accent); accentEdge = Color(theme.accentEdge); secondaryText = Color(theme.secondaryText)
            background = Color(theme.background); backgroundGlow = Color(theme.backgroundGlow); card = Color(theme.card)
        }
    }

    private(set) var theme = Theme.original
    private(set) var colors = Colors(.original)

    @MainActor func apply(_ theme: Theme) {
        guard theme != self.theme else { return }
        self.theme = theme
        colors = Colors(theme)
    }
}

/// Couleurs dynamiques : clair / sombre / contraste renforcé. Toutes ≥ 4,5:1 sur chaque fond, dans chaque thème (`ThemeTests`).
enum Palette {
    // Le sens : identique dans tous les thèmes.
    static let safe = Color(Tone.safe)
    static let safeEdge = Color(Tone.safeEdge)
    static let warning = Color(Tone.warning)
    static let danger = Color(Tone.danger)
    static let neutral = Color(Tone.neutral)
    static let onAccent = Color(Tone.onAccent)

    // L'habillage : change avec la gemme portée.
    private static var colors: Appearance.Colors { Appearance.shared.colors }
    static var accent: Color { colors.accent }
    /// Tranche des boutons pleins (voir `TactileSurface`) : la même teinte, à l'ombre.
    static var accentEdge: Color { colors.accentEdge }
    /// Remplace `.secondary` (≈ 3,4:1 sur blanc, sous AA).
    static var secondaryText: Color { colors.secondaryText }
    /// Fonds teintés, jamais de blanc pur ni de noir profond, plus doux pour les yeux.
    static var background: Color { colors.background }
    static var backgroundGlow: Color { colors.backgroundGlow }
    static var card: Color { colors.card }
}

extension Color {
    init(_ rgb: RGB) { self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue) }
    init(_ tone: Tone) {
        self.init(UIColor { trait in
            let hc = trait.accessibilityContrast == .high
            let rgb = trait.userInterfaceStyle == .dark ? (hc ? tone.darkHC : tone.dark) : (hc ? tone.lightHC : tone.light)
            return UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        })
    }
}

extension TextDesign {
    /// nil = aucun changement.
    var fontDesign: Font.Design? {
        switch self {
        case .standard: nil
        case .rounded: .rounded
        case .serif: .serif
        case .monospaced: .monospaced
        }
    }
}

/// Présentation d'un verdict : jamais par la couleur seule (icône + titre + phrase).
extension Verdict {
    var symbol: String {
        switch self {
        case .safe: "checkmark.circle.fill"
        case .suspicious: "exclamationmark.triangle.fill"
        case .malicious: "shield.slash.fill"
        case .unknown: "questionmark.circle.fill"
        }
    }
    var tint: Color {
        switch self {
        case .safe: Palette.safe
        case .suspicious: Palette.warning
        case .malicious: Palette.danger
        case .unknown: Palette.neutral
        }
    }
    var status: StatusKind {
        switch self {
        case .safe: .success
        case .suspicious: .warning
        case .malicious: .danger
        case .unknown: .unknown
        }
    }
    var title: LocalizedStringResource {
        switch self {
        case .safe: "Fiable"
        case .suspicious: "Suspect"
        case .malicious: "Dangereux"
        case .unknown: "Inconnu"
        }
    }
    var explanation: LocalizedStringResource {
        switch self {
        case .safe: "Aucun signal d'alerte sérieux. Ne donne jamais tes codes suite à un message."
        case .suspicious: "Plusieurs signaux d'alerte. N'y saisis rien."
        case .malicious: "C'est un piège connu. Ne l'ouvre pas."
        case .unknown: "Je ne connais pas ce lien. Ça ne veut pas dire qu'il est sûr."
        }
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func tap(intensity: Double) { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: intensity) }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    static func forVerdict(_ v: Verdict) {
        switch v {
        case .safe: success()
        case .suspicious, .unknown: warning()
        case .malicious: error()
        }
    }
}

/// Animation courte (spring) ; supprimée si « Réduire les animations » est actif.
struct CharlesAnimation: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View { content.transaction { if reduceMotion { $0.animation = nil } } }
}
extension Animation { static let charles = Animation.spring(duration: 0.35, bounce: 0.2) }
/// À utiliser à la place de `withAnimation(.charles)` : sans animation si « Réduire les animations » est actif.
@MainActor func withCharlesAnimation<R>(reduceMotion: Bool, _ body: () throws -> R) rethrows -> R {
    reduceMotion ? try body() : try withAnimation(.charles, body)
}
extension View {
    func reducedMotionSafe() -> some View { modifier(CharlesAnimation()) }
}

// MARK: - Fond d'écran

/// Fond commun à tous les écrans : la couleur de base, avec une lueur chaude en haut, derrière Charle.
private struct CharlesBackground: View {
    let glow: Bool
    var body: some View {
        Palette.background
            .overlay(alignment: .top) {
                if glow {
                    EllipticalGradient(colors: [Palette.backgroundGlow, Palette.backgroundGlow.opacity(0)], center: .top, endRadiusFraction: 1)
                        .frame(height: 520)
                }
            }
            .ignoresSafeArea()
    }
}
extension View {
    /// Remplace aussi le fond gris système des `Form` et `List`.
    /// `glow: false` pour les réglages : le dégradé fausse la mesure de contraste de l'audit Xcode sur les en-têtes de section.
    func charlesBackground(glow: Bool = true) -> some View { scrollContentBackground(.hidden).background(CharlesBackground(glow: glow)) }
}

// MARK: - Typographie

/// Une seule touche de caractère : la police de titre du thème (Optima Bold à l'origine : humaniste, ouverte, posée).
/// Tout le reste (corps, boutons, listes) reste en police système, dont le thème ne change que le dessin (`fontDesign`,
/// posé une fois dans `RootView`) : graisses et Dynamic Type natifs.
/// `relativeTo` fait suivre la taille du réglage Dynamic Type, jusqu'à AX5. Repli automatique sur SF si la police manque.
extension View {
    func charlesDisplay(_ style: Font.TextStyle, theme: Theme = Appearance.shared.theme) -> some View {
        let base: CGFloat = switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 24
        default: 20
        }
        // `fontDesign` hérité de `RootView` remplacerait la police de titre par la police système : on l'annule ici.
        return font(.custom(theme.displayFont, size: base, relativeTo: style)).fontDesign(nil)
    }
}
