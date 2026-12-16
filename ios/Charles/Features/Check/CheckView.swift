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
        .background(Palette.background)
        .navigationTitle("Vérifier un lien")
        .scrollDismissesKeyboard(.interactively)
        .onAppear { if self.vm == nil { self.vm = vm } }
    }

    private func inputCard(_ vm: CheckViewModel) -> some View {
        @Bindable var vm = vm
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Quel lien voulez-vous vérifier ?").font(.headline)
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
        Button { focused = false; vm.check() } label: { Text("Vérifier") }
            .buttonStyle(.charles())
            .disabled(!vm.canCheck)
            .accessibilityIdentifier("checkButton")
    }

    @ViewBuilder private func resultArea(_ vm: CheckViewModel) -> some View {
        switch vm.phase {
        case .idle:
            EmptyState(symbol: "link.badge.plus", title: "Un doute sur un lien ?",
                       message: "Collez-le ici. La vérification se fait sur votre iPhone, tout de suite, sans rien envoyer.")
        case .error(let error):
            ErrorState(message: LocalizedStringKey(error.humanMessage), retryTitle: error == .noSnapshot ? "Mettre à jour" : "Réessayer") {
                if error == .noSnapshot { Task { await model.updateNow(userInitiated: true); vm.check() } } else { vm.check() }
            }
        case .done(let host, let verdict, let source):
            ResultCard(vm: vm, host: host, verdict: verdict, source: source, confirmReport: $confirmReport)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }
}

struct ResultCard: View {
    let vm: CheckViewModel
    let host: String
    let verdict: Verdict
    let source: CheckViewModel.Source
    @Binding var confirmReport: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        Card(tint: verdict.tint) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    AdaptiveStack(spacing: 12) {
                        VerdictBadge(verdict: verdict)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verdict.title).charlesDisplay(.title).foregroundStyle(verdict.tint)
                            Text(host).font(.subheadline).foregroundStyle(Palette.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Text(verdict.explanation).font(.body)
                    Text(source == .local ? "Vérifié sur votre iPhone. Rien n'a été envoyé." : "Vérifié en ligne (code anonyme uniquement).")
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("resultSummary")

                if source == .local {
                    Button { Task { await vm.askServer() } } label: { Text("Vérifier en ligne") }
                        .buttonStyle(.charles(.secondary, loading: vm.isAskingServer))
                        .disabled(vm.isAskingServer || !model.isBackendConfigured)
                        .accessibilityHint("Envoie un code anonyme du lien, jamais l'adresse elle-même")
                        .accessibilityIdentifier("askServerButton")
                    Text("Seul un code anonyme du lien est envoyé, jamais l'adresse.")
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                }
                if model.reportsEnabled {
                    Button { confirmReport = true } label: {
                        Label(vm.hasReported ? "Signalé, merci" : "Signaler ce site", systemImage: vm.hasReported ? "checkmark" : "flag")
                    }
                    .buttonStyle(CharlesLinkButtonStyle())
                    .disabled(vm.hasReported || vm.isReporting || !model.isBackendConfigured)
                    .confirmationDialog("Signaler ce site ?", isPresented: $confirmReport, titleVisibility: .visible) {
                        Button("Envoyer le signalement") { Task { await vm.report() } }
                        Button("Annuler", role: .cancel) {}
                    } message: {
                        Text("Seul un code anonyme du lien est transmis, pour aider à protéger d'autres personnes.")
                    }
                    .accessibilityIdentifier("reportButton")
                }
            }
        }
        .accessibilityElement(children: .contain)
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
