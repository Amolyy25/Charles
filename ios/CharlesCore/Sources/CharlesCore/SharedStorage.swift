import Foundation

/// Conteneur App Group partagé entre l'app et l'extension : snapshot, métadonnées, journal, réglages.
public struct SharedStorage: Sendable {
    public let directory: URL
    public let groupID: String
    /// false = conteneur App Group introuvable (mauvaise config de signature) : l'extension ne verrait jamais la liste.
    public let isShared: Bool

    /// `groupID` vient de l'Info.plist (clé CharlesAppGroup). Si le conteneur est indisponible
    /// (tests, simulateur non signé), on retombe sur un dossier local pour ne jamais crasher.
    /// `overrideDirectory` : tests uniquement.
    public init(groupID: String, overrideDirectory: URL? = nil) {
        self.groupID = groupID
        let shared = overrideDirectory ?? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
        self.isShared = shared != nil
        let base = shared ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.directory = base.appendingPathComponent("Charles", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public var snapshotURL: URL { directory.appendingPathComponent("snapshot.bin") }
    public var infoURL: URL { directory.appendingPathComponent("snapshot-info.json") }
    var blockLogURL: URL { directory.appendingPathComponent("blocks.json") }
    var gemsURL: URL { directory.appendingPathComponent("gems.json") }
    var nestURL: URL { directory.appendingPathComponent("nest.json") }

    public var defaults: UserDefaults { UserDefaults(suiteName: groupID) ?? .standard }

    public func readJSON<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder.charles.decode(type, from: data)
    }

    public func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        try JSONEncoder.charles.encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Lecture-modification-écriture sérialisée entre processus (app + extension) par NSFileCoordinator.
    /// Rend la valeur enregistrée, ou `nil` si rien n'a pu l'être : l'appelant garde alors ce qu'il avait.
    @discardableResult
    func updateJSON<T: Codable>(at url: URL, default empty: T, _ change: (inout T) -> Void) -> T? {
        var saved: T?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: nil) { url in
            var value = readJSON(T.self, at: url) ?? empty
            change(&value)
            if (try? writeJSON(value, to: url)) != nil { saved = value }
        }
        return saved
    }
}

extension JSONEncoder { static let charles: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }() }
extension JSONDecoder { static let charles: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }() }

/// Réglages partagés (l'extension lit aussi certains).
public struct CharlesSettings: Sendable {
    private let storage: SharedStorage
    public init(storage: SharedStorage) { self.storage = storage }

    public var autoUpdate: Bool {
        get { storage.defaults.object(forKey: "autoUpdate") as? Bool ?? true }
        nonmutating set { storage.defaults.set(newValue, forKey: "autoUpdate") }
    }
    public var onboardingDone: Bool {
        get { storage.defaults.bool(forKey: "onboardingDone") }
        nonmutating set { storage.defaults.set(newValue, forKey: "onboardingDone") }
    }
    /// Dernière fois que l'extension a répondu (preuve qu'elle est activée).
    public var extensionHeartbeat: Date? {
        get { storage.defaults.object(forKey: "extensionHeartbeat") as? Date }
        nonmutating set { storage.defaults.set(newValue, forKey: "extensionHeartbeat") }
    }
}
