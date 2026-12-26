import CharlesCore
import SwiftUI
import UIKit

/// Ce que l'interface fait vivre à l'avatar, indépendamment de la façon de le dessiner.
/// Un futur avatar Rive le traduit en propriétés de Data Binding (voir `RiveCharleView`).
struct CharleInput: Equatable {
    /// Direction du regard, de -1 à 1 sur chaque axe (0 = droit devant).
    var gaze: CGPoint = .zero
    /// Un doigt est posé dessus.
    var isHeld = false
    /// Incrémenté à chaque tap : l'avatar réagit (saut).
    var tapCount = 0
    /// Incrémenté à chaque secousse du téléphone : l'avatar est étourdi.
    var shakeCount = 0
    /// Faux quand l'écran n'est pas visible ou l'app inactive : plus aucune animation ne doit tourner.
    var isActive = true
}

/// Contrat d'un avatar de Charle. Dessine une humeur dans un carré, s'adapte à la taille proposée, respecte
/// « Réduire les animations » (pose statique) et ne porte aucune information (décoratif pour VoiceOver).
protocol CharleAvatar: View {
    init(mood: CharleMood, input: CharleInput)
}

/// Point d'entrée unique dans l'app. Pour passer à Rive : changer `Implementation` pour `RiveCharleView`. Rien d'autre ne bouge.
struct CharleView: View {
    typealias Implementation = NativeCharleAvatar

    let mood: CharleMood
    var size: CGFloat = 160
    var onTap: (() -> Void)?
    var onShake: (() -> Void)?

    var body: some View {
        LivingFigure(size: size, onTap: onTap, onShake: onShake) { Implementation(mood: mood, input: $0) }
    }
}

/// Ce qui rend un personnage sensible au doigt (regard, tap, secousse), quel que soit son dessin : Charle, l'œuf, son petit.
struct LivingFigure<Figure: View>: View {
    let size: CGFloat
    var onTap: (() -> Void)?
    var onShake: (() -> Void)?
    @ViewBuilder let figure: (CharleInput) -> Figure

    @State private var input = CharleInput()
    @State private var onScreen = false
    /// Revient à nil tout seul, même si le défilement interrompt le geste.
    @GestureState private var touch: CGPoint?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.charleForceStatic) private var forceStatic

    var body: some View {
        figure(renderInput)
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            .onTapGesture {
                input.tapCount += 1
                Haptics.tap()
                onTap?()
            }
            // Simultané : n'empêche ni le défilement ni les boutons voisins.
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($touch) { value, touch, _ in touch = value.location })
            .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
                guard onScreen else { return }
                input.shakeCount += 1
                onShake?()
            }
            .onAppear { onScreen = true }
            .onDisappear { onScreen = false }
            .accessibilityHidden(true)  // décoratif : le texte porte l'information
    }

    private var renderInput: CharleInput {
        var i = input
        i.isActive = onScreen && scenePhase == .active
        i.isHeld = touch != nil
        if let touch, !systemReduceMotion, !forceStatic {
            let half = size / 2
            i.gaze = CGPoint(x: max(-1, min(1, touch.x / half - 1)), y: max(-1, min(1, touch.y / half - 1)))
        }
        return i
    }
}

// MARK: - Secousse du téléphone

extension Notification.Name { static let deviceDidShake = Notification.Name("charles.deviceDidShake") }

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake { NotificationCenter.default.post(name: .deviceDidShake, object: nil) }
    }
}

// MARK: - « Réduire les animations » forcé (previews)

private struct CharleForceStaticKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Les previews ne peuvent pas écrire `accessibilityReduceMotion` (lecture seule) : ce réglage le simule.
    var charleForceStatic: Bool {
        get { self[CharleForceStaticKey.self] }
        set { self[CharleForceStaticKey.self] = newValue }
    }
}

// MARK: - Âge : Charle, ou son petit

/// Le petit est le même pantin aux proportions de bébé : grosse tête, grands yeux, petit corps.
enum CharleAge {
    case grown
    /// Encore dans l'œuf : la coquille est dessinée par `EggView`.
    case unhatched
    /// Sorti, un morceau de coquille sur la tête.
    case cub
}

private struct CharleAgeKey: EnvironmentKey { static let defaultValue = CharleAge.grown }
extension EnvironmentValues {
    var charleAge: CharleAge {
        get { self[CharleAgeKey.self] }
        set { self[CharleAgeKey.self] = newValue }
    }
}
