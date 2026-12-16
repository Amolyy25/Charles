import CharlesCore
import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    private let pageCount = 3

    var body: some View {
        VStack(spacing: 0) {
            // Charle accompagne les 3 étapes : il reste en place, seule son humeur change.
            CharleCompanion(mood: charleMood, spot: .onboarding, size: 112)
                .padding(.top, 8)
            TabView(selection: $page) {
                WhyPage().tag(0)
                ActivatePage().tag(1)
                ReadyPage().tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            .accessibilityElement(children: .contain)

            VStack(spacing: 12) {
                Text("Étape \(page + 1) sur \(pageCount)").font(.footnote).foregroundStyle(Palette.secondaryText)
                Button {
                    if page < pageCount - 1 { withCharlesAnimation(reduceMotion: reduceMotion) { page += 1 } } else { finish() }
                } label: { Text(page == pageCount - 1 ? "Commencer" : "Suivant") }
                    .buttonStyle(.charles())
                    .accessibilityIdentifier("onboardingNext")
                if page < pageCount - 1 && model.extensionState != .enabled {
                    Button(page == 0 ? "Passer l'introduction" : "Je le ferai plus tard") { if page == 0 { finish() } else { withCharlesAnimation(reduceMotion: reduceMotion) { page += 1 } } }
                        .buttonStyle(CharlesLinkButtonStyle())
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 12)
        }
        .background(Palette.background)
        .task(id: page) {
            speak(page: page)
            // Détecte l'activation tant qu'on est sur l'étape 2, et à chaque retour des Réglages.
            guard page == 1 else { return }
            while !Task.isCancelled {
                await model.refreshExtensionState()
                if model.extensionState == .enabled { Haptics.success(); model.announce(String(localized: "Extension activée")); break }
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await model.refreshExtensionState() } } }
    }

    private var charleMood: CharleMood {
        if model.extensionState == .enabled && page > 0 { return .celebrating }
        return page == 1 ? .idle : .happy
    }

    private func speak(page: Int) {
        let context: DialogueContext = switch page {
        case 0: .onboardingWhy
        case 1: .onboardingActivate
        default: .onboardingReady
        }
        model.charle.say(context, in: .onboarding)
    }

    private func finish() {
        Haptics.success()
        withCharlesAnimation(reduceMotion: reduceMotion) { model.onboardingDone = true }
    }
}

private struct PageLayout<Content: View>: View {
    let symbol: String
    let title: LocalizedStringKey
    @ViewBuilder var content: Content
    @State private var appeared = false
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Sans Charle (« Cacher Charle »), on garde le pictogramme d'origine.
                if model.charle.isHidden {
                    Image(systemName: symbol).font(.system(size: 64)).foregroundStyle(Palette.accent)
                        .symbolEffect(.bounce, options: .nonRepeating, value: appeared).accessibilityHidden(true)
                        .padding(.top, 24)
                }
                Text(title).charlesDisplay(.largeTitle).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            .padding(.horizontal, 24).padding(.bottom, 56)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .onAppear { appeared = true }
    }
}

struct WhyPage: View {
    var body: some View {
        PageLayout(symbol: "checkmark.shield.fill", title: "Charles vous protège des liens dangereux") {
            Text("Faux site de banque, colis frauduleux, arnaque au faux conseiller… Charles vous prévient avant que vous ouvriez une page dangereuse dans Safari.")
                .font(.title3).multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 12) {
                bullet("iphone", "Tout se passe sur votre iPhone")
                bullet("eye.slash", "Vos recherches ne sont jamais envoyées")
                bullet("hand.tap", "C'est vous qui décidez, toujours")
            }
        }
    }
    private func bullet(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        AdaptiveStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Palette.accent).frame(width: 28).accessibilityHidden(true)
            Text(text)
        }.accessibilityElement(children: .combine)
    }
}

struct ActivatePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageLayout(symbol: "puzzlepiece.extension.fill", title: "Activez l'extension") {
            if model.extensionState == .enabled {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(Palette.safe)
                        .symbolEffect(.bounce, options: .nonRepeating, value: model.extensionState)
                        .transition(.scale.combined(with: .opacity))
                    Text("C'est activé !").charlesDisplay(.title2)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("extensionEnabled")
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    step(1, "gearshape.fill", "Ouvrez les Réglages", "Touchez le bouton « Ouvrir les Réglages » ci-dessous.")
                    step(2, "safari.fill", "Réglages › Safari › Extensions", "Selon votre version d'iOS : Réglages › Apps › Safari › Extensions.")
                    step(3, "switch.2", "Touchez « Charles » et activez-la", "Mettez l'interrupteur sur activé.")
                    step(4, "globe", "Autoriser sur tous les sites", "Choisissez « Autoriser » pour que Charles vérifie tous vos liens.")
                }
                Button { model.openExtensionSettings() } label: { Label("Ouvrir les Réglages", systemImage: "arrow.up.forward.app") }
                    .buttonStyle(.charles(.secondary))
                    .accessibilityIdentifier("openSettings")
                if !model.canDetectExtension {
                    Button("J'ai activé l'extension") { model.confirmExtensionEnabled() }
                        .buttonStyle(.charles())
                        .accessibilityHint("Confirme que vous avez activé Charles dans les réglages de Safari")
                        .accessibilityIdentifier("confirmEnabled")
                }
            }
        }
        .animation(.charles, value: model.extensionState)
        .reducedMotionSafe()
    }

    private func step(_ n: Int, _ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        AdaptiveStack(spacing: 14, alignment: .top) {
            ZStack {
                Circle().fill(Palette.secondaryText).frame(width: 36, height: 36)
                Text("\(n)").font(.headline).foregroundStyle(Palette.background)
            }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: symbol).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(Palette.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Étape \(n)"))
        .accessibilityValue(Text(title))
        .accessibilityHint(Text(detail))
    }
}

struct ReadyPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        PageLayout(symbol: "sparkles", title: "C'est prêt !") {
            Text(model.extensionState == .enabled
                 ? "Charles veille sur vos liens dans Safari."
                 : "Vous pourrez activer l'extension plus tard depuis l'écran d'accueil.")
                .font(.title3).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                if model.update == .running { ProgressView() }
                Text(model.snapshotInfo != nil ? "Liste de protection installée ✓"
                     : (model.update == .running ? "Téléchargement de la protection…" : "La protection se téléchargera à l'ouverture."))
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
            }.accessibilityElement(children: .combine)
        }
    }
}

#Preview("Onboarding") { OnboardingView().environment(AppModel.shared) }
#Preview("Onboarding XXL sombre") { OnboardingView().environment(AppModel.shared).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
