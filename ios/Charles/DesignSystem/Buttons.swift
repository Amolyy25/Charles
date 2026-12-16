import SwiftUI

enum CharlesButtonKind { case primary, secondary, destructive }

/// Style de bouton : ressort à l'appui (0,96), haptique léger, état désactivé et chargement à largeur stable.
struct CharlesButtonStyle: ButtonStyle {
    var kind: CharlesButtonKind = .primary
    var isLoading = false

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityShowButtonShapes) private var showShapes
    @ScaledMetric(relativeTo: .body) private var minHeight = 52.0

    func makeBody(configuration: Configuration) -> some View {
        let fg: Color = !isEnabled ? Palette.neutral : kind == .primary ? Palette.onAccent : (kind == .destructive ? Palette.danger : Palette.accent)
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)  // le libellé passe à la ligne et le bouton grandit (Dynamic Type)
            .opacity(isLoading ? 0 : 1)  // le libellé garde sa place : largeur stable
            .overlay { if isLoading { ProgressView().tint(fg) } }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, minHeight: max(minHeight, 44))
            .padding(.horizontal, 16)
            .background(background)
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(border, lineWidth: borderWidth))
            .contentShape(RoundedRectangle(cornerRadius: 14))
            .bouncePress(configuration.isPressed)
            .accessibilityAddTraits(isLoading ? .updatesFrequently : [])
    }

    @ViewBuilder private var background: some View {
        switch kind {
        case _ where !isEnabled: RoundedRectangle(cornerRadius: 14).fill(Palette.neutral.opacity(0.15))  // désactivé : lisible (AA), jamais juste « pâle »
        case .primary: RoundedRectangle(cornerRadius: 14).fill(Palette.accent)
        case .secondary, .destructive: RoundedRectangle(cornerRadius: 14).fill(Palette.card)
        }
    }
    private var border: Color { !isEnabled ? .clear : kind == .destructive ? Palette.danger : (kind == .secondary ? Palette.accent.opacity(0.6) : .clear) }
    // « Formes des boutons » : contour toujours visible, même sur le style principal.
    private var borderWidth: CGFloat { kind == .primary ? (showShapes ? 2 : 0) : 1.5 }
}

extension ButtonStyle where Self == CharlesButtonStyle {
    static func charles(_ kind: CharlesButtonKind = .primary, loading: Bool = false) -> CharlesButtonStyle {
        CharlesButtonStyle(kind: kind, isLoading: loading)
    }
}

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

/// Rebond commun à TOUS les boutons : on écrase à l'appui, on dépasse un peu au relâcher (ressort), haptique léger.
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
