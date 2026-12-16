import CharlesCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle("Mettre à jour automatiquement", isOn: $model.autoUpdate)
            } header: { Text("Protection").foregroundStyle(Palette.secondaryText) } footer: {
                Text("Charles se met à jour tout seul pour reconnaître les nouvelles arnaques. Sans cela, utilisez le bouton de l'accueil.").foregroundStyle(Palette.secondaryText)
            }
            Section {
                Toggle("Proposer de signaler un site", isOn: $model.reportsEnabled)
            } header: { Text("Signalements").foregroundStyle(Palette.secondaryText) } footer: {
                Text("Un signalement n'est jamais envoyé automatiquement : vous confirmez à chaque fois.").foregroundStyle(Palette.secondaryText)
            }
            Section {
                Picker("Charle", selection: Binding(get: { model.charle.mode }, set: { model.charle.mode = $0 })) {
                    Text("Normal").tag(CharleMode.normal)
                    Text("Charle discret").tag(CharleMode.discreet)
                    Text("Cacher Charle").tag(CharleMode.hidden)
                }
                .pickerStyle(.menu)
            } header: { Text("Charle").foregroundStyle(Palette.secondaryText) } footer: {
                Text("Discret : seulement les alertes importantes. Les verdicts restent toujours écrits.").foregroundStyle(Palette.secondaryText)
            }
            Section { 
                NavigationLink("Ce qu'on fait de vos données") { PrivacyView() }
            } header: { Text("Vie privée").foregroundStyle(Palette.secondaryText) }
            Section { 
                LabeledContent("Version") { Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0").foregroundStyle(Palette.secondaryText) }
                NavigationLink("Informations techniques") { TechnicalView() }
                Button("Revoir l'introduction") { model.onboardingDone = false }
                    .buttonStyle(BouncyButtonStyle()).foregroundStyle(Palette.accent)
            } header: { Text("À propos").foregroundStyle(Palette.secondaryText) }
        }
        .navigationTitle("Réglages")
        .reducedMotionSafe()
    }
}

struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                block("lock.shield", "Votre navigation reste chez vous",
                      "Quand vous ouvrez un lien, Charles le compare à une liste enregistrée sur votre iPhone. L'adresse ne quitte pas votre téléphone.")
                block("number", "Si un lien est dans la liste",
                      "Pour confirmer le danger, Charles peut interroger notre serveur avec un code anonyme du lien, jamais l'adresse elle-même, et sans vous identifier.")
                block("hand.raised", "Les signalements sont votre choix",
                      "Rien n'est envoyé sans que vous appuyiez sur « Signaler ». Seul un code anonyme du lien est transmis.")
                block("clock.arrow.circlepath", "Historique local",
                      "La liste des liens bloqués est enregistrée uniquement sur votre iPhone. Vous pouvez l'effacer à tout moment.")
                block("person.crop.circle.badge.xmark", "Pas de compte, pas de publicité",
                      "Charles ne crée aucun profil, n'utilise aucun traceur et ne vend aucune donnée.")
            }
            .padding(20)
        }
        .background(Palette.background)
        .navigationTitle("Vos données")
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
            if let info = model.snapshotInfo {
                LabeledContent("Liste du") { Text(Date(timeIntervalSince1970: TimeInterval(info.version)).formatted(date: .long, time: .omitted)).foregroundStyle(Palette.secondaryText) }
                LabeledContent("Adresses connues") { Text((info.nDomains + info.nUrls).formatted()).foregroundStyle(Palette.secondaryText) }
                LabeledContent("Dernière vérification") { Text((info.checkedAt ?? info.updatedAt).formatted(date: .abbreviated, time: .shortened)).foregroundStyle(Palette.secondaryText) }
            } else {
                Text("Aucune liste installée.")
            }
            LabeledContent("Serveur") { Text(model.isBackendConfigured ? String(localized: "Configuré") : String(localized: "Non configuré")).foregroundStyle(Palette.secondaryText) }
        }
        .navigationTitle("Informations techniques")
        .navigationBarTitleDisplayMode(.inline)
    }
}
