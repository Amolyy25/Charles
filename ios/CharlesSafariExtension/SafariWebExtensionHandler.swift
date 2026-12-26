import CharlesCore
import SafariServices

/// Pont natif de l'extension, appelé par background.js et blocked.js.
/// - "lookup"  : liste locale seulement, instantané, rien ne sort de l'iPhone (appelé à chaque navigation).
/// - "confirm" : confirmation serveur d'un lien listé (seuls les hashs partent).
/// - "analyze" : analyse approfondie, uniquement sur demande explicite (adresse envoyée, non conservée).
/// - "report"  : signalement (hash uniquement).
/// - "reportForReview" : signalement depuis un site où Charle accompagne la personne, pour un humain
///   (adresse + capture JPEG si elle l'a acceptée), ou pour dire que le site est sûr (claim "safe").
/// Aucun historique n'est conservé : seule une alerte confirmée (hôte + verdict) est journalisée localement.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let message = item?.userInfo?[SFExtensionMessageKey] as? [String: Any] ?? [:]

        // Le contexte n'est pas Sendable mais n'est utilisé qu'une fois, à la fin.
        nonisolated(unsafe) let ctx = context
        Task {
            let reply = await Self.handle(message)
            let response = NSExtensionItem()
            response.userInfo = [SFExtensionMessageKey: reply]
            ctx.completeRequest(returningItems: [response])
        }
    }

    private static func handle(_ message: [String: Any]) async -> [String: Any] {
        let config = CharlesConfig()
        let storage = config.storage
        touchHeartbeat(storage)

        let api = config.api
        let checker = LinkChecker(store: SnapshotStore(storage: storage, api: api), api: api)
        let url = message["url"] as? String ?? ""

        switch message["type"] as? String {
        case "lookup":
            guard let link = checker.listedForNavigation(url) else { return ["listed": false] }
            return ["listed": true, "host": link.host]
        case "confirm":
            guard let link = checker.listedForNavigation(url) else { return ["verdict": "safe"] }
            guard let result = await checker.confirm(link) else { return ["verdict": "safe", "host": link.host] }
            BlockLog(storage: storage).record(host: result.link.host, verdict: result.verdict)
            return ["verdict": result.verdict.rawValue, "host": result.link.host,
                    "confirmed": result.source == .server]
        case "analyze":
            do {
                return encode(try await checker.analyze(url))
            } catch {
                return ["error": (error as? CharlesError).map(describe) ?? "unavailable"]
            }
        case "report":
            // Opt-in explicite depuis la page d'avertissement : on n'envoie que le hash.
            guard let api, let link = try? checker.link(for: url) else { return ["ok": false] }
            do {
                try await api.report(url: link.urlHash, comment: nil)
                GemLedger(storage: storage).update { $0.addReport(ofSite: link.domainHash) }
                return ["ok": true]
            } catch { return ["ok": false] }
        case "reportForReview":
            guard let api, url.hasPrefix("http://") || url.hasPrefix("https://") else { return ["ok": false] }
            // La capture arrive en data URL JPEG ; tout autre format est ignoré (envoi de l'adresse seule).
            let image = (message["screenshot"] as? String).flatMap { dataURL -> Data? in
                guard dataURL.hasPrefix("data:image/jpeg;base64,") else { return nil }
                return Data(base64Encoded: String(dataURL.dropFirst("data:image/jpeg;base64,".count)))
            }.flatMap { $0.count <= 300 * 1024 ? $0 : nil }  // limite du serveur : au-delà, l'adresse part seule
            let siteIsSafe = message["claim"] as? String == "safe"
            do {
                try await api.reportForReview(url: url, screenshotJPEG: image, siteIsSafe: siteIsSafe)
                if !siteIsSafe, let link = try? checker.link(for: url) {
                    GemLedger(storage: storage).update { $0.addReport(ofSite: link.domainHash) }
                }
                return ["ok": true, "screenshot": image != nil]
            } catch { return ["ok": false] }
        default:
            return ["listed": false, "verdict": "safe"]
        }
    }

    /// Preuve que l'extension est activée (utilisée par l'app avant iOS 26.2).
    /// Écrite au plus une fois par heure (et au changement de jour) : inutile de toucher aux fichiers partagés à chaque page.
    private static func touchHeartbeat(_ storage: SharedStorage) {
        let settings = CharlesSettings(storage: storage), now = Date()
        if let last = settings.extensionHeartbeat, now.timeIntervalSince(last) < 3600,
           Calendar.current.isDate(last, inSameDayAs: now) { return }
        settings.extensionHeartbeat = now
        GemLedger(storage: storage).update(at: now) { $0.markProtected(on: now) }
    }

    private static func encode(_ analysis: LinkAnalysis) -> [String: Any] {
        [
            "score": analysis.score,
            "verdict": analysis.verdict.rawValue,
            "host": analysis.host,
            "partial": analysis.partial,
            "signals": analysis.signals.map {
                ["severity": $0.severity.rawValue, "title": $0.title, "detail": $0.detail]
            },
        ]
    }

    private static func describe(_ error: CharlesError) -> String {
        switch error {
        case .offline: "offline"
        case .timeout: "timeout"
        case .rateLimited: "rateLimited"
        case .invalidInput: "invalid"
        default: "unavailable"
        }
    }
}
