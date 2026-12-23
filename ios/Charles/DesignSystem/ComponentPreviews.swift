import CharlesCore
import SwiftUI

#Preview("Boutons : états") {
    VStack(spacing: 12) {
        Button("Principal") {}.buttonStyle(.charles())
        Button("Secondaire") {}.buttonStyle(.charles(.secondary))
        Button("Destructif") {}.buttonStyle(.charles(.destructive))
        Button("Désactivé") {}.buttonStyle(.charles()).disabled(true)
    }.padding()
}
#Preview("Boutons : sombre + XXL") {
    VStack(spacing: 12) {
        Button("Principal") {}.buttonStyle(.charles())
        Button("Désactivé") {}.buttonStyle(.charles(.secondary)).disabled(true)
    }.padding().preferredColorScheme(.dark).dynamicTypeSize(.accessibility3)
}
#Preview("Bouton d'action : toucher pour dérouler") {
    @Previewable @State var phase = ActionPhase.idle
    ActionButton(title: "Mettre à jour", symbol: "arrow.clockwise", running: "Mise à jour…", success: "À jour !", phase: phase) {
        Task {
            phase = .running; try? await Task.sleep(for: .seconds(1.5))
            phase = .success; try? await Task.sleep(for: .seconds(2))
            phase = .idle
        }
    }.padding()
}
#Preview("Maintenir pour confirmer") {
    HoldToConfirmButton(title: "Maintiens pour effacer", symbol: "trash") {}.padding()
}
#Preview("Pastilles d'état") {
    @Previewable @State var replay = 0
    VStack(spacing: 40) {
        ForEach([StatusKind.success, .warning, .danger, .info, .unknown], id: \.self) { StatusMark(kind: $0) }
        Button("Rejouer") { replay += 1 }
    }.id(replay)
}
#Preview("Bouclier et étapes") {
    @Previewable @State var value = 0.3
    VStack(spacing: 32) {
        ShieldProgress(value: value) { NativeCharleAvatar(mood: .thinking).frame(width: 76, height: 76) }
        StepPills(current: Int(value * 2.99), count: 3)
        Slider(value: $value)
    }.padding()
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
