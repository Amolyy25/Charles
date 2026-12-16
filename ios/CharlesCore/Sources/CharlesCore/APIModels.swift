import Foundation

public struct SnapshotMeta: Codable, Equatable, Sendable {
    public let version: UInt32
    public let nDomains: Int
    public let nUrls: Int
    public let sizeBytes: Int
    public let sha256: String
}

public struct CheckResponse: Codable, Equatable, Sendable {
    public enum ServerVerdict: String, Codable, Sendable { case malicious, suspicious, unknown }
    public let verdict: ServerVerdict
    public let score: Int

    public var asVerdict: Verdict {
        switch verdict {
        case .malicious: .malicious
        case .suspicious: .suspicious
        case .unknown: .unknown
        }
    }
}

struct CheckRequest: Encodable { let domainHash: String; let urlHash: String }
struct ReportRequest: Encodable { let urlHash: String; let comment: String? }
