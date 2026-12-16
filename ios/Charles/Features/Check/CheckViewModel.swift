import CharlesCore
import Observation
import SwiftUI
import UIKit

@MainActor @Observable
final class CheckViewModel {
    enum Phase: Equatable {
        case idle
        case done(host: String, verdict: Verdict, source: Source)
        case error(CharlesError)
    }
    enum Source { case local, server }

    var input = ""
    private(set) var phase: Phase = .idle
    private(set) var link: CheckedLink?
    private(set) var isAskingServer = false
    private(set) var isReporting = false
    private(set) var hasReported = false
    /// Courte pause « je réfléchis » de Charle à chaque vérification (le résultat, lui, s'affiche tout de suite).
    private var thinkingBeat = false
    private var beatTask: Task<Void, Never>?

    var charleMood: CharleMood {
        if isAskingServer || thinkingBeat { return .thinking }
        switch phase {
        case .idle: return .idle
        case .error: return .sad
        case .done(_, let verdict, _):
            switch verdict {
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

    var canCheck: Bool { !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func paste() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            model.showToast(String(localized: "Rien à coller : copiez d'abord un lien."), kind: .info)
            return
        }
        input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        Haptics.tap()
        check()
    }

    /// Vérification 100 % locale, instantanée.
    func check() {
        hasReported = false
        startThinkingBeat()
        do {
            let result = try model.checker.lookupLocally(input)
            link = result
            let verdict: Verdict = result.listedLocally ? .malicious : .unknown
            phase = .done(host: result.host, verdict: verdict, source: .local)
            Haptics.forVerdict(verdict)
            speak(verdict)
            model.announce(String(localized: "Vérification terminée : \(String(localized: verdict.title)). \(String(localized: verdict.explanation))"))
        } catch let error as CharlesError {
            link = nil
            phase = .error(error)
            model.charle.say(.error, in: .check)
            Haptics.error()
            model.announce(error.humanMessage)
        } catch {}
    }

    /// Demande explicite : seuls des hashs partent vers le serveur.
    func askServer() async {
        guard let link, !isAskingServer else { return }
        isAskingServer = true
        defer { isAskingServer = false }
        do {
            let verdict = try await model.checker.askServer(link)
            phase = .done(host: link.host, verdict: verdict, source: .server)
            Haptics.forVerdict(verdict)
            speak(verdict)
            model.announce(String(localized: "Réponse du serveur : \(String(localized: verdict.title))."))
        } catch let error as CharlesError {
            Haptics.error()
            model.showToast(error.humanMessage, kind: .error)
        } catch {}
    }

    func report() async {
        guard let link, !isReporting else { return }
        isReporting = true
        defer { isReporting = false }
        hasReported = await model.report(link)
    }

    func clear() { input = ""; phase = .idle; link = nil; hasReported = false }
}
