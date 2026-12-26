import CharlesCore
import SwiftUI
import UIKit

/// Deux écrans : se présenter, puis faire activer l'extension. Un seul bouton principal à la fois.
struct OnboardingView: View {
    enum Step: Int, CaseIterable { case welcome, activate }

    /// Ce qui relance l'attente de l'activation : l'étape, l'état de l'extension, et le retour des Réglages.
    private struct Watch: Equatable { let step: Step; let enabled: Bool; let isActive: Bool }

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var step = Step.welcome

    /// L'extension est active et on est à l'étape qui le demande : il n'y a plus qu'à fêter ça.
    private var activated: Bool { step == .activate && model.extensionState == .enabled }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 24) {
                        // Charle reste en place d'un écran à l'autre : seule son humeur change.
                        CharleCompanion(mood: activated ? .celebrating : step == .welcome ? .happy : .idle,
                                        spot: .onboarding, size: typeSize.isAccessibilitySize ? 112 : 160)
                            .id("top")
                        ZStack(alignment: .top) {
                            switch step {
                            case .welcome: WelcomeStep().transition(slide)
                            case .activate: ActivateStep(activated: activated).transition(slide)
                            }
                        }
                    }
                    .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 24)
                    .frame(maxWidth: 560).frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: step) { scroll.scrollTo("top", anchor: .top) }
            }
            controls
        }
        .animation(reduceMotion ? .easeOut(duration: 0.16) : .spring(duration: 0.5, bounce: 0.15), value: step)
        .animation(reduceMotion ? .easeOut(duration: 0.16) : .charles, value: activated)
        .charlesBackground()
        .onAppear { model.charle.say(.onboardingWhy, in: .onboarding) }
        .task(id: Watch(step: step, enabled: activated, isActive: scenePhase == .active)) { await watchActivation() }
    }

    private var slide: AnyTransition {
        reduceMotion ? .opacity
            : .asymmetric(insertion: .offset(x: 60).combined(with: .opacity), removal: .offset(x: -60).combined(with: .opacity))
    }

    private var controls: some View {
        VStack(spacing: 12) {
            StepPills(current: step.rawValue, count: Step.allCases.count).padding(.bottom, 4)
            Button(action: primaryAction) {
                Text(step == .welcome ? "C'est parti" : activated ? "Commencer" : "Ouvrir les Réglages")
                    .contentTransition(.opacity)
            }
            .buttonStyle(.charles())
            .accessibilityIdentifier("onboardingPrimary")
            // Sa place reste réservée quand « Plus tard » est absent : le bouton principal ne bouge pas.
            // Sauf en très grand texte, où chaque ligne compte pour lire le contenu.
            if step == .activate && !activated {
                Button("Plus tard", action: finish).buttonStyle(CharlesLinkButtonStyle()).transition(.opacity)
            } else if !typeSize.isAccessibilitySize {
                Color.clear.frame(height: 44)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    private func primaryAction() {
        switch step {
        case .welcome:
            model.charle.dismiss()  // la salutation ne déborde pas sur l'écran suivant
            step = .activate
            AccessibilityNotification.ScreenChanged().post()
        case .activate where activated: finish()
        case .activate: model.openExtensionSettings()
        }
    }

    /// Guette l'activation, puis laisse le temps de la fêter avant d'ouvrir l'accueil.
    private func watchActivation() async {
        guard step == .activate, scenePhase == .active else { return }
        if activated {
            // Avec VoiceOver, l'écran ne change jamais sans qu'on le demande : « Commencer » suffit.
            guard !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(2.6))
            if !Task.isCancelled { finish() }
            return
        }
        while !Task.isCancelled {
            await model.refreshExtensionState()
            try? await Task.sleep(for: .seconds(1.5))
        }
    }

    private func finish() {
        withCharlesAnimation(reduceMotion: reduceMotion) { model.onboardingDone = true }
    }
}

private struct StepLayout<Content: View>: View {
    let symbol: String
    let title: LocalizedStringKey
    @ViewBuilder var content: Content
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 20) {
            // Sans Charle (« Cacher Charle »), un pictogramme prend sa place.
            if model.charle.isHidden {
                Image(systemName: symbol).font(.system(size: 64)).foregroundStyle(Palette.accent).accessibilityHidden(true)
            }
            Text(title).charlesDisplay(.largeTitle).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity)
    }
}

private struct WelcomeStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        StepLayout(symbol: "checkmark.shield.fill", title: "Je repère les liens piégés") {
            Text("Je te préviens avant le piège.\nTa navigation reste privée.")
                .font(.title3).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            // Déjà éclos (introduction revue depuis les Réglages) : plus rien à annoncer.
            if !model.charle.isHidden, model.nest.nest.stage != .hatched { eggTeaser.staggered(1, delay: 0.3) }
        }
    }

    private var eggTeaser: some View {
        Card {
            AdaptiveStack(spacing: 14) {
                NestlingView(stage: model.nest.nest.stage, size: 88) { model.charle.say(.egg, in: .onboarding) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Et voici mon œuf").font(.headline)
                    Text("Parle de moi à 3 proches et mon petit sortira.")
                        .font(.subheadline).foregroundStyle(Palette.secondaryText)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct ActivateStep: View {
    @Environment(AppModel.self) private var model
    let activated: Bool

    var body: some View {
        if activated {
            StepLayout(symbol: "checkmark.shield.fill", title: "C'est activé !") {
                StatusMark(kind: .success, size: 96, delay: 0.15).padding(.top, 24)
            }
            .transition(.opacity)
        } else {
            StepLayout(symbol: "puzzlepiece.extension.fill", title: "Active-moi dans Safari") {
                VStack(alignment: .leading, spacing: 16) {
                    // Dès iOS 26.2, le bouton ouvre directement les extensions. Avant, il faut donner le chemin.
                    if model.canDetectExtension {
                        instruction(1, "Active « Charles »")
                        instruction(2, "Autorise tous les sites")
                    } else {
                        instruction(1, "Va dans Safari › Extensions", "Ou Apps › Safari › Extensions.")
                        instruction(2, "Active « Charles »")
                        instruction(3, "Autorise tous les sites")
                    }
                }
                if !model.canDetectExtension {
                    Button("C'est fait !") { model.confirmExtensionEnabled() }
                        .buttonStyle(.charles(.secondary))
                        .accessibilityHint("Confirme que tu as activé Charles dans les réglages de Safari")
                        .accessibilityIdentifier("confirmEnabled")
                }
            }
            .transition(.opacity)
        }
    }

    private func instruction(_ n: Int, _ title: LocalizedStringKey, _ detail: LocalizedStringKey? = nil) -> some View {
        AdaptiveStack(spacing: 14, alignment: detail == nil ? .center : .top) {
            ZStack {
                Circle().fill(Palette.secondaryText).frame(width: 36, height: 36)
                Text("\(n)").font(.headline).foregroundStyle(Palette.background)
            }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(Palette.secondaryText) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Étape \(n)"))
        .accessibilityValue(Text(title))
        .accessibilityHint(detail.map { Text($0) } ?? Text(verbatim: ""))
        .staggered(n, delay: 0.1)
    }
}

#Preview("Onboarding") { OnboardingView().environment(AppModel.shared) }
#Preview("Onboarding XXL sombre") { OnboardingView().environment(AppModel.shared).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
