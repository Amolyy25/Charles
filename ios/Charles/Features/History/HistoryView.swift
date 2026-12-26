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
                                   message: "Les pièges que je bloque s'afficheront ici.")
                    }
                } else {
                    List {
                        Section {
                            ForEach(blocks) { BlockRow(event: $0).listRowBackground(Palette.card) }
                        } footer: {
                            Text("Ça reste sur ton iPhone.").foregroundStyle(Palette.secondaryText)
                        }
                    }
                }
            } else {
                List { ForEach(0..<5, id: \.self) { _ in BlockRow(event: .placeholder).listRowBackground(Palette.card) } }.skeleton(true)
            }
        }
        .charlesBackground()
        .navigationTitle("Historique")
        .toolbar {
            if let blocks = model.blocks, !blocks.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Tout effacer", role: .destructive) { confirmClear = true }
                        .accessibilityIdentifier("clearHistory")
                }
            }
        }
        .sheet(isPresented: $confirmClear) { ClearHistorySheet().holdsGemCelebration() }
        .reducedMotionSafe()
        .task { await model.reload() }
    }
}

/// Effacer est définitif : on maintient le doigt, un appui distrait ne suffit pas.
private struct ClearHistorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if !model.charle.isHidden {
                    NativeCharleAvatar(mood: .thinking).frame(width: 96, height: 96).accessibilityHidden(true)
                }
                VStack(spacing: 4) {
                    Text("On efface tout ?").charlesDisplay(.title2).accessibilityAddTraits(.isHeader)
                    Text("C'est définitif. Tes gemmes, elles, restent.").foregroundStyle(Palette.secondaryText)
                }
                HoldToConfirmButton(title: "Maintiens pour effacer", symbol: "trash") {
                    dismiss()
                    model.clearBlocks()
                }
                .accessibilityIdentifier("holdToClear")
                Button("Garder") { dismiss() }.buttonStyle(CharlesLinkButtonStyle())
            }
            .multilineTextAlignment(.center)
            .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .charlesBackground()
        .presentationDetents([.height(360), .large])
        .presentationDragIndicator(.visible)
    }
}

#Preview("Historique") { NavigationStack { HistoryView() }.environment(AppModel.shared) }
