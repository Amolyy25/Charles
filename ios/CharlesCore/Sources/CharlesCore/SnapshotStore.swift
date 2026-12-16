import CryptoKit
import Foundation

public struct SnapshotInfo: Codable, Equatable, Sendable {
    public var version: UInt32
    public var sha256: String
    public var etag: String?
    public var nDomains: Int
    public var nUrls: Int
    public var updatedAt: Date
    /// Dernière fois qu'on a confirmé auprès du serveur que la liste est à jour.
    public var checkedAt: Date?

    public init(version: UInt32, sha256: String, etag: String?, nDomains: Int, nUrls: Int, updatedAt: Date, checkedAt: Date? = nil) {
        self.version = version; self.sha256 = sha256; self.etag = etag
        self.nDomains = nDomains; self.nUrls = nUrls; self.updatedAt = updatedAt; self.checkedAt = checkedAt
    }
}

public enum UpdateOutcome: Equatable, Sendable {
    case updated(SnapshotInfo)
    case alreadyUpToDate(SnapshotInfo)
}

/// Télécharge, vérifie (sha256 + format) et installe le snapshot de façon atomique.
public actor SnapshotStore {
    private let storage: SharedStorage
    private let api: APIClient?

    public init(storage: SharedStorage, api: APIClient?) {
        self.storage = storage
        self.api = api
    }

    public nonisolated var info: SnapshotInfo? { storage.readJSON(SnapshotInfo.self, at: storage.infoURL) }

    /// Snapshot mappé, ou nil si absent/corrompu.
    public nonisolated func open() -> SnapshotFile? {
        info == nil ? nil : try? SnapshotFile(url: storage.snapshotURL)
    }

    @discardableResult
    public func update() async throws -> UpdateOutcome {
        guard let api else { throw CharlesError.notConfigured }
        let current = info
        let meta = try await api.meta()
        if let current, current.sha256 == meta.sha256, open() != nil {
            return .alreadyUpToDate(markChecked(current))
        }
        guard let (file, etag) = try await api.downloadSnapshot(etag: open() == nil ? nil : current?.etag) else {
            if let current { return .alreadyUpToDate(markChecked(current)) }
            throw CharlesError.badResponse
        }
        defer { try? FileManager.default.removeItem(at: file) }

        guard try Self.sha256Hex(of: file) == meta.sha256.lowercased() else { throw CharlesError.integrity }
        let parsed = try SnapshotFile(url: file)  // valide magic + taille exacte
        let newInfo = SnapshotInfo(version: parsed.version, sha256: meta.sha256.lowercased(), etag: etag,
                                   nDomains: parsed.domainCount, nUrls: parsed.urlCount, updatedAt: Date(), checkedAt: Date())

        // Remplacement atomique : l'extension ne voit jamais un fichier à moitié écrit.
        let fm = FileManager.default
        if fm.fileExists(atPath: storage.snapshotURL.path) {
            _ = try fm.replaceItemAt(storage.snapshotURL, withItemAt: file)
        } else {
            try fm.moveItem(at: file, to: storage.snapshotURL)
        }
        try storage.writeJSON(newInfo, to: storage.infoURL)
        return .updated(newInfo)
    }

    private func markChecked(_ info: SnapshotInfo) -> SnapshotInfo {
        var refreshed = info
        refreshed.checkedAt = Date()
        try? storage.writeJSON(refreshed, to: storage.infoURL)
        return refreshed
    }

    /// Hash en flux (blocs de 1 Mo) : pas de chargement complet en RAM.
    static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
