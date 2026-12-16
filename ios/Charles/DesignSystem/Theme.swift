import CharlesCore
import SwiftUI
import UIKit

/// Couleurs dynamiques : clair / sombre / contraste renforcé. Toutes ≥ 4,5:1 sur le fond d'écran correspondant.
enum Palette {
    private static func dynamic(light: UInt32, dark: UInt32, lightHC: UInt32, darkHC: UInt32) -> Color {
        Color(UIColor { trait in
            let hc = trait.accessibilityContrast == .high
            let hex = trait.userInterfaceStyle == .dark ? (hc ? darkHC : dark) : (hc ? lightHC : light)
            return UIColor(hex: hex)
        })
    }
    static let safe = dynamic(light: 0x17703A, dark: 0x5DD68A, lightHC: 0x0E5228, darkHC: 0x8CF0B0)
    static let warning = dynamic(light: 0x8F5200, dark: 0xFFB454, lightHC: 0x6B3D00, darkHC: 0xFFCF8A)
    static let danger = dynamic(light: 0xB3261E, dark: 0xFF8A80, lightHC: 0x8C1912, darkHC: 0xFFB3AD)
    static let neutral = dynamic(light: 0x566074, dark: 0xB0B8C6, lightHC: 0x3A4254, darkHC: 0xD2D8E2)
    static let accent = dynamic(light: 0x0B57D0, dark: 0x8AB4FF, lightHC: 0x083E96, darkHC: 0xB5CFFF)
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x0B1220, lightHC: 0xFFFFFF, darkHC: 0x000000)
    /// Remplace `.secondary` (≈ 3,4:1 sur blanc, sous AA) : ≥ 7:1 sur carte en clair, ≥ 8:1 en sombre.
    static let secondaryText = dynamic(light: 0x4A5260, dark: 0xB9C0CC, lightHC: 0x353B47, darkHC: 0xD8DDE6)
    static let background = Color(.systemGroupedBackground)
    static let card = Color(.secondarySystemGroupedBackground)
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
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
        case .safe: "Aucun signal d'alerte sérieux. Restez prudent : ne donnez jamais vos codes ni votre carte suite à un message."
        case .suspicious: "Plusieurs signaux d'alerte. Mieux vaut ne pas l'ouvrir, et surtout n'y saisir aucune information."
        case .malicious: "Ce lien est connu pour être une arnaque ou un piège. Ne l'ouvrez pas."
        case .unknown: "Charles ne connaît pas ce lien. Cela ne veut pas dire qu'il est sans danger."
        }
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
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

// MARK: - Typographie

/// Une seule touche de caractère : Optima Bold (humaniste, ouverte, posée) pour les grands titres.
/// Tout le reste (corps, boutons, listes) reste en SF : le plus lisible, gras système et Dynamic Type natifs.
/// `relativeTo` fait suivre la taille du réglage Dynamic Type, jusqu'à AX5. Repli automatique sur SF si la police manque.
extension View {
    func charlesDisplay(_ style: Font.TextStyle) -> some View {
        let base: CGFloat = switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 24
        default: 20
        }
        return font(.custom("Optima-Bold", size: base, relativeTo: style))
    }
}
