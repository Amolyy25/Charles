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
        guard store.open() != nil else {
            _ = try Self.normalize(input)  // une saisie invalide reste signalée comme telle
            throw CharlesError.noSnapshot
        }
        return try link(for: input)
    }

    /// Comme `lookupLocally`, mais sans base installée le lien est simplement « non listé ».
    public func link(for input: String) throws -> CheckedLink {
        let (host, url) = try Self.normalize(input)
        let d = Normalizer.hash8(of: host), u = Normalizer.hash8(of: url)
        let listed = store.open().map { $0.containsDomain(d) || $0.containsURL(u) } ?? false
        return CheckedLink(host: host, domainHash: d, urlHash: u, listedLocally: listed)
    }

    /// Analyse approfondie côté serveur (adresse envoyée en clair, non conservée) : score de confiance + raisons.
    public func analyze(_ input: String) async throws -> LinkAnalysis {
        guard let api else { throw CharlesError.notConfigured }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CharlesError.invalidInput }
        do {
            return try await api.analyze(url: trimmed)
        } catch CharlesError.server(status: 422) {
            throw CharlesError.invalidInput
        }
    }

    /// Premiers indices pendant l'analyse. Un simple bonus : `nil` au moindre souci, l'analyse seule fait foi.
    public func preview(_ input: String) async -> LinkPreview? {
        try? await api?.preview(url: input.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Chemin de l'extension Safari : pas de hit local → rien n'est envoyé.
    /// Hit local → confirmation serveur (hashs) ; hors-ligne → "suspect" (jamais de blocage dur non confirmé).
    public func verdictForNavigation(_ input: String) async -> LinkResult? {
        guard let link = listedForNavigation(input) else { return nil }
        return await confirm(link)
    }

    /// 1re étape de l'extension, instantanée et sans réseau : le lien n'est retenu que s'il figure dans la liste locale.
    public func listedForNavigation(_ input: String) -> CheckedLink? {
        guard let link = try? link(for: input), link.listedLocally else { return nil }
        return link
    }

    /// 2e étape : confirmation serveur d'un lien listé localement (seuls les hashs partent).
    /// `nil` = le serveur ne le connaît pas (collision de hash8 ou entrée expirée) : pas d'alerte.
    public func confirm(_ link: CheckedLink) async -> LinkResult? {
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
