import CharlesCore
import SwiftUI

// MARK: - Accueil

/// Sur l'accueil : la gemme la plus proche, et ce qu'il reste à faire.
struct GemsHomeCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let collection = model.gems.collection
        NavigationLink { GemsView() } label: {
            Card {
                AdaptiveStack(spacing: 14) {
                    if let next = collection.next {
                        GemView(gem: next, isLocked: true, size: 60)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Prochaine gemme").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondaryText)
                            Text(next.name).font(.headline)
                            Text(next.goalText).font(.subheadline).foregroundStyle(Palette.secondaryText)
                            GemProgress(gem: next, collection: collection)
                        }
                    } else {
                        GemView(gem: collection.worn ?? .diamond, size: 60)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Collection complète !").font(.headline)
                            Text("Les \(Gem.allCases.count) gemmes sont à toi.").font(.subheadline).foregroundStyle(Palette.secondaryText)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.secondaryText)
                        .accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Color.primary)
        }
        .buttonStyle(BouncyButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Ouvre ta collection de gemmes")
        .accessibilityIdentifier("gemsCard")
    }
}

/// Barre + nombre. Le nombre porte l'information, la barre est décorative.
private struct GemProgress: View {
    let gem: Gem
    let collection: GemCollection
    var tint: Color = Palette.accent

    var body: some View {
        HStack(spacing: 10) {
            ProgressView(value: collection.fraction(toward: gem)).tint(tint).accessibilityHidden(true)
            Text("\(collection.progress(toward: gem)) sur \(gem.target)")
                .font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondaryText)
                .fixedSize()
        }
    }
}

// MARK: - Collection

struct GemsView: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .subheadline) private var cellWidth = 96.0
    @State private var selected: Gem?

    var body: some View {
        let collection = model.gems.collection
        ScrollView {
            VStack(spacing: 24) {
                header(collection)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: min(cellWidth, 280)), spacing: 12, alignment: .top)], spacing: 12) {
                    ForEach(Gem.allCases) { gem in
                        Button { selected = gem } label: { GemCell(gem: gem, collection: collection) }
                            .buttonStyle(BouncyButtonStyle())
                            .accessibilityIdentifier("gem-\(gem.id)")
                    }
                }
                if collection.worn != nil {
                    Button("Revenir au thème d'origine") { withAnimation(.easeInOut(duration: 0.4)) { model.gems.wear(nil) } }
                        .buttonStyle(.charles(.secondary))
                        .accessibilityIdentifier("originalTheme")
                }
                Text("Ta collection reste sur ton iPhone. Je ne garde que des nombres, jamais tes liens.")
                    .font(.footnote).foregroundStyle(Palette.secondaryText).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .charlesBackground()
        .navigationTitle("Mes gemmes")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { GemDetail(gem: $0).holdsGemCelebration() }
    }

    private func header(_ collection: GemCollection) -> some View {
        VStack(spacing: 12) {
            if let worn = collection.worn {
                GemView(gem: worn, size: 170, motion: .turning)
                Text(worn.name).charlesDisplay(.largeTitle).accessibilityAddTraits(.isHeader)
            } else {
                CharleSays(mood: collection.unlocked.isEmpty ? .idle : .celebrating) {
                    Text(collection.unlocked.isEmpty ? "Une gemme pour chaque bon réflexe" : "Choisis ta préférée !")
                        .charlesDisplay(.title2).accessibilityAddTraits(.isHeader)
                    Text("Porte-la : elle change les couleurs et la police de toute l'app.")
                }
            }
            Text("Gemmes gagnées : \(collection.unlocked.count) sur \(Gem.allCases.count)")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.secondaryText)
                .accessibilityIdentifier("gemsCount")
            ProgressView(value: Double(collection.unlocked.count), total: Double(Gem.allCases.count))
                .tint(Palette.accent).accessibilityHidden(true)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GemCell: View {
    let gem: Gem
    let collection: GemCollection

    var body: some View {
        let unlocked = collection.isUnlocked(gem), worn = collection.worn == gem
        VStack(spacing: 6) {
            GemView(gem: gem, isLocked: !unlocked, size: 72)
            Text(gem.name).font(.subheadline.weight(.semibold))
            Group {
                if worn { Label("Portée", systemImage: "checkmark").foregroundStyle(Palette.accent) }
                else if unlocked { Text(gem.rarity.label).foregroundStyle(Palette.secondaryText) }
                else { Text("\(collection.progress(toward: gem)) sur \(gem.target)").foregroundStyle(Palette.secondaryText) }
            }
            .font(.caption.weight(.medium))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 14).padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 20).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(worn ? Palette.accent : Color.secondary.opacity(0.15), lineWidth: worn ? 2.5 : 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(gem.name))
        .accessibilityValue(worn ? Text("Portée") : unlocked ? Text("Gagnée") : Text("Verrouillée, \(gem.goalText), \(collection.progress(toward: gem)) sur \(gem.target)"))
        .accessibilityAddTraits(worn ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Détail

private struct GemDetail: View {
    let gem: Gem
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let collection = model.gems.collection
        let unlocked = collection.isUnlocked(gem), worn = collection.worn == gem
        ScrollView {
            VStack(spacing: 16) {
                GemView(gem: gem, isLocked: !unlocked, size: 190, motion: .turning)
                VStack(spacing: 6) {
                    Text(gem.rarity.label).font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondaryText)
                    Text(gem.name).charlesDisplay(.title, theme: gem.theme).accessibilityAddTraits(.isHeader)
                    Text(gem.goalText).font(.body)
                    if let date = collection.unlockDate(of: gem) {
                        Label("Gagnée le \(date.formatted(date: .long, time: .omitted))", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.safe)
                    } else {
                        GemProgress(gem: gem, collection: collection).padding(.top, 6)
                        Text(gem.hint).font(.subheadline).foregroundStyle(Palette.secondaryText).padding(.top, 2)
                        // La carte de l'œuf disparaît de l'accueil avec Charle.
                        if gem.metric == .hatchlings, model.charle.isHidden {
                            Text("Charle est caché : réaffiche-le dans les Réglages pour retrouver son œuf.")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                }
                ThemeSample(theme: gem.theme)
                if unlocked {
                    Button(worn ? "Retirer cette gemme" : "Porter cette gemme") {
                        Haptics.success()
                        withAnimation(.easeInOut(duration: 0.4)) { model.gems.wear(worn ? nil : gem) }
                        dismiss()
                    }
                    .buttonStyle(.charles(worn ? .secondary : .primary))
                    .accessibilityIdentifier("wearGem")
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(24)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .charlesBackground()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

/// Un petit bout d'app habillé par un thème, gagné ou non : on voit ce qui attend.
private struct ThemeSample: View {
    let theme: Theme

    var body: some View {
        VStack(spacing: 8) {
            Text("Je veille sur toi").charlesDisplay(.title2, theme: theme)
            Text("Voilà l'app avec cette gemme.").font(.subheadline).foregroundStyle(Color(theme.secondaryText))
            Text("Vérifier un lien").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.onAccent)
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(Capsule().fill(Color(theme.accent)))
        }
        .fontDesign(theme.text.fontDesign)
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 20).fill(
            LinearGradient(colors: [Color(theme.backgroundGlow), Color(theme.background)], startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color(theme.accent).opacity(0.35), lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Aperçu du thème")
    }
}

#Preview("Collection") { NavigationStack { GemsView() }.environment(AppModel.shared) }
#Preview("Détail") { GemDetail(gem: .lapis).environment(AppModel.shared) }
#Preview("Thèmes") {
    ScrollView { ForEach(Gem.allCases) { ThemeSample(theme: $0.theme) }.padding() }
}
