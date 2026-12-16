import Foundation

/// Les 4 états affichés partout (app et extension).
public enum Verdict: String, Codable, Sendable, CaseIterable {
    case safe, suspicious, malicious, unknown
}

public enum CharlesError: Error, Equatable {
    case offline
    case rateLimited(retryAfter: Int?)
    case server(status: Int)
    case badResponse
    case integrity
    case invalidInput
    case noSnapshot
    case notConfigured
}
