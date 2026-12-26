import Foundation

/// Client HTTP du backend. Vérification de liste et signalement : uniquement des hash8 en hexadécimal.
/// Seule l'analyse approfondie (`analyze`) envoie l'adresse en clair : le serveur l'examine sans la conserver.
public struct APIClient: Sendable {
    public let baseURL: URL
    private let session: URLSession

    public init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    public func meta() async throws -> SnapshotMeta {
        let (data, _) = try await send(request("v1/snapshot/meta"))
        return try Self.decode(SnapshotMeta.self, from: data)
    }

    public func check(domain: Hash8, url: Hash8) async throws -> CheckResponse {
        var req = request("v1/check", method: "POST")
        req.httpBody = try JSONEncoder().encode(CheckRequest(domainHash: domain.hex, urlHash: url.hex))
        let (data, _) = try await send(req)
        return try Self.decode(CheckResponse.self, from: data)
    }

    /// Analyse approfondie : le serveur ouvre le lien dans un navigateur isolé (jusqu'à ~30 s).
    public func analyze(url: String) async throws -> LinkAnalysis {
        var req = request("v1/analyze", method: "POST")
        req.timeoutInterval = 50  // > budget serveur (35 s) : le serveur répond toujours avant
        req.httpBody = try JSONEncoder().encode(AnalyzeRequest(url: url))
        let (data, _) = try await send(req)
        return try Self.decode(LinkAnalysis.self, from: data)
    }

    /// Premiers indices, en général en moins d'une seconde, à montrer pendant `analyze`.
    public func preview(url: String) async throws -> LinkPreview {
        var req = request("v1/analyze/preview", method: "POST")
        req.httpBody = try JSONEncoder().encode(AnalyzeRequest(url: url))
        let (data, _) = try await send(req)
        return try Self.decode(LinkPreview.self, from: data)
    }

    public func report(url: Hash8, comment: String?) async throws {
        var req = request("v1/report", method: "POST")
        let trimmed = comment?.trimmingCharacters(in: .whitespacesAndNewlines)
        req.httpBody = try JSONEncoder().encode(ReportRequest(urlHash: url.hex, comment: trimmed?.isEmpty == true ? nil : trimmed))
        _ = try await send(req)
    }

    /// Signalement à revoir par un humain (Safari, mode accompagné) : l'adresse part en clair (le serveur ne garde
    /// ni paramètres ni fragment), la capture JPEG seulement si la personne l'a acceptée.
    /// `siteIsSafe` : la personne affirme que l'alerte est fausse (revue humaine avant toute levée côté serveur).
    public func reportForReview(url: String, screenshotJPEG: Data?, siteIsSafe: Bool = false) async throws {
        var req = request("v1/report/visual", method: "POST")
        req.timeoutInterval = 30  // la capture pèse quelques centaines de Ko
        req.httpBody = try JSONEncoder().encode(VisualReportRequest(
            url: url, screenshot: screenshotJPEG?.base64EncodedString(), claim: siteIsSafe ? "safe" : "dangerous"))
        _ = try await send(req)
    }

    /// Télécharge le snapshot dans un fichier temporaire (jamais en RAM). `nil` si 304.
    public func downloadSnapshot(etag: String?) async throws -> (file: URL, etag: String?)? {
        var req = request("v1/snapshot")
        if let etag { req.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        req.timeoutInterval = 120
        do {
            let (file, response) = try await session.download(for: req)
            let http = response as? HTTPURLResponse
            switch http?.statusCode {
            case 200: return (file, http?.value(forHTTPHeaderField: "ETag"))
            case 304: return nil
            default: throw Self.error(for: http)
            }
        } catch let error as URLError { throw Self.map(error) }
    }

    // MARK: -

    private func request(_ path: String, method: String = "GET") -> URLRequest {
        var req = URLRequest(url: baseURL.appendingPathComponent(path))
        req.httpMethod = method
        req.timeoutInterval = 15
        req.cachePolicy = .reloadIgnoringLocalCacheData
        if method == "POST" { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return req
    }

    private func send(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw CharlesError.badResponse }
            guard (200..<300).contains(http.statusCode) else { throw Self.error(for: http) }
            return (data, http)
        } catch let error as URLError { throw Self.map(error) }
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw CharlesError.badResponse }
    }

    static func error(for http: HTTPURLResponse?) -> CharlesError {
        guard let http else { return .badResponse }
        if http.statusCode == 429 {
            return .rateLimited(retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init))
        }
        return .server(status: http.statusCode)
    }

    /// `.cancelled` remonte tel quel (annulation de tâche) ; seules les vraies pertes réseau donnent `.offline`.
    static func map(_ error: URLError) -> Error {
        switch error.code {
        case .cancelled:
            CancellationError()
        case .timedOut:
            CharlesError.timeout
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
             .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff:
            CharlesError.offline
        default:
            CharlesError.badResponse  // TLS, ATS, réponse invalide…
        }
    }
}
