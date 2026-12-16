import Foundation

/// Lit la configuration injectée par Config.xcconfig → Info.plist (aucune valeur en dur dans le code).
public struct CharlesConfig: Sendable {
    public let backendURL: URL?
    public let appGroupID: String
    public let extensionBundleID: String

    public init(bundle: Bundle = .main) {
        let info = bundle.infoDictionary ?? [:]
        let raw = (info["CharlesBackendURL"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let url = URL(string: raw)
        // ".invalid" = valeur fictive du dépôt : tant qu'elle n'est pas remplacée, on se considère non configuré.
        self.backendURL = (url?.host?.hasSuffix(".invalid") == false && url?.scheme == "https") ? url : nil
        self.appGroupID = info["CharlesAppGroup"] as? String ?? "group.invalid"
        self.extensionBundleID = info["CharlesExtensionBundleID"] as? String ?? ""
    }

    public var api: APIClient? { backendURL.map { APIClient(baseURL: $0) } }
    public var storage: SharedStorage { SharedStorage(groupID: appGroupID) }
}
