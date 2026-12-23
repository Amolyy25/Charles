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
            .tabViewStyle(.page(indexDisplayMode: .never))
            .accessibilityElement(children: .contain)

            VStack(spacing: 12) {
                StepPills(current: page, count: pageCount).padding(.bottom, 4)
                Button {
                    if page < pageCount - 1 { withCharlesAnimation(reduceMotion: reduceMotion) { page += 1 } } else { finish() }
                } label: { Text(page == pageCount - 1 ? "Commencer" : "Suivant") }
                    .buttonStyle(.charles())
                    .accessibilityIdentifier("onboardingNext")
                if page < pageCount - 1 && model.extensionState != .enabled {
                    Button(page == 0 ? "Passer" : "Plus tard") { if page == 0 { finish() } else { withCharlesAnimation(reduceMotion: reduceMotion) { page += 1 } } }
                        .buttonStyle(CharlesLinkButtonStyle())
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 12)
        }
        .charlesBackground()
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
        PageLayout(symbol: "checkmark.shield.fill", title: "Je te protège des liens piégés") {
            Text("Fausse banque, faux colis, faux conseiller… Je te préviens dans Safari, avant le piège.")
                .font(.title3).multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 12) {
                bullet("iphone", "Tout se passe sur ton iPhone").staggered(1, delay: 0.2)
                bullet("eye.slash", "Tes recherches ne sont jamais envoyées").staggered(2, delay: 0.2)
                bullet("hand.tap", "C'est toujours toi qui décides").staggered(3, delay: 0.2)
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
        PageLayout(symbol: "puzzlepiece.extension.fill", title: "Active l'extension") {
            if model.extensionState == .enabled {
                VStack(spacing: 16) {
                    StatusMark(kind: .success, size: 96, delay: 0.15).padding(.top, 40)
                    Text("C'est activé !").charlesDisplay(.title2)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("extensionEnabled")
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    step(1, "gearshape.fill", "Ouvre les Réglages")
                    step(2, "safari.fill", "Va dans Safari › Extensions", "Ou Apps › Safari › Extensions.")
                    step(3, "switch.2", "Active « Charles »")
                    step(4, "globe", "Autorise tous les sites")
                }
                Button { model.openExtensionSettings() } label: { Label("Ouvrir les Réglages", systemImage: "arrow.up.forward.app") }
                    .buttonStyle(.charles(.secondary))
                    .accessibilityIdentifier("openSettings")
                if !model.canDetectExtension {
                    Button("C'est fait !") { model.confirmExtensionEnabled() }
                        .buttonStyle(.charles())
                        .accessibilityHint("Confirme que tu as activé Charles dans les réglages de Safari")
                        .accessibilityIdentifier("confirmEnabled")
                }
            }
        }
        .animation(.charles, value: model.extensionState)
        .reducedMotionSafe()
    }

    private func step(_ n: Int, _ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey? = nil) -> some View {
        AdaptiveStack(spacing: 14, alignment: detail == nil ? .center : .top) {
            ZStack {
                Circle().fill(Palette.secondaryText).frame(width: 36, height: 36)
                Text("\(n)").font(.headline).foregroundStyle(Palette.background)
            }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: symbol).font(.headline)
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

struct ReadyPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        PageLayout(symbol: "sparkles", title: "C'est prêt !") {
            if model.extensionState == .enabled {
                StatusMark(kind: .success, size: 96, delay: 0.15).padding(.vertical, 24)
            }
            Text(model.extensionState == .enabled ? "Navigue tranquille, je veille." : "Tu pourras m'activer depuis l'accueil.")
                .font(.title3).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                if model.update == .running { ProgressView() }
                Text(model.snapshotInfo != nil ? "Liste installée ✓"
                     : (model.update == .running ? "Je télécharge ma liste…" : "Ma liste arrivera à l'ouverture."))
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
            }.accessibilityElement(children: .combine)
        }
    }
}

#Preview("Onboarding") { OnboardingView().environment(AppModel.shared) }
#Preview("Onboarding XXL sombre") { OnboardingView().environment(AppModel.shared).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
