import Foundation

public struct BlockEvent: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    /// Hôte normalisé uniquement (jamais le chemin ni la query).
    public let host: String
    public let verdict: Verdict

    public init(id: UUID = UUID(), date: Date = Date(), host: String, verdict: Verdict) {
        self.id = id; self.date = date; self.host = host; self.verdict = verdict
    }
}

struct BlockLogFile: Codable {
    var total: Int = 0
    var events: [BlockEvent] = []
    /// Nombre de pièges différents, gardé même si l'historique est effacé. Absent des fichiers d'avant les gemmes.
    var distinctTraps: Int?

    var trapCount: Int { distinctTraps ?? Set(events.map(\.host)).count }
}

/// Historique local des blocages (App Group). Jamais envoyé nulle part.
public struct BlockLog: Sendable {
    static let maxEvents = 200
    private let storage: SharedStorage
    public init(storage: SharedStorage) { self.storage = storage }

    private func load() -> BlockLogFile { storage.readJSON(BlockLogFile.self, at: storage.blockLogURL) ?? BlockLogFile() }

    public var total: Int { load().total }
    public var events: [BlockEvent] { load().events }
    /// Pièges différents évités : retourner sur un site déjà dans l'historique ne compte pas.
    public var distinctTraps: Int { load().trapCount }

    private func mutate(_ change: (inout BlockLogFile) -> Void) {
        storage.updateJSON(at: storage.blockLogURL, default: BlockLogFile(), change)
    }

    public func record(host: String, verdict: Verdict, date: Date = Date()) {
        mutate { file in
            file.distinctTraps = file.trapCount + (file.events.contains { $0.host == host } ? 0 : 1)
            file.total += 1
            file.events.insert(BlockEvent(id: UUID(), date: date, host: host, verdict: verdict), at: 0)
            if file.events.count > Self.maxEvents { file.events.removeLast(file.events.count - Self.maxEvents) }
        }
    }

    /// Efface tous les sites ; seul reste un nombre, sans aucun nom.
    public func clear() {
        mutate { $0 = BlockLogFile(distinctTraps: $0.trapCount) }
    }
}
