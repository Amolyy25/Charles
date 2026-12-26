import CharlesCore
import Observation
import SwiftUI

/// La collection côté app : la garde à jour, applique le thème de la gemme portée et décide quand fêter une nouvelle gemme.
/// Les règles (objectifs, gemme gagnée pour toujours…) vivent dans `GemCollection`.
@MainActor @Observable
final class GemCabinet {
    private(set) var collection: GemCollection
    /// Gemmes en cours de fête, la plus rare d'abord. Vide = rien à l'écran.
    private(set) var celebrating: [Gem] = []

    private let ledger: GemLedger
    private var celebrationTask: Task<Void, Never>?
    /// Écrans qu'une fête ne doit pas recouvrir (verdict) ou qui la cacheraient (feuille ouverte).
    private var holds: Set<UUID> = []
    /// Une fête s'est présentée pendant qu'un écran la retenait.
    private var isWaiting = false

    init(ledger: GemLedger) {
        self.ledger = ledger
        collection = ledger.collection
        applyTheme()
    }

    func record(_ change: (inout GemCollection) -> Void) {
        guard let updated = ledger.update(change) else { return }
        collection = updated
        applyTheme()
    }

    /// Reprend les totaux tenus ailleurs, et ce que l'extension Safari a écrit entre-temps.
    func sync(traps: Int, courses: Int, hatchlings: Int) {
        record { $0.raise(.traps, to: traps); $0.raise(.courses, to: courses); $0.raise(.hatchlings, to: hatchlings) }
    }

    /// `nil` : retour au thème d'origine.
    func wear(_ gem: Gem?) {
        record { $0.wear(gem) }
    }

    /// Fête les gemmes en attente après une courte pause, le temps que l'écran en cours finisse de réagir.
    func celebrate(after delay: Duration) {
        guard celebrating.isEmpty, !collection.toCelebrate.isEmpty else { return }
        celebrationTask?.cancel()
        celebrationTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            guard holds.isEmpty else { isWaiting = true; return }
            celebrating = collection.toCelebrate
        }
    }

    func setHold(_ id: UUID, _ active: Bool) {
        if active { holds.insert(id); return }
        guard holds.remove(id) != nil, holds.isEmpty, isWaiting else { return }
        isWaiting = false
        celebrate(after: .seconds(0.5))
    }

    /// Marquées fêtées à la fermeture seulement : si l'app est quittée avant, la surprise reste à venir.
    func endCelebration() {
        let seen = celebrating
        record { $0.markCelebrated(seen) }
        celebrating = []
    }

    private func applyTheme() { Appearance.shared.apply(collection.worn?.theme ?? .original) }
}
