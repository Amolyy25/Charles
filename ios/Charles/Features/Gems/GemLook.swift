import CharlesCore
import SwiftUI

/// Les mots d'une gemme.
extension Gem {
    var name: LocalizedStringResource {
        switch self {
        case .roseQuartz: "Quartz rose"
        case .topaz: "Topaze"
        case .amethyst: "Améthyste"
        case .turquoise: "Turquoise"
        case .opal: "Opale"
        case .lapis: "Lapis-lazuli"
        case .pearl: "Perle"
        case .fluorite: "Fluorite"
        case .amber: "Ambre"
        case .obsidian: "Obsidienne"
        case .labradorite: "Labradorite"
        case .tanzanite: "Tanzanite"
        case .diamond: "Diamant"
        }
    }

    /// Ce qu'il faut faire pour la gagner.
    var goalText: String {
        switch metric {
        case .protectedDays: target == 1 ? String(localized: "Protection activée dans Safari") : String(localized: "\(target) jours de protection")
        case .traps: target == 1 ? String(localized: "Un premier piège évité") : String(localized: "\(target) pièges différents évités")
        case .checks: target == 1 ? String(localized: "Un premier lien vérifié") : String(localized: "\(target) liens vérifiés")
        case .reports: target == 1 ? String(localized: "Un premier site signalé") : String(localized: "\(target) sites signalés")
        case .courses: String(localized: "Tous les cours lus")
        case .hatchlings: String(localized: "L'œuf de Charle a éclos")
        }
    }

    /// Comment ça avance, sans jamais pousser à prendre un risque.
    var hint: LocalizedStringResource {
        switch metric {
        case .protectedDays: "Garde-moi activé dans Safari, je m'occupe du reste. Un jour manqué ne fait rien perdre."
        case .traps: "Rien à faire : je compte tout seul quand un piège croise ta route. N'en cherche surtout pas !"
        case .checks: "Colle un lien qui te fait douter dans l'onglet Vérifier."
        case .reports: "Signale un site quand il te paraît vraiment louche. Tu protèges aussi les autres."
        case .courses: "Deux minutes par cours, à ton rythme."
        case .hatchlings: "Parle de moi à 3 proches depuis la carte de l'œuf, sur l'accueil."
        }
    }
}

extension GemRarity {
    var label: LocalizedStringResource {
        switch self {
        case .common: "Commune"
        case .rare: "Rare"
        case .epic: "Épique"
        case .legendary: "Légendaire"
        }
    }
}

/// La matière d'une gemme : sa taille et ses couleurs, de l'ombre à la lumière.
struct GemLook {
    let cut: GemMesh
    let stops: [RGB]
    /// Écart de teinte d'une facette à l'autre : fort pour les pierres irisées, nul dans la gangue.
    var fire = 0.14

    /// Pierre encore dans sa gangue : la bonne silhouette, sans ses couleurs.
    func locked(dark: Bool) -> GemLook {
        GemLook(cut: cut, stops: dark ? [RGB(0x2B2B33), RGB(0x494954), RGB(0x6A6A77)] : [RGB(0x8C8C98), RGB(0xB0B0BA), RGB(0xD6D6DD)], fire: 0)
    }
}

extension Gem {
    var look: GemLook {
        func hex(_ values: UInt32...) -> [RGB] { values.map { RGB($0) } }
        return switch self {
        case .roseQuartz: GemLook(cut: .crystal, stops: hex(0x9C2F63, 0xE0709F, 0xFFB3CE, 0xFFE9F0))
        case .topaz: GemLook(cut: .brilliant, stops: hex(0x064374, 0x1486CE, 0x62C4FA, 0xDDF5FF))
        case .amethyst: GemLook(cut: .cluster, stops: hex(0x35106E, 0x7434C8, 0xAE76F2, 0xEBD9FF))
        case .turquoise: GemLook(cut: .cushion, stops: hex(0x00515C, 0x0A9CA3, 0x4FD6CF, 0xD2FBF3))
        case .opal: GemLook(cut: .pebble, stops: hex(0x6A7BE0, 0x7ADFD6, 0xFFB7DD, 0xFFE9B8, 0xFFFFFF), fire: 0.55)
        case .lapis: GemLook(cut: .octahedron, stops: hex(0x0A1B66, 0x1F49C6, 0x4C7DF0, 0xF6D67A))
        case .pearl: GemLook(cut: .pearl, stops: hex(0x9A8791, 0xD9C6CC, 0xF6EBE8, 0xFFFFFF))
        case .fluorite: GemLook(cut: .octahedron, stops: hex(0x5A1F86, 0xB04FCB, 0x6FD8B0, 0xE4FFF2), fire: 0.32)
        case .amber: GemLook(cut: .egg, stops: hex(0x7A3A08, 0xC9771C, 0xF6B74A, 0xFFF0C4), fire: 0.2)
        case .obsidian: GemLook(cut: .shard, stops: hex(0x08080D, 0x22222C, 0x4C4C60, 0xC9C9E0))
        case .labradorite: GemLook(cut: .pebble, stops: hex(0x16303F, 0x1F6E9C, 0x35B3C9, 0xE3B54E, 0xD9F2F5), fire: 0.45)
        case .tanzanite: GemLook(cut: .drop, stops: hex(0x1B0F6B, 0x4632D2, 0x8878FA, 0xDCD6FF))
        case .diamond: GemLook(cut: .brilliant, stops: hex(0x5B9DBE, 0xA6DDF3, 0xE4F8FF, 0xFFFFFF), fire: 0.4)
        }
    }
}
