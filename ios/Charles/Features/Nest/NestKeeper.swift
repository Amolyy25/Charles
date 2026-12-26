import CharlesCore
import Observation
import SwiftUI

/// L'œuf côté app : le garde à jour et envoie Charles à un proche. Les règles vivent dans `Nest`.
@MainActor @Observable
final class NestKeeper {
    private(set) var nest: Nest

    private let ledger: NestLedger
    private let shareURL: URL?
    /// Tests UI : ni contacts ni Messages, chaque envoi réussit avec un numéro fictif.
    private let isSimulated: Bool
    private let flow = InviteFlow()

    init(ledger: NestLedger, shareURL: URL?, isSimulated: Bool) {
        self.ledger = ledger
        self.shareURL = shareURL
        self.isSimulated = isSimulated
        nest = ledger.nest
    }

    /// Le fichier est illisible tant que l'iPhone n'a pas été déverrouillé une fois : l'app a pu démarrer avant.
    /// Un œuf vide ne remplace jamais ce qu'on sait déjà, puisqu'il ne revient jamais en arrière.
    func reload() {
        let saved = ledger.nest
        if saved != Nest() { nest = saved }
    }

    func invite() async -> InviteOutcome {
        // Une fois l'œuf éclos, on peut réécrire à qui on veut.
        let outcome = isSimulated ? .sent(phone: "06 00 00 00 0\(nest.friends)")
            : await flow.run(message: message) { nest.stage != .hatched && nest.knows(phone: $0) }
        if case .sent(let phone) = outcome, nest.stage != .hatched, !record({ $0.addFriend(phone: phone) }) { return .notSaved }
        return outcome
    }

    func hatch() -> Bool { record { $0.hatch() } }

    /// `false` : rien n'a pu être enregistré, l'œuf reste comme il était.
    @discardableResult
    func record(_ change: (inout Nest) -> Void) -> Bool {
        guard let updated = ledger.update(change) else { return false }
        nest = updated
        return true
    }

    private var message: String {
        let text = nest.stage == .hatched
            ? String(localized: "Coucou ! Je te présente Charles, un petit panda roux qui repère les liens piégés avant qu'on clique dessus.")
            : String(localized: "Coucou ! Je te présente Charles, un petit panda roux qui repère les liens piégés avant qu'on clique dessus. En te l'envoyant, j'aide son œuf à éclore 🥚")
        return shareURL.map { "\(text)\n\($0.absoluteString)" } ?? text
    }
}
