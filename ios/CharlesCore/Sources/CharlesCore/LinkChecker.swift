import Foundation

public struct CheckedLink: Equatable, Sendable {
    public let host: String
    public let domainHash: Hash8
    public let urlHash: Hash8
    public let listedLocally: Bool
}

public struct LinkResult: Equatable, Sendable {
    public enum Source: Sendable { case local, server, offlineFallback }
    public let link: CheckedLink
    public let verdict: Verdict
    public let source: Source
}

/// Logique de vérification partagée par l'app et l'extension.
public struct LinkChecker: Sendable {
    private let store: SnapshotStore
    private let api: APIClient?

    public init(store: SnapshotStore, api: APIClient?) {
        self.store = store
        self.api = api
    }

    /// Instantané, 100 % local. Lève `.noSnapshot` si aucune base n'est installée.
    public func lookupLocally(_ input: String) throws -> CheckedLink {
        let (host, url) = try Self.normalize(input)
        guard let snapshot = store.open() else { throw CharlesError.noSnapshot }
        let d = Normalizer.hash8(of: host), u = Normalizer.hash8(of: url)
        return CheckedLink(host: host, domainHash: d, urlHash: u,
                           listedLocally: snapshot.containsDomain(d) || snapshot.containsURL(u))
    }

    /// Demande explicite au serveur (hashs uniquement).
    public func askServer(_ link: CheckedLink) async throws -> Verdict {
        guard let api else { throw CharlesError.notConfigured }
        let response = try await api.check(domain: link.domainHash, url: link.urlHash)
        return response.verdict == .unknown ? .safe : response.asVerdict
    }

    /// Chemin de l'extension Safari : pas de hit local → rien n'est envoyé.
    /// Hit local → confirmation serveur (hashs) ; hors-ligne → "suspect" (jamais de blocage dur non confirmé).
    public func verdictForNavigation(_ input: String) async -> LinkResult? {
        guard let link = try? lookupLocally(input), link.listedLocally else { return nil }
        do {
            let response = try await api?.check(domain: link.domainHash, url: link.urlHash)
            guard let response else { return LinkResult(link: link, verdict: .suspicious, source: .offlineFallback) }
            // Le serveur est la référence : "unknown" = collision de hash8 ou entrée expirée.
            return response.verdict == .unknown ? nil : LinkResult(link: link, verdict: response.asVerdict, source: .server)
        } catch {
            return LinkResult(link: link, verdict: .suspicious, source: .offlineFallback)
        }
    }

    static func normalize(_ input: String) throws -> (host: String, url: String) {
        do {
            let url = try Normalizer.normalizeURL(input)
            // L'hôte est déjà normalisé dans `url` : ne pas le renormaliser (retirerait un 2e « www. »).
            return (String(url.prefix { $0 != "/" }), url)
        } catch { throw CharlesError.invalidInput }
    }
}
