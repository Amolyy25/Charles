import CharlesCore
import SwiftUI

/// Ce que montre la pochette d'un cours : le piège tel qu'on le rencontre.
enum CourseScene {
    case clonedVoice, courier, missedCall, parcelText, refund, qrSticker, unexpectedCard, listing, romanceInvestment
}

/// La pochette : le piège mis en scène à gauche, la réaction de Charle à droite, le nom du piège en étiquette.
/// C'est une illustration : ses textes ont une taille fixe et VoiceOver n'en lit que l'étiquette.
struct CourseCover: View {
    @Environment(AppModel.self) private var model
    let course: Course

    /// Taille du dessin (scène 196 + Charle 124). Sur un écran plus étroit, il est réduit en entier plutôt que coupé.
    private static let drawing = CGSize(width: 320, height: 158)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(course.trap, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Palette.onAccent)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(course.tint))
            GeometryReader { geo in
                let scale = min(1, geo.size.width / Self.drawing.width)
                drawing
                    .frame(width: max(geo.size.width, Self.drawing.width), height: Self.drawing.height)
                    .scaleEffect(scale, anchor: .bottomLeading)
            }
            .frame(height: Self.drawing.height)
            .accessibilityHidden(true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [course.tint.opacity(0.10), course.tint.opacity(0.26)], startPoint: .top, endPoint: .bottom))
        .background(Palette.card)
        .clipped()
    }

    private var drawing: some View {
        HStack(alignment: .bottom, spacing: 0) {
            SceneView(scene: course.scene, tint: course.tint)
                .frame(width: 196)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !model.charle.isHidden {
                NativeCharleAvatar(mood: course.mood)
                    .environment(\.charleForceStatic, true)  // plusieurs pochettes à l'écran : pose fixe
                    .frame(width: 124, height: 124)
            }
        }
    }
}

// MARK: - Les scènes

private struct SceneView: View {
    let scene: CourseScene
    let tint: Color

    var body: some View {
        switch scene {
        case .clonedVoice:
            VStack(alignment: .leading, spacing: 8) {
                Paper {
                    VStack(alignment: .leading, spacing: 8) {
                        PropRow(symbol: "person.fill", tint: tint, title: "Maman ?", detail: "Appel entrant…")
                        HStack {
                            RoundIcon(symbol: "phone.down.fill", tint: Palette.danger)
                            Spacer()
                            Image(systemName: "waveform").font(.system(size: 24, weight: .semibold)).foregroundStyle(tint)
                            Spacer()
                            RoundIcon(symbol: "phone.fill", tint: Palette.safe)
                        }
                    }
                }
                Speech("« Aide-moi, vite ! »").offset(x: 14)
            }
        case .courier:
            VStack(spacing: 8) {
                Speech("« Je viens chercher votre carte. »")
                HStack(spacing: 8) {
                    BankCard().frame(width: 96, height: 60).rotationEffect(.degrees(-6))
                    Image(systemName: "arrow.right").font(.system(size: 18, weight: .heavy)).foregroundStyle(tint)
                    Image(systemName: "figure.walk").font(.system(size: 44, weight: .semibold)).foregroundStyle(tint)
                }
            }
        case .missedCall:
            VStack(spacing: 8) {
                Paper { PropRow(symbol: "phone.arrow.down.left", tint: Palette.danger, title: "Numéro inconnu", detail: "Appel manqué · 1 sonnerie") }
                Speech("« Rappelez vite au 089… »").offset(x: 8)
            }
        case .parcelText:
            Paper {
                VStack(alignment: .leading, spacing: 8) {
                    PropRow(symbol: "shippingbox.fill", tint: tint, title: "Livraison", detail: "SMS · maintenant")
                    Text("Votre colis est bloqué. Réglez les frais ici :").font(.system(size: 13))
                    Text("suivi-colis.example").font(.system(size: 13, weight: .semibold)).underline().foregroundStyle(Palette.accent)
                }
            }
            .rotationEffect(.degrees(-3))
        case .refund:
            Paper {
                VStack(alignment: .leading, spacing: 8) {
                    PropRow(symbol: "building.columns.fill", tint: tint, title: "Remboursement", detail: "En attente de validation")
                    HStack {
                        Text("N° de carte bancaire").font(.system(size: 12, weight: .medium))
                        Spacer(minLength: 0)
                        Image(systemName: "creditcard.fill").font(.system(size: 13)).foregroundStyle(Palette.danger)
                    }
                    .padding(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.danger, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                }
            }
            .rotationEffect(.degrees(-3))
        case .qrSticker:
            Paper {
                HStack(spacing: 14) {
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 8).fill(Palette.accent).frame(width: 44, height: 44)
                            .overlay(Text(verbatim: "P").font(.system(size: 28, weight: .heavy)).foregroundStyle(Palette.onAccent))
                        Text("Payez ici").font(.system(size: 12, weight: .semibold))
                    }
                    ZStack {
                        QRTile(border: Palette.neutral)
                        QRTile(border: Palette.danger).rotationEffect(.degrees(13)).offset(x: 12, y: 8)
                            .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
                    }
                    .padding(.trailing, 14).padding(.bottom, 10)
                }
                .frame(maxWidth: .infinity)
            }
        case .unexpectedCard:
            ZStack(alignment: .bottom) {
                BankCard(owner: "À TON NOM ?").frame(width: 138, height: 86).rotationEffect(.degrees(-5)).offset(y: -38)
                RoundedRectangle(cornerRadius: 10).fill(Palette.card)
                    .overlay(EnvelopeFlap().stroke(Palette.neutral.opacity(0.6), style: StrokeStyle(lineWidth: 2, lineJoin: .round)))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.neutral.opacity(0.6), lineWidth: 2))
                    .frame(width: 172, height: 74)
            }
            .padding(.top, 38)  // place de la carte qui dépasse
        case .listing:
            VStack(alignment: .leading, spacing: 8) {
                Paper { PropRow(symbol: "bicycle", tint: tint, title: "Vélo à vendre", detail: "Très bon état") }
                Speech("« Je te paie avec ce lien ? »").offset(x: 10)
            }
        case .romanceInvestment:
            VStack(alignment: .leading, spacing: 8) {
                Speech("« Fais-moi confiance ❤️ »")
                Paper {
                    HStack(spacing: 10) {
                        Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: 32, weight: .semibold)).foregroundStyle(Palette.safe)
                        Text("Rendement\ngaranti !").font(.system(size: 15, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .rotationEffect(.degrees(2))
            }
        }
    }
}

// MARK: - Les accessoires

private struct Paper<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
    }
}

private struct PropRow: View {
    let symbol: String
    let tint: Color
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var body: some View {
        HStack(spacing: 8) {
            RoundIcon(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 14, weight: .bold))
                Text(detail).font(.system(size: 12, weight: .medium))
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

private struct RoundIcon: View {
    let symbol: String
    let tint: Color
    var body: some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.onAccent)
            .frame(width: 32, height: 32).background(Circle().fill(tint))
    }
}

/// Ce que dit l'escroc.
private struct Speech: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 3, bottomTrailingRadius: 14, topTrailingRadius: 14).fill(Palette.card))
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
    }
}

private struct BankCard: View {
    var owner: LocalizedStringKey?
    var body: some View {
        RoundedRectangle(cornerRadius: 9)
            .fill(LinearGradient(colors: [Palette.accent, Palette.accentEdge], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.96, green: 0.79, blue: 0.42)).frame(width: 20, height: 14)
                    if let owner { Text(owner).font(.system(size: 12, weight: .bold)) }
                    Text(verbatim: "•••• ••••").font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(Palette.onAccent)
                .padding(9)
            }
            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
    }
}

private struct QRTile: View {
    let border: Color
    var body: some View {
        Image(systemName: "qrcode").font(.system(size: 42)).foregroundStyle(.black)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 6).fill(.white))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(border, lineWidth: 2))
    }
}

private struct EnvelopeFlap: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 3, y: r.minY + 4))
        p.addLine(to: CGPoint(x: r.midX, y: r.midY + 8))
        p.addLine(to: CGPoint(x: r.maxX - 3, y: r.minY + 4))
        return p
    }
}

#Preview("Pochettes") {
    ScrollView { VStack { ForEach(Course.all) { CourseCover(course: $0) } } }.environment(AppModel.shared)
}
