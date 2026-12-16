import Foundation

/// Les 4 états affichés partout (app et extension).
public enum Verdict: String, Codable, Sendable, CaseIterable {
    case safe, suspicious, malicious, unknown
}

public enum CharlesError: Error, Equatable {
    case offline
    /// La requête a expiré (serveur trop lent) : le réseau, lui, fonctionne.
    case timeout
    case rateLimited(retryAfter: Int?)
    case server(status: Int)
    case badResponse
    case integrity
    case invalidInput
    case noSnapshot
    case notConfigured
}

extension CharlesError {
    /// Panne passagère côté serveur (502/503) : un 2e essai a des chances d'aboutir. Pas 504 : l'analyse a déjà
    /// épuisé son temps, la relancer ferait attendre encore autant.
    public var isTransientServerError: Bool { if case .server(let status) = self { status == 502 || status == 503 } else { false } }
}
