import CharlesCore
import SwiftUI

#Preview("Boutons : états") {
    VStack(spacing: 12) {
        Button("Principal") {}.buttonStyle(.charles())
        Button("Secondaire") {}.buttonStyle(.charles(.secondary))
        Button("Destructif") {}.buttonStyle(.charles(.destructive))
        Button("Chargement") {}.buttonStyle(.charles(loading: true))
        Button("Désactivé") {}.buttonStyle(.charles()).disabled(true)
    }.padding()
}
#Preview("Boutons : sombre + XXL") {
    VStack(spacing: 12) {
        Button("Principal") {}.buttonStyle(.charles())
        Button("Désactivé") {}.buttonStyle(.charles(.secondary)).disabled(true)
    }.padding().preferredColorScheme(.dark).dynamicTypeSize(.accessibility3)
}
#Preview("Verdicts") {
    HStack(spacing: 16) { ForEach(Verdict.allCases, id: \.self) { VerdictBadge(verdict: $0) } }.padding()
}
#Preview("Skeleton") {
    VStack { BlockRow(event: .placeholder); BlockRow(event: .placeholder) }.skeleton(true).padding()
}
#Preview("États vide / erreur") {
    VStack {
        EmptyState(symbol: "tray", title: "Aucun blocage", message: "Les liens bloqués apparaîtront ici.", actionTitle: "Vérifier un lien") {}
        ErrorState(message: "Pas de connexion.") {}
    }
}
#Preview("Toasts") {
    VStack(spacing: 12) {
        ToastBanner(toast: Toast(message: "Base mise à jour ✓", kind: .success))
        ToastBanner(toast: Toast(message: "Le serveur ne répond pas. Réessayez plus tard.", kind: .error))
    }.dynamicTypeSize(.accessibility2)
}
