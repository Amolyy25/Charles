import Foundation

/// La collection d'une personne : compteurs, gemmes gagnées, gemme portée.
/// Règles : un compteur ne redescend jamais, une gemme gagnée le reste, et on ne porte qu'une gemme gagnée.
/// Les clés sont enregistrées en texte : une gemme inconnue (version plus récente) est ignorée sans perdre le reste.
public struct GemCollection: Codable, Equatable, Sendable {
    private var counts: [String: Int] = [:]
    private var lastProtectedDay: Date?
    private var unlockDates: [String: Date] = [:]
    private var celebrated: Set<String> = []
    private var wornID: String?
    /// 16 bits du code de chaque site signalé, pour ne pas compter deux fois le même. Trop court pour retrouver un site :
    /// des millions partagent chaque valeur. Optionnel : absent des premières collections enregistrées.
    private var reportMarks: Set<UInt16>?

    public init() {}

    // MARK: Lecture

    public func count(of metric: GemMetric) -> Int { counts[metric.rawValue] ?? 0 }
    /// Avancement vers une gemme, plafonné à son objectif (100 % dès qu'elle est gagnée).
    public func progress(toward gem: Gem) -> Int { isUnlocked(gem) ? gem.target : min(count(of: gem.metric), gem.target) }
    public func fraction(toward gem: Gem) -> Double { Double(progress(toward: gem)) / Double(gem.target) }

    public func isUnlocked(_ gem: Gem) -> Bool { unlockDates[gem.rawValue] != nil }
    public func unlockDate(of gem: Gem) -> Date? { unlockDates[gem.rawValue] }
    public var unlocked: [Gem] { Gem.allCases.filter(isUnlocked) }
    public var worn: Gem? { wornID.flatMap(Gem.init(rawValue:)).flatMap { isUnlocked($0) ? $0 : nil } }

    /// La gemme la plus proche d'être gagnée (à égalité : l'ordre de la collection).
    public var next: Gem? {
        let locked = Gem.allCases.filter { !isUnlocked($0) }
        return locked.max { fraction(toward: $0) < fraction(toward: $1) }.map { best in
            locked.first { fraction(toward: $0) == fraction(toward: best) } ?? best
        }
    }

    /// Gagnées mais pas encore fêtées, la plus rare d'abord.
    public var toCelebrate: [Gem] {
        unlocked.filter { !celebrated.contains($0.rawValue) }.sorted { $0.rarity > $1.rarity }
    }

    // MARK: Écriture

    public mutating func add(_ metric: GemMetric) { counts[metric.rawValue, default: 0] += 1 }

    /// Un même site ne compte qu'une fois, même signalé depuis l'app puis depuis Safari.
    public mutating func addReport(ofSite site: Hash8) {
        var marks = reportMarks ?? []
        if marks.insert(UInt16(truncatingIfNeeded: site.value)).inserted { add(.reports) }
        reportMarks = marks
    }

    /// Pour les totaux tenus ailleurs (pièges, cours).
    public mutating func raise(_ metric: GemMetric, to total: Int) {
        counts[metric.rawValue] = max(count(of: metric), total)
    }

    /// Compte au plus une fois par jour. Une horloge reculée ne rapporte rien, mais on repart de cette date :
    /// sinon un jour enregistré avec une horloge en avance bloquerait le compteur jusque-là.
    public mutating func markProtected(on date: Date, calendar: Calendar = .current) {
        if let last = lastProtectedDay, calendar.isDate(date, inSameDayAs: last) { return }
        let isRollback = lastProtectedDay.map { date < $0 } ?? false
        lastProtectedDay = date
        if !isRollback { add(.protectedDays) }
    }

    public mutating func markCelebrated(_ gems: [Gem]) { celebrated.formUnion(gems.map(\.rawValue)) }

    /// `nil` : retour au thème d'origine. Une gemme non gagnée est ignorée.
    public mutating func wear(_ gem: Gem?) {
        guard let gem else { wornID = nil; return }
        if isUnlocked(gem) { wornID = gem.rawValue }
    }

    mutating func unlockReached(at date: Date) {
        for gem in Gem.allCases where !isUnlocked(gem) && count(of: gem.metric) >= gem.target {
            unlockDates[gem.rawValue] = date
        }
    }
}

/// La collection sur disque (App Group) : l'app et l'extension Safari y écrivent. Jamais envoyée nulle part.
public struct GemLedger: Sendable {
    private let storage: SharedStorage
    public init(storage: SharedStorage) { self.storage = storage }

    public var collection: GemCollection {
        storage.readJSON(GemCollection.self, at: storage.gemsURL) ?? GemCollection()
    }

    /// Applique un changement, attribue les gemmes atteintes, et rend la collection à jour (`nil` si l'enregistrement a échoué).
    @discardableResult
    public func update(at date: Date = Date(), _ change: (inout GemCollection) -> Void) -> GemCollection? {
        storage.updateJSON(at: storage.gemsURL, default: GemCollection()) {
            change(&$0)
            $0.unlockReached(at: date)
        }
    }
}
