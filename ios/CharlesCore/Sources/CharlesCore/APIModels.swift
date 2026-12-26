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
struct VisualReportRequest: Encodable { let url: String; let screenshot: String?; let claim: String }

/// Résultat de l'analyse approfondie (`POST /v1/analyze`).
public struct LinkAnalysis: Codable, Equatable, Sendable {
    public enum ServerVerdict: String, Codable, Sendable { case safe, suspicious, malicious }

    public struct Signal: Codable, Equatable, Sendable, Identifiable {
        public enum Severity: String, Codable, Sendable { case good, info, warning, danger }
        public let id: String
        public let severity: Severity
        public let impact: Int
        public let title: String
        public let detail: String

        public init(id: String, severity: Severity, impact: Int, title: String, detail: String) {
            self.id = id; self.severity = severity; self.impact = impact; self.title = title; self.detail = detail
        }
    }

    /// Indice de confiance 0-100 (100 = fiable).
    public let score: Int
    public let verdict: ServerVerdict
    public let host: String
    public let finalUrl: String?
    /// Une vérification n'a pas abouti (page injoignable…) : le score repose sur moins d'éléments.
    public let partial: Bool
    /// Du plus grave au plus rassurant.
    public let signals: [Signal]

    public init(score: Int, verdict: ServerVerdict, host: String, finalUrl: String?, partial: Bool, signals: [Signal]) {
        self.score = score; self.verdict = verdict; self.host = host; self.finalUrl = finalUrl
        self.partial = partial; self.signals = signals
    }

    public var asVerdict: Verdict {
        switch verdict {
        case .safe: .safe
        case .suspicious: .suspicious
        case .malicious: .malicious
        }
    }
}

/// Premiers indices (`POST /v1/analyze/preview`), sans verdict : la page n'a pas encore été ouverte.
public struct LinkPreview: Codable, Equatable, Sendable {
    public let host: String
    /// Du plus grave au plus rassurant.
    public let signals: [LinkAnalysis.Signal]
}

struct AnalyzeRequest: Encodable { let url: String }
