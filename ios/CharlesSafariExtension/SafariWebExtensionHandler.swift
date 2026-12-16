import CharlesCore
import SafariServices

/// Pont natif de l'extension : reçoit {type:"check"|"report"} du background.js.
/// Aucun historique n'est conservé : seule une alerte (hôte + verdict) est journalisée localement.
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
        // Preuve que l'extension est activée (utilisée par l'app avant iOS 26.2).
        CharlesSettings(storage: storage).extensionHeartbeat = Date()

        let api = config.api
        let checker = LinkChecker(store: SnapshotStore(storage: storage, api: api), api: api)
        let url = message["url"] as? String ?? ""

        switch message["type"] as? String {
        case "check":
            guard let result = await checker.verdictForNavigation(url) else { return ["verdict": "safe"] }
            BlockLog(storage: storage).record(host: result.link.host, verdict: result.verdict)
            return ["verdict": result.verdict.rawValue, "host": result.link.host,
                    "confirmed": result.source == .server]
        case "report":
            // Opt-in explicite depuis la page d'avertissement : on n'envoie que le hash.
            guard let api, let link = try? checker.lookupLocallyOrHash(url) else { return ["ok": false] }
            do {
                try await api.report(url: link, comment: nil)
                return ["ok": true]
            } catch { return ["ok": false] }
        default:
            return ["verdict": "safe"]
        }
    }
}

private extension LinkChecker {
    func lookupLocallyOrHash(_ input: String) throws -> Hash8 {
        Normalizer.hash8(of: try Normalizer.normalizeURL(input))
    }
}
