import CharlesCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmClear = false

    var body: some View {
        Group {
            if let blocks = model.blocks {
                if blocks.isEmpty {
                    ScrollView {
                        EmptyState(symbol: "tray", title: "Aucun blocage",
                                   message: "Les liens dangereux que Charles bloque apparaîtront ici, uniquement sur votre iPhone.")
                    }
                } else {
                    List {
                        Section {
                            ForEach(blocks) { BlockRow(event: $0).listRowBackground(Palette.card) }
                        } footer: {
                            Text("Stocké uniquement sur cet iPhone. Jamais envoyé.")
                        }
                    }
                }
            } else {
                List { ForEach(0..<5, id: \.self) { _ in BlockRow(event: .placeholder) } }.skeleton(true)
            }
        }
        .background(Palette.background)
        .navigationTitle("Historique")
        .toolbar {
            if let blocks = model.blocks, !blocks.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Tout effacer", role: .destructive) { confirmClear = true }
                        .accessibilityIdentifier("clearHistory")
                }
            }
        }
        .confirmationDialog("Effacer tout l'historique ?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Tout effacer", role: .destructive) { model.clearBlocks() }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Cette action est définitive.") }
        .reducedMotionSafe()
        .task { await model.reload() }
    }
}

#Preview("Historique") { NavigationStack { HistoryView() }.environment(AppModel.shared) }
