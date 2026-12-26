import BackgroundTasks
import CharlesCore
import Observation
import SafariServices
import SwiftUI
import UIKit

enum ExtensionState: Equatable { case checking, enabled, disabled }
enum UpdateState: Equatable { case idle, running, failed(CharlesError) }

/// État global de l'app (MVVM : les vues ne parlent jamais directement au réseau ni aux fichiers).
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    let config: CharlesConfig
    let storage: SharedStorage
    let settings: CharlesSettings
    let blockLog: BlockLog
    let store: SnapshotStore
    let checker: LinkChecker
    let api: APIClient?
    let isUITesting: Bool
    let charle = CharleCoach()
    let gems: GemCabinet
    let nest: NestKeeper

    private(set) var snapshotInfo: SnapshotInfo?
    private(set) var update: UpdateState = .idle
    private(set) var extensionState: ExtensionState = .checking
    private(set) var blockTotal = 0
    /// nil = en cours de lecture (skeleton).
    private(set) var blocks: [BlockEvent]?
    private(set) var toast: Toast?
    /// Vrai ~3,5 s après une mise à jour réussie : Charle fête ça (humeur seulement, le toast porte l'info).
    private(set) var isCelebratingUpdate = false
    var onboardingDone: Bool { didSet { settings.onboardingDone = onboardingDone } }
    var autoUpdate: Bool { didSet { settings.autoUpdate = autoUpdate } }
    var reportsEnabled: Bool { didSet { UserDefaults.standard.set(reportsEnabled, forKey: "reportsEnabled") } }

    /// Identifiants des cours lus (onglet « Cours »).
    var readCourses: Set<String> {
        didSet {
            if !isUITesting { UserDefaults.standard.set(readCourses.sorted(), forKey: "readCourses") }
            syncGems()
            gems.celebrate(after: .seconds(1.2))
        }
    }

    /// Liens déjà comptés pour les gemmes depuis l'ouverture de l'app. En mémoire seulement : aucune trace des liens vérifiés.
    private var countedChecks: Set<Hash8> = []

    private var toastTask: Task<Void, Never>?
    private var celebrateTask: Task<Void, Never>?
    private let bgTaskID: String

    init() {
        let args = ProcessInfo.processInfo.arguments
        isUITesting = args.contains("-uiTesting")
        config = CharlesConfig()
        bgTaskID = Bundle.main.infoDictionary?["CharlesBGTaskID"] as? String ?? "invalid.refresh"
        api = isUITesting ? nil : config.api
        storage = isUITesting
            ? SharedStorage(groupID: config.appGroupID, overrideDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("charles-ui-\(UUID().uuidString)"))
            : config.storage
        settings = CharlesSettings(storage: storage)
        blockLog = BlockLog(storage: storage)
        gems = GemCabinet(ledger: GemLedger(storage: storage))
        nest = NestKeeper(ledger: NestLedger(storage: storage), shareURL: config.shareURL, isSimulated: isUITesting)
        store = SnapshotStore(storage: storage, api: api)
        checker = LinkChecker(store: store, api: api)
        onboardingDone = args.contains("-resetOnboarding") ? false : (isUITesting ? args.contains("-onboardingDone") : settings.onboardingDone)
        autoUpdate = settings.autoUpdate
        reportsEnabled = UserDefaults.standard.object(forKey: "reportsEnabled") as? Bool ?? true
        readCourses = isUITesting ? [] : Set(UserDefaults.standard.stringArray(forKey: "readCourses") ?? [])
        if isUITesting { seedUITestData() }
        snapshotInfo = store.info
    }

    // MARK: Données locales

    func reload() async {
        snapshotInfo = store.info
        let log = blockLog
        let (total, events) = await Task.detached { (log.total, log.events) }.value
        blockTotal = total
        blocks = events
        await refreshExtensionState()
        nest.reload()
        syncGems()
        if onboardingDone { gems.celebrate(after: .seconds(0.8)) }
    }

    func clearBlocks() {
        blockLog.clear()
        blockTotal = 0
        blocks = []
        Haptics.success()
        showToast(String(localized: "Et voilà, tout propre !"), kind: .success)
    }

    // MARK: Mise à jour du snapshot

    var isBackendConfigured: Bool { api != nil }
    /// App Group introuvable : la protection ne peut pas fonctionner (voir README, signature).
    var hasStorageIssue: Bool { !storage.isShared }

    func updateNow(userInitiated: Bool) async {
        guard update != .running else { return }
        guard isBackendConfigured else {
            if userInitiated { Haptics.warning(); showToast(CharlesError.notConfigured.humanMessage, kind: .error) }
            return
        }
        let hadSnapshot = snapshotInfo != nil
        update = .running
        if userInitiated { announce(String(localized: "Mise à jour en cours")) }
        do {
            let outcome = try await store.update()
            snapshotInfo = store.info
            update = .idle
            switch outcome {
            case .updated:
                Haptics.success()
                // Demandée : le bouton et Charle le montrent déjà. Spontanée : seul le toast peut le dire.
                if userInitiated { announce(String(localized: "Protection à jour !")) }
                else { showToast(String(localized: "Protection à jour !"), kind: .success) }
                celebrateUpdate()
            case .alreadyUpToDate:
                if userInitiated {
                    Haptics.success()
                    announce(String(localized: "Protection à jour !"))
                    celebrateUpdate()
                }
            }
        } catch is CancellationError {
            update = .idle
        } catch let error as CharlesError {
            update = .failed(error)
            // Silencieux en arrière-plan ; en direct on prévient, sauf si on a déjà une base (mode hors-ligne).
            if userInitiated || !hadSnapshot {
                Haptics.error()
                showToast(error.humanMessage, kind: .error)
                charle.say(error == .offline ? .offline : .error, in: .home)
            }
        } catch {
            update = .failed(.badResponse)
        }
    }

    private func celebrateUpdate() {
        isCelebratingUpdate = true
        charle.say(.updateDone, in: .home)
        celebrateTask?.cancel()
        celebrateTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            self?.isCelebratingUpdate = false
        }
    }

    /// Au démarrage : met à jour si l'utilisateur l'a autorisé, ou s'il n'y a encore aucune base.
    func updateOnLaunchIfNeeded() async {
        guard !isUITesting, isBackendConfigured else { return }
        if snapshotInfo == nil || autoUpdate { await updateNow(userInitiated: false) }
    }

    // MARK: Extension Safari

    func refreshExtensionState() async {
        if isUITesting {
            setExtensionState(ProcessInfo.processInfo.arguments.contains("-extensionEnabled") ? .enabled : .disabled)
            return
        }
        if #available(iOS 26.2, *), !config.extensionBundleID.isEmpty {
            if let state = try? await SFSafariExtensionManager.stateOfExtension(withIdentifier: config.extensionBundleID) {
                setExtensionState(state.isEnabled ? .enabled : .disabled)
                return
            }
        }
        // Avant iOS 26.2 : pas d'API d'état. L'extension signale sa vie à chaque navigation.
        let recent = settings.extensionHeartbeat.map { Date().timeIntervalSince($0) < 7 * 86_400 } ?? false
        setExtensionState(recent ? .enabled : .disabled)
    }

    /// Détectée ou confirmée à la main, l'activation se fête une seule fois : au passage de « désactivée » à « activée ».
    private func setExtensionState(_ state: ExtensionState) {
        let justEnabled = extensionState == .disabled && state == .enabled
        extensionState = state
        if state == .enabled { gems.record { $0.markProtected(on: Date()) } }
        guard justEnabled else { return }
        Haptics.success()
        announce(String(localized: "Extension activée"))
        charle.say(.extensionEnabled, in: onboardingDone ? .home : .onboarding)
    }

    /// Avant iOS 26.2, aucune API ne donne l'état : on propose une confirmation manuelle.
    var canDetectExtension: Bool {
        if #available(iOS 26.2, *) { return !config.extensionBundleID.isEmpty }
        return false
    }

    func confirmExtensionEnabled() {
        settings.extensionHeartbeat = Date()
        setExtensionState(.enabled)
    }

    func openExtensionSettings() {
        if #available(iOS 26.2, *), !config.extensionBundleID.isEmpty {
            Task {
                do { try await SFSafariSettings.openExtensionsSettings(forIdentifiers: [config.extensionBundleID]) }
                catch { openAppSettings() }
            }
        } else {
            openAppSettings()
        }
    }

    private func openAppSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    // MARK: Gemmes

    private func syncGems() {
        gems.sync(traps: blockLog.distinctTraps, courses: readCourses.count, hatchlings: nest.nest.stage == .hatched ? 1 : 0)
    }

    /// L'œuf éclot et offre sa gemme. Sa fête attend la fin de l'éclosion (voir `NestView`). `false` : pas enregistré.
    func hatchEgg() -> Bool {
        guard nest.hatch() else { return false }
        syncGems()
        return true
    }

    /// Un lien a reçu un vrai verdict. Pas de fête ici : rien ne doit couvrir une alerte. Elle attend le prochain
    /// changement d'onglet (voir `MainTabs`), et `CheckView` retient toutes les autres tant qu'un verdict est affiché.
    func didCheck(_ link: CheckedLink) {
        if countedChecks.insert(link.urlHash).inserted { gems.record { $0.add(.checks) } }
    }

    // MARK: Signalement

    func report(_ link: CheckedLink) async -> Bool {
        guard let api else { showToast(CharlesError.notConfigured.humanMessage, kind: .error); return false }
        do {
            try await api.report(url: link.urlHash, comment: nil)
            Haptics.success()
            announce(String(localized: "Signalé, merci !"))
            gems.record { $0.addReport(ofSite: link.domainHash) }
            gems.celebrate(after: .seconds(1.2))
            return true
        } catch let error as CharlesError {
            Haptics.error()
            showToast(error.humanMessage, kind: .error)
            return false
        } catch { return false }
    }

    // MARK: Toasts & annonces VoiceOver

    func showToast(_ message: String, kind: ToastKind) {
        toastTask?.cancel()
        let t = Toast(message: message, kind: kind)
        toast = t
        announce(message)
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func announce(_ message: String) {
        AccessibilityNotification.Announcement(message).post()
    }

    // MARK: Tâche de fond

    nonisolated func registerBackgroundTask() {
        let id = Bundle.main.infoDictionary?["CharlesBGTaskID"] as? String ?? "invalid.refresh"
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
            nonisolated(unsafe) let task = task
            let work = Task { @MainActor in
                let model = AppModel.shared
                model.scheduleBackgroundRefresh()
                if model.autoUpdate && model.isBackendConfigured { await model.updateNow(userInitiated: false) }
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    func scheduleBackgroundRefresh() {
        guard autoUpdate, isBackendConfigured else { return }
        let request = BGAppRefreshTaskRequest(identifier: bgTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: Tests UI

    private func seedUITestData() {
        let bad = Normalizer.hash8(of: "malicious.example")
        let data = SnapshotFile.build(version: 1_760_000_000, domains: [bad], urls: [])
        try? data.write(to: storage.snapshotURL)
        let info = SnapshotInfo(version: 1_760_000_000, sha256: "test", etag: nil, nDomains: 1, nUrls: 0, updatedAt: Date())
        try? storage.writeJSON(info, to: storage.infoURL)
        // « -wornGem lapis » : collection complète, déjà fêtée, avec cette gemme portée (captures et audits des thèmes).
        if let gem = UserDefaults.standard.string(forKey: "wornGem").flatMap(Gem.init(rawValue:)) {
            gems.record { collection in GemMetric.allCases.forEach { collection.raise($0, to: 100) } }
            gems.record { $0.markCelebrated(Gem.allCases) }
            gems.wear(gem)
        }
        // « -nestFriends 2 » : l'œuf avec déjà 2 proches prévenus ; 4 = éclos (captures).
        let friends = UserDefaults.standard.integer(forKey: "nestFriends")
        if friends > 0 {
            nest.record { nest in
                for i in 0..<min(friends, Nest.goal) { nest.addFriend(phone: "06 00 00 00 0\(i)") }
                if friends > Nest.goal { nest.hatch() }
            }
            syncGems()
            gems.record { $0.markCelebrated([.amber]) }
        }
    }
}

extension CharlesError {
    var humanMessage: String {
        switch self {
        case .offline: String(localized: "Pas de réseau. Ta dernière liste veille toujours.")
        case .timeout: String(localized: "C'est long… Réessaie dans un instant.")
        case .rateLimited: String(localized: "Doucement ! Réessaie dans quelques minutes.")
        case .server: String(localized: "Ça coince de mon côté. Réessaie plus tard.")
        case .badResponse, .integrity: String(localized: "Mise à jour ratée, mais rien n'est cassé.")
        case .invalidInput: String(localized: "Hmm, ça ne ressemble pas à un lien.")
        case .noSnapshot: String(localized: "Il me manque ma liste. Fais d'abord une mise à jour.")
        case .notConfigured: String(localized: "Pas de mise à jour dans cette version.")
        }
    }
}
