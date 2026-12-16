import CharlesCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                if model.hasStorageIssue {
                    Card(tint: Palette.danger) {
                        Label("Configuration incomplète : Charles ne peut pas partager sa liste avec Safari. Réinstallez l'app ou contactez le support.",
                              systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Palette.danger)
                    }
                    .accessibilityElement(children: .combine)
                }
                SealHeader(state: model.extensionState, blocked: model.blockTotal, onActivate: model.openExtensionSettings)
                SummaryCard()
                RecentBlocks()
                InformeSection()
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
            .reducedMotionSafe()
        }
        .background(Palette.background)
        .navigationTitle("Charles")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.reload(); await model.updateNow(userInitiated: true) }
        .task(id: model.extensionState) {
            switch model.extensionState {
            case .enabled: model.charle.say(.welcome, in: .home)
            case .disabled: model.charle.say(.protectionOff, in: .home)
            case .checking: break
            }
        }
    }
}

// MARK: - Le sceau : un seul grand bouclier qui EST le statut

struct Seal: View {
    let state: ExtensionState
    let blocked: Int
    @ScaledMetric(relativeTo: .largeTitle) private var size = 132.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathe = false

    private var active: Bool { state == .enabled }
    private var tint: Color { active ? Palette.safe : Palette.warning }

    var body: some View {
        let d = min(size, 220)
        ZStack {
            Circle().fill(tint.opacity(0.12))
            Circle().strokeBorder(tint.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: active ? [] : [6, 6]))
            Image(systemName: active ? "checkmark.shield.fill" : "shield.lefthalf.filled")
                .font(.system(size: d * 0.5, weight: .semibold))
                .foregroundStyle(tint)
                .symbolEffect(.bounce, options: .nonRepeating, value: state)
                .symbolEffect(.bounce, options: .nonRepeating, value: blocked)  // un blocage = un petit sursaut
        }
        .frame(width: d, height: d)
        .scaleEffect(breathe && active && !reduceMotion ? 1.035 : 1)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { breathe = true }
        }
        .accessibilityHidden(true)  // le titre porte l'information
    }
}

struct SealHeader: View {
    @Environment(AppModel.self) private var model
    let state: ExtensionState
    let blocked: Int
    let onActivate: () -> Void

    /// Humeur de Charle selon le statut de protection (le texte, lui, porte toujours l'information).
    private var charleMood: CharleMood {
        if model.update == .running { return .thinking }
        if model.isCelebratingUpdate { return .celebrating }
        if case .failed(.offline) = model.update { return .sleeping }
        switch state {
        case .enabled: return .happy
        case .disabled: return .alert
        case .checking: return .idle
        }
    }

    var body: some View {
        let active = state == .enabled
        VStack(spacing: 16) {
            Group {
                if model.charle.isHidden {
                    Seal(state: state, blocked: blocked)
                } else {
                    CharleCompanion(mood: charleMood, spot: .home)
                }
            }
            .skeleton(state == .checking)
            VStack(spacing: 8) {
                Text(active ? "Vous êtes protégé" : "Protection à activer")
                    .charlesDisplay(.largeTitle)
                    .multilineTextAlignment(.center)
                Text(active
                     ? "Charles surveille les liens que vous ouvrez dans Safari."
                     : "Une dernière étape : activez Charles dans les réglages de Safari.")
                    .font(.title3)
                    .foregroundStyle(Palette.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .skeleton(state == .checking)
            if state == .disabled {
                Button("Activer la protection", action: onActivate).buttonStyle(.charles())
                    .accessibilityHint("Ouvre les réglages de Safari")
                if !AppModel.shared.canDetectExtension {
                    Button("J'ai déjà activé l'extension", action: AppModel.shared.confirmExtensionEnabled)
                        .buttonStyle(CharlesLinkButtonStyle())
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("statusCard")
    }
}

// MARK: - Résumé en langage simple

struct SummaryCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                line("hand.raised", blockedText)
                    .skeleton(model.blocks == nil)
                line(updateSymbol, updateText)
                Button { Task { await model.updateNow(userInitiated: true) } } label: {
                    Text("Vérifier les mises à jour")
                }
                .buttonStyle(.charles(.secondary, loading: model.update == .running))
                .disabled(model.update == .running)
                .accessibilityIdentifier("updateButton")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        AdaptiveStack(spacing: 12, alignment: .top) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Palette.secondaryText).frame(width: 28).accessibilityHidden(true)
            Text(text).font(.body).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var blockedText: String {
        switch model.blockTotal {
        case 0: String(localized: "Aucun lien dangereux rencontré pour l'instant.")
        case 1: String(localized: "Charles a bloqué 1 lien dangereux.")
        default: String(localized: "Charles a bloqué \(model.blockTotal.formatted()) liens dangereux.")
        }
    }

    private var updateSymbol: String {
        if case .failed = model.update { return "wifi.slash" }
        return "arrow.triangle.2.circlepath"
    }

    private var updateText: String {
        if case .failed(let error) = model.update, error == .offline {
            return String(localized: "Pas de connexion. Vous restez protégé avec la dernière liste.")
        }
        if let info = model.snapshotInfo {
            return String(localized: "Protection vérifiée \((info.checkedAt ?? info.updatedAt).formatted(.relative(presentation: .named))).")
        }
        return String(localized: "La protection n'a pas encore été mise à jour.")
    }
}

// MARK: - Derniers blocages (seulement s'il y en a)

struct RecentBlocks: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let blocks = model.blocks, !blocks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Derniers liens bloqués").font(.headline).accessibilityAddTraits(.isHeader)
                Card {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(blocks.prefix(3)) { BlockRow(event: $0) }
                    }
                }
            }
        }
    }
}

struct BlockRow: View {
    let event: BlockEvent
    var body: some View {
        AdaptiveStack(alignment: .top) {
            VerdictBadge(verdict: event.verdict, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.host).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                Text("\(String(localized: event.verdict.title)) · \(event.date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension BlockEvent {
    static let placeholder = BlockEvent(id: UUID(), date: Date(), host: "exemple-de-site.example", verdict: .malicious)
}

#Preview("Accueil") { NavigationStack { HomeView() }.environment(AppModel.shared) }
#Preview("Accueil XXL sombre") {
    NavigationStack { HomeView() }.environment(AppModel.shared)
        .dynamicTypeSize(.accessibility5).preferredColorScheme(.dark)
}
#Preview("Sceau : états") {
    VStack(spacing: 24) {
        SealHeader(state: .enabled, blocked: 0) {}
        SealHeader(state: .disabled, blocked: 0) {}
        SealHeader(state: .checking, blocked: 0) {}
    }.padding()
}
