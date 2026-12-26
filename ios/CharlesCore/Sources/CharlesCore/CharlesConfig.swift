import Foundation

/// Lit la configuration injectée par Config.xcconfig → Info.plist (aucune valeur en dur dans le code).
public struct CharlesConfig: Sendable {
    public let backendURL: URL?
    /// Lien glissé dans le message envoyé à un proche ; nil tant que l'app n'a pas de page publique.
    public let shareURL: URL?
    public let appGroupID: String
    public let extensionBundleID: String

    public init(bundle: Bundle = .main) {
        let info = bundle.infoDictionary ?? [:]
        // ".invalid" = valeur fictive du dépôt : tant qu'elle n'est pas remplacée, on se considère non configuré.
        func url(_ key: String) -> URL? {
            let raw = (info[key] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let url = URL(string: raw), url.scheme == "https", url.host?.hasSuffix(".invalid") == false else { return nil }
            return url
        }
        self.backendURL = url("CharlesBackendURL")
        self.shareURL = url("CharlesShareURL")
        self.appGroupID = info["CharlesAppGroup"] as? String ?? "group.invalid"
        self.extensionBundleID = info["CharlesExtensionBundleID"] as? String ?? ""
    }

    public var api: APIClient? { backendURL.map { APIClient(baseURL: $0) } }
    public var storage: SharedStorage { SharedStorage(groupID: appGroupID) }
}
