import Foundation

/// Situation dans laquelle Charle peut prendre la parole. Les phrases vivent dans le String Catalog de l'app
/// (clés `charle.<contexte>.<n>`), jamais ici : le moteur ne manipule que des clés.
public enum DialogueContext: String, CaseIterable, Sendable {
    case welcome, protectionOff, offline
    case safe, unknown, suspicious, blocked
    case updateDone, error
    case onboardingWhy, onboardingActivate, onboardingReady, extensionEnabled
    case tap, shaken

    /// Nombre de variantes (3 à 5), numérotées de 1 à `variantCount` dans le catalogue.
    public var variantCount: Int {
        switch self {
        case .welcome, .tap: 4
        default: 3
        }
    }

    /// Humeur à afficher en disant la phrase.
    public var mood: CharleMood {
        switch self {
        case .welcome, .onboardingWhy, .onboardingActivate, .unknown, .tap: .idle
        case .safe, .onboardingReady: .happy
        case .protectionOff, .suspicious: .alert
        case .blocked: .protecting
        case .offline: .sleeping
        case .updateDone, .extensionEnabled: .celebrating
        case .error: .sad
        case .shaken: .thinking
        }
    }

    /// Important : ignore le cooldown et reste permis en mode discret (danger, erreur, moment clé).
    public var isImportant: Bool {
        switch self {
        case .suspicious, .blocked, .error, .extensionEnabled: true
        default: false
        }
    }

    /// Réaction directe à un geste de la personne : permise en mode discret, avec un court délai anti-rafale.
    public var isDirect: Bool { self == .tap || self == .shaken }

    /// La bulle apporte une information : elle est exposée à VoiceOver. Les autres sont purement décoratives.
    public var isInformative: Bool {
        switch self {
        case .welcome, .tap, .shaken, .onboardingWhy, .onboardingActivate, .onboardingReady: false
        default: true
        }
    }
}

public struct DialogueLine: Equatable, Sendable {
    public let context: DialogueContext
    /// 0-based.
    public let variant: Int
    public var key: String { "charle.\(context.rawValue).\(variant + 1)" }
    public var mood: CharleMood { context.mood }
}

/// Choisit quoi dire, 100 % local. Règles : jamais la même variante deux fois de suite dans un contexte,
/// toutes les variantes passent avant qu'une revienne, et un cooldown global garde Charle peu bavard.
public struct DialogueEngine {
    public var mode: CharleMode
    public let cooldown: TimeInterval
    private let now: () -> Date
    private let randomIndex: (Int) -> Int
    private var lastSpokeAt: Date?
    private var lastVariant: [DialogueContext: Int] = [:]
    private var bags: [DialogueContext: [Int]] = [:]

    /// - Parameters:
    ///   - cooldown: délai minimum entre deux bulles « normales » (doublé en mode discret).
    ///   - randomIndex: tire un entier dans `0..<n` ; injectable pour les tests.
    public init(mode: CharleMode = .normal,
                cooldown: TimeInterval = 25,
                now: @escaping () -> Date = Date.init,
                randomIndex: @escaping (Int) -> Int = { Int.random(in: 0..<$0) }) {
        self.mode = mode
        self.cooldown = cooldown
        self.now = now
        self.randomIndex = randomIndex
    }

    /// Prochaine phrase pour ce contexte, ou nil si Charle doit se taire (mode, cooldown).
    public mutating func next(for context: DialogueContext) -> DialogueLine? {
        guard mode != .hidden else { return nil }
        guard context.isImportant || context.isDirect || mode == .normal else { return nil }
        let t = now()
        if let last = lastSpokeAt {
            let gap: TimeInterval = context.isImportant ? 0 : (context.isDirect ? 2 : (mode == .discreet ? cooldown * 2 : cooldown))
            if t.timeIntervalSince(last) < gap { return nil }
        }
        let variant = pickVariant(for: context)
        lastSpokeAt = t
        lastVariant[context] = variant
        return DialogueLine(context: context, variant: variant)
    }

    private mutating func pickVariant(for context: DialogueContext) -> Int {
        let count = context.variantCount
        if bags[context, default: []].isEmpty {
            var fresh = Array(0..<count)
            var shuffled: [Int] = []
            while !fresh.isEmpty { shuffled.append(fresh.remove(at: randomIndex(fresh.count))) }
            // La dernière dite ne doit pas rouvrir le nouveau sac.
            if count > 1, shuffled.last == lastVariant[context] { shuffled.swapAt(0, shuffled.count - 1) }
            bags[context] = shuffled
        }
        return bags[context]!.removeLast()
    }
}
