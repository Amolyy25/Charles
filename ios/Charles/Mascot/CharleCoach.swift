import CharlesCore
import Observation
import SwiftUI
import UIKit

/// Chef d'orchestre de Charle : choisit quoi dire (DialogueEngine), affiche une bulle à la fois, puis la retire seule.
/// Ne touche jamais aux verdicts ni aux statuts : ils restent portés par le texte de l'interface.
@MainActor @Observable
final class CharleCoach {
    enum Spot { case onboarding, home, check, nest }

    struct Bubble: Equatable, Identifiable {
        let id = UUID()
        let text: String
        let spot: Spot
        /// Apporte une information : lue par VoiceOver. Sinon purement décorative.
        let informative: Bool
    }

    private static let modeKey = "charleMode"

    private(set) var bubble: Bubble?
    var mode: CharleMode {
        didSet {
            engine.mode = mode
            UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey)
            if mode == .hidden { dismiss() }
        }
    }

    private var engine: DialogueEngine
    private var dismissTask: Task<Void, Never>?

    init() {
        let stored = UserDefaults.standard.string(forKey: Self.modeKey).flatMap(CharleMode.init(rawValue:)) ?? .normal
        mode = stored
        engine = DialogueEngine(mode: stored)
    }

    var isHidden: Bool { mode == .hidden }

    /// Réplique dans la langue de l'appareil ; si elle n'y est pas traduite, en français (langue de référence)
    /// plutôt que la clé brute (« charle.tap.4 »).
    static func text(for key: String, bundle: Bundle = .main) -> String {
        let text = bundle.localizedString(forKey: key, value: nil, table: nil)
        guard text == key, let path = bundle.path(forResource: "fr", ofType: "lproj"),
              let french = Bundle(path: path) else { return text }
        return french.localizedString(forKey: key, value: nil, table: nil)
    }

    func say(_ context: DialogueContext, in spot: Spot) {
        guard let line = engine.next(for: context) else { return }
        let text = Self.text(for: line.key)
        let words = text.split(separator: " ").count
        // Plus longtemps si VoiceOver est actif : la lecture prend du temps.
        let seconds = min(8, max(3.5, 2.2 + Double(words) * 0.4)) + (UIAccessibility.isVoiceOverRunning ? 4 : 0)
        bubble = Bubble(text: text, spot: spot, informative: context.isInformative)
        let id = bubble?.id
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, self?.bubble?.id == id else { return }
            self?.bubble = nil
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        bubble = nil
    }
}
