import CharlesCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Group {
                Section {
                    Toggle("Mettre à jour automatiquement", isOn: $model.autoUpdate)
                } header: { Text("Protection").foregroundStyle(Palette.secondaryText) } footer: {
                    Text("Pour repérer les nouvelles arnaques dès qu'elles sortent.").foregroundStyle(Palette.secondaryText)
                }
                Section {
                    Toggle("Proposer de signaler un site", isOn: $model.reportsEnabled)
                } header: { Text("Signalements").foregroundStyle(Palette.secondaryText) } footer: {
                    Text("Rien ne part sans ton accord.").foregroundStyle(Palette.secondaryText)
                }
                Section {
                    Picker("Charle", selection: Binding(get: { model.charle.mode }, set: { model.charle.mode = $0 })) {
                        Text("Normal").tag(CharleMode.normal)
                        Text("Charle discret").tag(CharleMode.discreet)
                        Text("Cacher Charle").tag(CharleMode.hidden)
                    }
                    .pickerStyle(.menu)
                } header: { Text("Charle").foregroundStyle(Palette.secondaryText) } footer: {
                    Text("Discret : seulement les alertes importantes.").foregroundStyle(Palette.secondaryText)
                }
                Section {
                    NavigationLink { GemsView() } label: {
                        LabeledContent("Mes gemmes") {
                            Text(model.gems.collection.worn?.name ?? "Thème d'origine").foregroundStyle(Palette.secondaryText)
                        }
                    }
                } header: { Text("Apparence").foregroundStyle(Palette.secondaryText) } footer: {
                    Text("Porte une gemme pour changer les couleurs et la police.").foregroundStyle(Palette.secondaryText)
                }
                Section { 
                    NavigationLink("Ce qu'on fait de tes données") { PrivacyView() }
                } header: { Text("Vie privée").foregroundStyle(Palette.secondaryText) }
                Section { 
                    LabeledContent("Version") { Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0").foregroundStyle(Palette.secondaryText) }
                    NavigationLink("Informations techniques") { TechnicalView() }
                    Button("Revoir l'introduction") { model.onboardingDone = false }
                        .buttonStyle(BouncyButtonStyle()).foregroundStyle(Palette.accent)
                } header: { Text("À propos").foregroundStyle(Palette.secondaryText) }
            }
            .listRowBackground(Palette.card)
        }
        .charlesBackground(glow: false)
        .navigationTitle("Réglages")
        .reducedMotionSafe()
    }
}

struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                block("lock.shield", "Ta navigation reste chez toi",
                      "Quand tu ouvres un lien, je le compare à une liste sur ton iPhone. L'adresse ne quitte pas ton téléphone.")
                block("number", "Si un lien est dans la liste",
                      "Pour confirmer le danger, je peux interroger notre serveur avec un code anonyme du lien, jamais l'adresse elle-même, et sans t'identifier.")
                block("hand.raised", "Tu choisis de signaler",
                      "Rien ne part sans ton appui sur « Signaler ». Seul un code anonyme du lien est transmis.")
                block("clock.arrow.circlepath", "Historique local",
                      "Les liens bloqués restent sur ton iPhone. Tu peux tout effacer quand tu veux.")
                block("person.crop.circle.badge.xmark", "Pas de compte, pas de publicité",
                      "Aucun profil, aucun traceur, aucune donnée vendue.")
            }
            .padding(20)
        }
        .charlesBackground()
        .navigationTitle("Tes données")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func block(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        AdaptiveStack(spacing: 14, alignment: .top) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Palette.accent).frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Text(text).foregroundStyle(Palette.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Réglages") { NavigationStack { SettingsView() }.environment(AppModel.shared) }
#Preview("Vie privée XXL") { NavigationStack { PrivacyView() }.dynamicTypeSize(.accessibility5) }

/// Détails réservés aux curieux et au support : volontairement hors de l'écran d'accueil.
struct TechnicalView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Form {
            Group {
                if let info = model.snapshotInfo {
                    LabeledContent("Liste du") { Text(Date(timeIntervalSince1970: TimeInterval(info.version)).formatted(date: .long, time: .omitted)).foregroundStyle(Palette.secondaryText) }
                    LabeledContent("Adresses connues") { Text((info.nDomains + info.nUrls).formatted()).foregroundStyle(Palette.secondaryText) }
                    LabeledContent("Dernière vérification") { Text((info.checkedAt ?? info.updatedAt).formatted(date: .abbreviated, time: .shortened)).foregroundStyle(Palette.secondaryText) }
                } else {
                    Text("Aucune liste installée.")
                }
                LabeledContent("Serveur") { Text(model.isBackendConfigured ? String(localized: "Configuré") : String(localized: "Non configuré")).foregroundStyle(Palette.secondaryText) }
            }
            .listRowBackground(Palette.card)
        }
        .charlesBackground(glow: false)
        .navigationTitle("Informations techniques")
        .navigationBarTitleDisplayMode(.inline)
    }
}
