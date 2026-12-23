import CharlesCore
import SwiftUI

/// Charle + sa bulle, prêts à poser dans un écran. N'affiche rien si l'utilisateur a choisi « Cacher Charle ».
/// La place de la bulle est réservée en permanence : elle n'apparaît jamais en décalant un bouton sous le doigt.
struct CharleCompanion: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .callout) private var reserve = 64.0

    let mood: CharleMood
    let spot: CharleCoach.Spot
    var size: CGFloat = 150

    var body: some View {
        let coach = model.charle
        if !coach.isHidden {
            VStack(spacing: 12) {
                ZStack(alignment: .bottom) {
                    if let bubble = coach.bubble, bubble.spot == spot {
                        CharleBubble(text: bubble.text, informative: bubble.informative)
                            .transition(.opacity)  // fondu seul : pas de texte mis à l'échelle en mouvement
                            .id(bubble.id)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: reserve, alignment: .bottom)
                .animation(reduceMotion ? nil : .charles, value: coach.bubble)

                CharleView(mood: mood, size: size,
                           onTap: { coach.say(.tap, in: spot) },
                           onShake: { coach.say(.shaken, in: spot) })
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// Bulle de dialogue : courte, lisible (texte système, contraste AA), jamais interactive.
struct CharleBubble: View {
    let text: String
    let informative: Bool

    var body: some View {
        Text(text)
            .font(.callout)
            .multilineTextAlignment(.center)
            .foregroundStyle(.primary)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 16).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.neutral.opacity(0.4), lineWidth: 1))
            .overlay(alignment: .bottom) {
                BubbleTail().fill(Palette.card).frame(width: 16, height: 8).offset(y: 8)
            }
            .frame(maxWidth: 300)
            .fixedSize(horizontal: false, vertical: true)
            .allowsHitTesting(false)
            .accessibilityHidden(!informative)
    }
}

private struct BubbleTail: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.closeSubpath()
        return p
    }
}

#Preview("Bulle") {
    VStack(spacing: 24) {
        CharleBubble(text: "Aucune menace connue. Reste quand même attentif.", informative: true)
        CharleBubble(text: "Ce lien est louche. Mieux vaut ne pas l'ouvrir.", informative: true).dynamicTypeSize(.accessibility3)
    }.padding().background(Palette.background)
}
