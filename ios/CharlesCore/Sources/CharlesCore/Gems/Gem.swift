import Foundation

/// Ce que Charle compte pour offrir des gemmes. Uniquement des nombres : jamais un lien ni un hôte.
public enum GemMetric: String, CaseIterable, Sendable {
    /// Jours (non consécutifs) où la protection était active. Un compteur qui ne redescend jamais, pas une série à perdre.
    case protectedDays
    /// Pièges différents évités dans Safari (retourner sur le même site ne rapporte rien).
    case traps
    /// Liens vérifiés à la main.
    case checks
    /// Sites différents signalés.
    case reports
    /// Cours lus.
    case courses
    /// L'œuf de Charle a éclos (0 ou 1).
    case hatchlings
}

public enum GemRarity: Int, CaseIterable, Comparable, Sendable {
    case common, rare, epic, legendary
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// Une gemme = un objectif + un thème (`theme`). Les valeurs brutes sont enregistrées : ne jamais les renommer.
public enum Gem: String, CaseIterable, Identifiable, Sendable {
    // Dans l'ordre de la collection : des plus accessibles aux plus lointaines.
    case roseQuartz, topaz, amethyst, turquoise
    case opal, lapis, pearl, fluorite
    case amber, obsidian, labradorite, tanzanite, diamond

    public var id: String { rawValue }

    public var metric: GemMetric { goal.metric }
    public var target: Int { goal.target }

    private var goal: (metric: GemMetric, target: Int) {
        switch self {
        case .roseQuartz: (.protectedDays, 1)
        case .opal: (.protectedDays, 7)
        case .obsidian: (.protectedDays, 30)
        case .diamond: (.protectedDays, 100)
        case .amethyst: (.traps, 1)
        case .lapis: (.traps, 10)
        case .tanzanite: (.traps, 50)
        case .topaz: (.checks, 1)
        case .labradorite: (.checks, 25)
        case .turquoise: (.reports, 1)
        case .fluorite: (.reports, 5)
        case .pearl: (.courses, 9)
        case .amber: (.hatchlings, 1)
        }
    }

    public var rarity: GemRarity {
        switch self {
        case .roseQuartz, .topaz, .amethyst, .turquoise: .common
        case .opal, .lapis, .pearl, .fluorite: .rare
        case .amber, .obsidian, .labradorite, .tanzanite: .epic
        case .diamond: .legendary
        }
    }
}
