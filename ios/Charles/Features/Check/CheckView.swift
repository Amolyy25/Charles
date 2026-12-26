import CharlesCore
import SwiftUI

struct CheckView: View {
    @Environment(AppModel.self) private var model
    @State private var vm: CheckViewModel?
    @State private var confirmReport = false
    @FocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let vm = vm ?? CheckViewModel(model: model)
        ScrollView {
            VStack(spacing: 16) {
                CharleCompanion(mood: vm.charleMood, spot: .check, size: 96)
                inputCard(vm)
                resultArea(vm)
            }
            .padding(16)
            .reducedMotionSafe()
        }
        .charlesBackground()
        .navigationTitle("Vérifier un lien")
        .scrollDismissesKeyboard(.interactively)
        .onAppear { if self.vm == nil { self.vm = vm } }
        .holdsGemCelebration(when: vm.phase != .idle)
    }

    private func inputCard(_ vm: CheckViewModel) -> some View {
        @Bindable var vm = vm
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Un doute sur un lien ?").font(.headline)
                TextField("https://…", text: $vm.input, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.search)
                    .focused($focused)
                    .padding(12)
                    .frame(minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Palette.background))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1))
                    .onSubmit { vm.check() }
                    .shake(when: vm.phase == .error(.invalidInput))
                    .accessibilityLabel("Adresse du lien à vérifier")
                    .accessibilityIdentifier("linkField")
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 12) { checkButton(vm); pasteButton(vm) }
                } else {
                    HStack(spacing: 12) { pasteButton(vm); checkButton(vm) }
                }
            }
        }
    }

    private func pasteButton(_ vm: CheckViewModel) -> some View {
        Button { vm.paste() } label: { Label("Coller", systemImage: "doc.on.clipboard") }
            .buttonStyle(.charles(.secondary))
            .accessibilityHint("Colle le lien copié et lance la vérification")
            .accessibilityIdentifier("pasteButton")
    }

    private func checkButton(_ vm: CheckViewModel) -> some View {
        ActionButton(title: "Vérifier", running: "Analyse…", phase: vm.isAnalyzing ? .running : .idle) { focused = false; vm.check() }
            .disabled(!vm.canCheck)
            .accessibilityIdentifier("checkButton")
    }

    @ViewBuilder private func resultArea(_ vm: CheckViewModel) -> some View {
        switch vm.phase {
        case .idle:
            EmptyState(symbol: "link.badge.plus", title: "Colle-le, je m'en occupe",
                       message: "Adresse, certificat, âge, contenu : j'examine tout.")
        case .analyzing(let host):
            VStack(spacing: 16) {
                if !vm.firstClues.isEmpty {  // au-dessus du bouclier : visible sans faire défiler
                    FirstCluesCard(signals: vm.firstClues)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                AnalyzingCard(host: host, progress: vm.progress)
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        case .error(let error):
            ErrorState(message: LocalizedStringKey(error.humanMessage), retryTitle: "Réessayer") { vm.check() }
        case .done(let outcome):
            ResultCard(vm: vm, outcome: outcome, confirmReport: $confirmReport)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }
}

/// Pendant l'analyse serveur : le bouclier démarre vite, suit l'analyse réelle jusqu'à 85 %, puis se referme d'un trait.
struct AnalyzingCard: View {
    let host: String
    let progress: Double

    private var step: LocalizedStringKey {
        switch progress {
        case ..<0.3: "Je lis l'adresse…"
        case ..<0.55: "Je vérifie le cadenas et l'âge du site…"
        case ..<0.84: "J'ouvre la page dans mon bac à sable…"
        case ..<1: "Je rédige mon rapport…"
        default: "C'est prêt !"
        }
    }

    var body: some View {
        Card {
            VStack(spacing: 14) {
                ShieldProgress(value: progress) {
                    NativeCharleAvatar(mood: .thinking).frame(width: 78, height: 78)
                }
                .padding(.vertical, 8)
                VStack(spacing: 4) {
                    Text("J'examine \(host)").font(.headline)
                    Text(step).font(.subheadline).foregroundStyle(Palette.secondaryText)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.25), value: step)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Analyse de \(host) en cours"))
        .accessibilityValue(Text("\(Int(progress * 100)) %"))
        .accessibilityIdentifier("analyzing")
    }
}

/// Ce que l'adresse, l'âge et le cadenas disent déjà, en attendant la page. Volontairement sans verdict ni score.
struct FirstCluesCard: View {
    let signals: [LinkAnalysis.Signal]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Mes premiers indices").font(.headline)
                Text("Attends mon avis final : je regarde encore la page.")
                    .font(.footnote).foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(signals) { SignalRow(signal: $0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("firstClues")
    }
}

/// Barre arrondie avec un reflet qui glisse : l'utilisateur voit que ça travaille.
struct ProgressBar: View {
    let value: Double
    let tint: Color
    var height: CGFloat = 10
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let w = max(height, geo.size.width * min(max(value, 0), 1))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18))
                Capsule().fill(tint.gradient)
                    .frame(width: w)
                    .overlay(alignment: .leading) {
                        if !reduceMotion && value < 1 {
                            // Phase calée sur l'horloge, pas sur la largeur : le reflet glisse régulièrement
                            // même quand la barre grandit toutes les 120 ms.
                            TimelineView(.animation) { ctx in
                                let phase = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
                                LinearGradient(colors: [.clear, .white.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing)
                                    .frame(width: 60)
                                    .offset(x: phase * (w + 60) - 60)
                            }
                        }
                    }
                    .clipShape(Capsule())
            }
        }
        .frame(height: height)
    }
}

/// « Indice de confiance 23 % » : le nombre compte jusqu'au score et la barre se remplit.
struct TrustGauge: View {
    let score: Int
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Indice de confiance").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(shown) %")
                    .font(.system(.largeTitle, design: .rounded).weight(.heavy).monospacedDigit())
                    .foregroundStyle(tint)
                    .contentTransition(.numericText(value: Double(shown)))
            }
            ProgressBar(value: Double(shown) / 100, tint: tint, height: 14)
        }
        .onAppear {
            if reduceMotion { shown = score } else { withAnimation(.spring(duration: 0.9, bounce: 0.15).delay(0.15)) { shown = score } }
        }
        .onChange(of: score) { _, new in withAnimation(.charles) { shown = new } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Indice de confiance")
        .accessibilityValue("\(score) sur 100")
        .accessibilityIdentifier("trustScore")
    }
}

/// Une raison du verdict, illustrée par Charle dans l'humeur qui va avec.
struct SignalRow: View {
    let signal: LinkAnalysis.Signal

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NativeCharleAvatar(mood: signal.severity.mood)
                .environment(\.charleForceStatic, true)
                .frame(width: 40, height: 40)
                .background(Circle().fill(signal.severity.tint.opacity(0.14)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(signal.title).font(.subheadline.weight(.semibold)).foregroundStyle(signal.severity.tint)
                Text(signal.detail).font(.footnote).foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(signal.severity.tint.opacity(0.06)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(String(localized: signal.severity.label)) : \(signal.title). \(signal.detail)"))
    }
}

struct ResultCard: View {
    let vm: CheckViewModel
    let outcome: CheckViewModel.Outcome
    @Binding var confirmReport: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    private var verdict: Verdict { outcome.verdict }

    /// Raisons du serveur, précédées de la liste locale quand c'est elle qui fonde le verdict.
    private var signals: [LinkAnalysis.Signal] {
        guard let analysis = outcome.analysis else { return [] }
        guard verdict == .malicious, analysis.asVerdict != .malicious else { return analysis.signals }
        let local = LinkAnalysis.Signal(id: "local_list", severity: .danger, impact: 0,
                                        title: String(localized: "Dans ma liste de sites dangereux"),
                                        detail: String(localized: "Je le connais déjà, et pas en bien."))
        return [local] + analysis.signals
    }

    var body: some View {
        Card(tint: verdict.tint) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    AdaptiveStack(spacing: 14) {
                        NativeCharleAvatar(mood: verdict.charleMood)
                            .frame(width: 84, height: 84)
                            .background(Circle().fill(verdict.tint.opacity(0.14)))
                            .scaleEffect(revealed || reduceMotion ? 1 : 0.6)
                            .overlay(alignment: .bottomTrailing) {
                                StatusMark(kind: verdict.status, size: 34, delay: 0.25).offset(x: 6, y: 4)
                            }
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verdict.title)
                                .font(.caption.weight(.heavy)).textCase(.uppercase)
                                .foregroundStyle(Palette.onAccent)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Capsule().fill(verdict.tint))
                            Text(verdict.charleHeadline).charlesDisplay(.title2).foregroundStyle(verdict.tint)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(outcome.host).font(.subheadline).foregroundStyle(Palette.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    // Le score affiché est toujours celui du serveur. S'il contredit la liste locale (entrée expirée,
                    // collision de code), on ne montre pas de jauge trompeuse : la raison locale est listée plus bas.
                    if let analysis = outcome.analysis, analysis.asVerdict == verdict {
                        TrustGauge(score: analysis.score, tint: verdict.tint)
                    }
                    Text(verdict.charleMessage).font(.body)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("resultSummary")

                if !signals.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Ce que j'ai trouvé").font(.headline)
                        ForEach(Array(signals.enumerated()), id: \.element.id) { index, signal in
                            SignalRow(signal: signal)
                                .staggered(index, delay: 0.35)
                        }
                    }
                    .accessibilityIdentifier("signals")
                }

                footer
                if model.reportsEnabled {
                    ActionButton(title: "Signaler ce site", symbol: "flag", running: "J'envoie…", success: "Signalé, merci !",
                                 phase: vm.hasReported ? .success : vm.isReporting ? .running : .idle, kind: .secondary) { confirmReport = true }
                    .disabled(!model.isBackendConfigured)
                    .confirmationDialog("Signaler ce site ?", isPresented: $confirmReport, titleVisibility: .visible) {
                        Button("Envoyer le signalement") { Task { await vm.report() } }
                        Button("Annuler", role: .cancel) {}
                    } message: {
                        Text("Seul un code anonyme du lien est envoyé.")
                    }
                    .accessibilityIdentifier("reportButton")
                }
            }
        }
        .onAppear { withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.5)) { revealed = true } }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var footer: some View {
        if let failure = outcome.analysisFailure {
            Text(failure).font(.footnote).foregroundStyle(Palette.secondaryText)
            if model.isBackendConfigured {
                Button { vm.retryAnalysis() } label: { Label("Relancer l'analyse", systemImage: "arrow.clockwise") }
                    .buttonStyle(.charles(.secondary))
                    .accessibilityIdentifier("retryAnalysisButton")
            }
        } else if let analysis = outcome.analysis {
            if analysis.partial {
                Text("La page n'a pas répondu à temps : j'ai moins d'indices.")
                    .font(.footnote).foregroundStyle(Palette.secondaryText)
            }
            Text("Ton lien n'est pas conservé.")
                .font(.footnote).foregroundStyle(Palette.secondaryText)
        } else {
            Text("Déjà dans ma liste, sur ton iPhone.")
                .font(.footnote).foregroundStyle(Palette.secondaryText)
            if vm.isRefining {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Je cherche plus de détails…").font(.footnote).foregroundStyle(Palette.secondaryText)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

extension Verdict {
    var charleMood: CharleMood {
        switch self {
        case .safe: .happy
        case .suspicious: .alert
        case .malicious: .protecting
        case .unknown: .thinking
        }
    }
    var charleHeadline: LocalizedStringResource {
        switch self {
        case .safe: "Ce site a l'air fiable !"
        case .suspicious: "Hmm, je me méfie…"
        case .malicious: "Stop, c'est un piège !"
        case .unknown: "Je n'ai pas pu tout vérifier"
        }
    }
    var charleMessage: LocalizedStringResource {
        switch self {
        case .safe: "Rien d'inquiétant. Garde le réflexe : jamais tes codes suite à un message."
        case .suspicious: "À ta place, je n'y saisirais rien."
        case .malicious: "Ne l'ouvre pas. N'y mets ni mot de passe, ni carte."
        case .unknown: "Mon analyse n'a pas abouti. Dans le doute, prudence."
        }
    }
}

extension LinkAnalysis.Signal.Severity {
    var mood: CharleMood {
        switch self {
        case .danger: .protecting
        case .warning: .alert
        case .info: .thinking
        case .good: .happy
        }
    }
    var tint: Color {
        switch self {
        case .danger: Palette.danger
        case .warning: Palette.warning
        case .info: Palette.neutral
        case .good: Palette.safe
        }
    }
    var label: LocalizedStringResource {
        switch self {
        case .danger: "Alerte"
        case .warning: "Attention"
        case .info: "Information"
        case .good: "Point rassurant"
        }
    }
}

#Preview("Vérifier") { NavigationStack { CheckView() }.environment(AppModel.shared) }
#Preview("Verdicts") {
    ScrollView {
        VStack { ForEach(Verdict.allCases, id: \.self) { v in
            Card(tint: v.tint) { HStack { VerdictBadge(verdict: v); VStack(alignment: .leading) { Text(v.title).font(.title2.bold()); Text(v.explanation) } } }
        } }.padding()
    }.dynamicTypeSize(.accessibility3)
}
