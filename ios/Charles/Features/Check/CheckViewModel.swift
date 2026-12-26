import CharlesCore
import Observation
import SwiftUI
import UIKit

@MainActor @Observable
final class CheckViewModel {
    /// Résultat affiché : analyse complète du serveur, ou liste locale seule si l'analyse n'a pas pu se faire.
    struct Outcome: Equatable {
        let host: String
        let verdict: Verdict
        let analysis: LinkAnalysis?
        /// Raison pour laquelle l'analyse complète manque (hors ligne, serveur indisponible…).
        let analysisFailure: String?
    }

    enum Phase: Equatable {
        case idle
        case analyzing(host: String)
        case done(Outcome)
        case error(CharlesError)
    }

    var input = ""
    private(set) var phase: Phase = .idle
    private(set) var link: CheckedLink?
    private(set) var isReporting = false
    /// Lien déjà connu comme dangereux : l'alerte est affichée tout de suite, l'analyse complète arrive ensuite.
    private(set) var isRefining = false
    /// Premiers indices reçus pendant l'analyse. Jamais un verdict : la page n'a pas encore été ouverte.
    private(set) var firstClues: [LinkAnalysis.Signal] = []
    private(set) var hasReported = false
    /// Courte pause « je réfléchis » de Charle à chaque vérification.
    private var thinkingBeat = false
    private var beatTask: Task<Void, Never>?
    private var analysisTask: Task<Void, Never>?
    private var progressTask: Task<Void, Never>?
    private var cluesTask: Task<Void, Never>?
    /// Barre d'analyse 0…1 : départ rapide (30 %), puis suit l'analyse réelle sans dépasser 85 %,
    /// et les 15 derniers % filent dès que le rapport arrive.
    private(set) var progress: Double = 0
    /// Le lien tel qu'il a été vérifié (le champ peut avoir changé depuis).
    private var submitted = ""

    var isAnalyzing: Bool { if case .analyzing = phase { true } else { false } }

    var charleMood: CharleMood {
        if thinkingBeat { return .thinking }
        switch phase {
        case .idle: return .idle
        case .analyzing: return .thinking
        case .error: return .sad
        case .done(let outcome):
            switch outcome.verdict {
            case .safe: return .happy
            case .suspicious: return .alert
            case .malicious: return .protecting
            case .unknown: return .idle
            }
        }
    }

    private func startThinkingBeat() {
        thinkingBeat = true
        beatTask?.cancel()
        beatTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { self?.thinkingBeat = false }
        }
    }

    private func speak(_ verdict: Verdict) {
        let context: DialogueContext = switch verdict {
        case .safe: .safe
        case .unknown: .unknown
        case .suspicious: .suspicious
        case .malicious: .blocked
        }
        model.charle.say(context, in: .check)
    }

    private let model: AppModel
    init(model: AppModel) { self.model = model }

    var canCheck: Bool { !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isAnalyzing }

    func paste() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            model.showToast(String(localized: "Copie d'abord un lien."), kind: .info)
            return
        }
        input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        Haptics.tap()
        check()
    }

    /// Liste locale (instantané), puis analyse complète par le serveur Charles.
    func check() {
        hasReported = false
        analysisTask?.cancel()
        startThinkingBeat()
        submitted = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let local: CheckedLink
        do {
            local = try model.checker.link(for: submitted)
        } catch let error as CharlesError {
            fail(error)
            return
        } catch { return }
        link = local
        start(local)
    }

    func retryAnalysis() {
        guard let link else { return }
        start(link)
    }

    private func start(_ local: CheckedLink) {
        analysisTask?.cancel()
        cluesTask?.cancel()
        firstClues = []
        if local.listedLocally {
            // Danger connu : on prévient IMMÉDIATEMENT, sans attendre le serveur ; le rapport se complète ensuite.
            stopProgress()
            isRefining = true
            finish(Outcome(host: local.host, verdict: .malicious, analysis: nil, analysisFailure: nil), announce: true)
        } else {
            isRefining = false
            phase = .analyzing(host: local.host)
            model.announce(String(localized: "Analyse du site en cours"))
            startProgress()
            cluesTask = Task { [submitted] in await loadFirstClues(submitted) }
        }
        analysisTask = Task { [submitted] in await analyze(submitted, local: local) }
    }

    private func loadFirstClues(_ submitted: String) async {
        guard let preview = await model.checker.preview(submitted), !Task.isCancelled, isAnalyzing,
              !preview.signals.isEmpty else { return }
        withAnimation(.charles) { firstClues = preview.signals }
        model.announce(String(localized: "Premiers indices : \(preview.signals.map(\.title).joined(separator: ", "))"))
    }

    private func analyze(_ submitted: String, local: CheckedLink) async {
        let outcome: Outcome
        do {
            let analysis = try await analyzeWithRetry(submitted)
            // La liste locale reste prioritaire : un lien listé n'est jamais présenté comme fiable.
            let verdict: Verdict = local.listedLocally ? .malicious : analysis.asVerdict
            outcome = Outcome(host: local.host, verdict: verdict, analysis: analysis, analysisFailure: nil)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            if error as? CharlesError == .invalidInput { stopProgress(); fail(.invalidInput); return }
            // Sans analyse, on ne conclut JAMAIS « fiable » : inconnu, ou dangereux si la liste locale le dit.
            outcome = Outcome(host: local.host, verdict: local.listedLocally ? .malicious : .unknown, analysis: nil,
                              analysisFailure: Self.failureMessage(error as? CharlesError))
        }
        guard !Task.isCancelled else { return }
        if local.listedLocally {
            // L'alerte est déjà à l'écran : on complète le rapport en silence (et on garde l'alerte si l'analyse échoue).
            isRefining = false
            if outcome.analysis != nil { phase = .done(outcome) }
            return
        }
        await completeProgress()
        guard !Task.isCancelled else { return }
        finish(outcome, announce: true)
    }

    /// Une coupure passagère ne doit pas laisser l'utilisateur sans réponse : un 2e essai silencieux.
    private func analyzeWithRetry(_ submitted: String) async throws -> LinkAnalysis {
        do {
            return try await model.checker.analyze(submitted)
        } catch let error as CharlesError where error == .offline || error == .badResponse || error.isTransientServerError {
            try await Task.sleep(for: .seconds(1))
            return try await model.checker.analyze(submitted)
        }
    }

    // MARK: Barre de progression

    private func startProgress() {
        progressTask?.cancel()
        progress = 0
        withAnimation(.easeOut(duration: 0.6)) { progress = 0.3 }
        progressTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            // Ensuite : on se rapproche de 85 % sans jamais l'atteindre (~10 s pour une analyse type).
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                guard let self, !Task.isCancelled else { return }
                withAnimation(.linear(duration: 0.12)) { self.progress += (0.85 - self.progress) * 0.025 }
            }
        }
    }

    private func completeProgress() async {
        progressTask?.cancel()
        withAnimation(.easeIn(duration: 0.35)) { progress = 1 }
        try? await Task.sleep(for: .milliseconds(450))
    }

    private func stopProgress() { progressTask?.cancel(); progress = 0 }

    private func finish(_ outcome: Outcome, announce: Bool) {
        phase = .done(outcome)
        if let link, outcome.analysis != nil || link.listedLocally { model.didCheck(link) }
        guard announce else { return }
        Haptics.forVerdict(outcome.verdict)
        speak(outcome.verdict)
        let title = String(localized: outcome.verdict.title)
        if let score = outcome.analysis?.score {
            model.announce(String(localized: "Analyse terminée : \(title). Indice de confiance \(score) sur 100."))
        } else {
            model.announce(String(localized: "Vérification terminée : \(title). \(String(localized: outcome.verdict.explanation))"))
        }
    }

    private func fail(_ error: CharlesError) {
        stopProgress()
        link = nil
        phase = .error(error)
        model.charle.say(.error, in: .check)
        Haptics.error()
        model.announce(error.humanMessage)
    }

    static func failureMessage(_ error: CharlesError?) -> String {
        switch error {
        case .offline: String(localized: "Pas de réseau : je n'ai pu regarder que ma liste.")
        case .timeout: String(localized: "Ce site met trop de temps à se laisser examiner. On réessaie ?")
        case .rateLimited: String(localized: "Ouf ! Laisse-moi souffler quelques minutes.")
        case .notConfigured: String(localized: "Je ne peux pas analyser en ligne dans cette version.")
        default: String(localized: "Mon analyse n'a pas abouti. On réessaie ?")
        }
    }

    func report() async {
        guard let link, !isReporting else { return }
        isReporting = true
        defer { isReporting = false }
        hasReported = await model.report(link)
    }

    func clear() { analysisTask?.cancel(); cluesTask?.cancel(); firstClues = []; stopProgress(); isRefining = false; input = ""; phase = .idle; link = nil; hasReported = false }
}
