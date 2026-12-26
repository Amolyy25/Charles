import Foundation

/// L'œuf de Charle : il éclot quand l'app a été envoyée à trois personnes différentes, puis son petit reste pour toujours.
/// Aucun numéro ni nom n'est gardé : seulement 16 bits du code de chaque numéro, juste assez pour ne pas compter deux
/// fois la même personne (des milliers de numéros partagent chaque valeur).
public struct Nest: Codable, Equatable, Sendable {
    public static let goal = 3

    public enum Stage: Equatable, Sendable {
        /// Encore dans l'œuf, avec le nombre de proches prévenus (0 à 2).
        case egg(friends: Int)
        /// Le compte y est : il attend qu'on touche l'œuf. L'éclosion ne se rate donc jamais, même si l'app se ferme.
        case ready
        case hatched
    }

    private var friendMarks: Set<UInt16> = []
    private var hatchedAt: Date?

    public init() {}

    public var friends: Int { min(friendMarks.count, Self.goal) }
    public var stage: Stage {
        if hatchedAt != nil { return .hatched }
        return friends < Self.goal ? .egg(friends: friends) : .ready
    }

    public func knows(phone: String) -> Bool { Self.mark(phone).map(friendMarks.contains) ?? false }

    /// Un numéro déjà compté, ou sans aucun chiffre, ne change rien. Une fois l'œuf prêt, plus rien n'est noté.
    public mutating func addFriend(phone: String) {
        guard case .egg = stage, let mark = Self.mark(phone) else { return }
        friendMarks.insert(mark)
    }

    public mutating func hatch(at date: Date = Date()) {
        if stage == .ready { hatchedAt = date }
    }

    /// Les 9 derniers chiffres : « 06 00 00 00 01 » et « +33 6 00 00 00 01 » sont la même personne.
    private static func mark(_ phone: String) -> UInt16? {
        let digits = phone.compactMap(\.wholeNumberValue).suffix(9).map(String.init).joined()
        return digits.isEmpty ? nil : UInt16(truncatingIfNeeded: Normalizer.hash8(of: digits).value)
    }
}

/// L'œuf sur disque. Jamais envoyé nulle part.
public struct NestLedger: Sendable {
    private let storage: SharedStorage
    public init(storage: SharedStorage) { self.storage = storage }

    public var nest: Nest { storage.readJSON(Nest.self, at: storage.nestURL) ?? Nest() }

    /// Rend l'œuf à jour (`nil` si l'enregistrement a échoué).
    public func update(_ change: (inout Nest) -> Void) -> Nest? {
        storage.updateJSON(at: storage.nestURL, default: Nest(), change)
    }
}
