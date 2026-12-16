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
}

/// Historique local des blocages (App Group). Jamais envoyé nulle part.
public struct BlockLog: Sendable {
    static let maxEvents = 200
    private let storage: SharedStorage
    public init(storage: SharedStorage) { self.storage = storage }

    private func load() -> BlockLogFile { storage.readJSON(BlockLogFile.self, at: storage.blockLogURL) ?? BlockLogFile() }

    public var total: Int { load().total }
    public var events: [BlockEvent] { load().events }

    /// Lecture-modification-écriture sérialisée entre processus (app + extension) par NSFileCoordinator.
    private func mutate(_ change: @escaping (inout BlockLogFile) -> Void) {
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: storage.blockLogURL, options: .forMerging, error: &coordinationError) { url in
            var file = storage.readJSON(BlockLogFile.self, at: url) ?? BlockLogFile()
            change(&file)
            try? storage.writeJSON(file, to: url)
        }
    }

    public func record(host: String, verdict: Verdict, date: Date = Date()) {
        mutate { file in
            file.total += 1
            file.events.insert(BlockEvent(id: UUID(), date: date, host: host, verdict: verdict), at: 0)
            if file.events.count > Self.maxEvents { file.events.removeLast(file.events.count - Self.maxEvents) }
        }
    }

    public func clear() {
        mutate { $0 = BlockLogFile() }
    }
}
