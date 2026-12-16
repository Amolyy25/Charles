import CharlesCore
import SwiftUI
import UIKit

/// Ce que l'interface fait vivre à l'avatar, indépendamment de la façon de le dessiner.
/// Un futur avatar Rive le traduit en propriétés de Data Binding (voir `RiveCharleView`).
struct CharleInput: Equatable {
    /// Direction du regard, de -1 à 1 sur chaque axe (0 = droit devant).
    var gaze: CGPoint = .zero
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

/// Point d'entrée unique dans l'app. Gère les interactions (regard, tap, secousse), pas le dessin.
/// Pour passer à Rive : changer `Implementation` pour `RiveCharleView`. Rien d'autre ne bouge.
struct CharleView: View {
    typealias Implementation = NativeCharleAvatar

    let mood: CharleMood
    var size: CGFloat = 160
    var onTap: (() -> Void)?
    var onShake: (() -> Void)?

    @State private var input = CharleInput()
    @State private var onScreen = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.charleForceStatic) private var forceStatic
    private var reduceMotion: Bool { systemReduceMotion || forceStatic }

    var body: some View {
        Implementation(mood: mood, input: renderInput)
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            .onTapGesture {
                input.tapCount += 1
                Haptics.tap()
                onTap?()
            }
            // Simultané : n'empêche ni le défilement ni les boutons voisins.
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        guard !reduceMotion else { return }
                        let x = (v.location.x - size / 2) / (size / 2), y = (v.location.y - size / 2) / (size / 2)
                        input.gaze = CGPoint(x: max(-1, min(1, x)), y: max(-1, min(1, y)))
                    }
                    .onEnded { _ in input.gaze = .zero }
            )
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
