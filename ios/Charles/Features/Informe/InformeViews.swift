import AVKit
import SwiftUI

// MARK: - Section de l'accueil

struct InformeSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Je m'informe").font(.headline).accessibilityAddTraits(.isHeader)
                Text("Les arnaques du moment, expliquées en 2 minutes.")
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
            }
            ForEach(Article.all) { article in
                NavigationLink { ArticleView(article: article) } label: { ArticleCard(article: article) }
                    .buttonStyle(BouncyButtonStyle())
            }
        }
    }
}

struct ArticleCard: View {
    let article: Article

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ArticleCover(article: article, height: 110)
            VStack(alignment: .leading, spacing: 6) {
                Text(article.title).font(.headline).multilineTextAlignment(.leading)
                Text(article.summary)
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
                    .lineLimit(2).multilineTextAlignment(.leading)
                Text("\(article.minutes) min de lecture")
                    .font(.caption.weight(.semibold)).foregroundStyle(article.tint)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(RoundedRectangle(cornerRadius: 20).fill(Palette.card))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.secondary.opacity(0.15), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isLink)
    }
}

/// Photo de couverture si l'article en a une, sinon un aplat coloré avec un pictogramme.
struct ArticleCover: View {
    let article: Article
    let height: CGFloat

    var body: some View {
        ZStack {
            article.tint.opacity(0.14)
            Image(systemName: article.symbol)
                .font(.system(size: height * 0.42, weight: .semibold))
                .foregroundStyle(article.tint)
                .accessibilityHidden(true)
            if let cover = article.cover {
                AsyncImage(url: cover) { phase in
                    if let image = phase.image { image.resizable().scaledToFill().transition(.opacity) }
                }
            }
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .clipped()
    }
}

// MARK: - Page article

struct ArticleView: View {
    let article: Article

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ArticleCover(article: article, height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                Text(article.title).charlesDisplay(.title).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                SummaryBox(text: article.summary, tint: article.tint)
                ForEach(Array(article.body.enumerated()), id: \.offset) { _, block in
                    BlockView(block: block, tint: article.tint)
                }
                SourcesList(sources: article.sources)
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Le résumé « En bref », toujours en tête de page.
private struct SummaryBox: View {
    let text: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("En bref", systemImage: "sparkles").font(.subheadline.weight(.bold)).foregroundStyle(tint)
            Text(text).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(tint.opacity(0.12)))
        .accessibilityElement(children: .combine)
    }
}

private struct SourcesList: View {
    let sources: [Article.Source]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sources").font(.subheadline.weight(.bold)).foregroundStyle(Palette.secondaryText)
                .accessibilityAddTraits(.isHeader)
            ForEach(sources) { source in
                Link(destination: source.url) {
                    Label(source.title, systemImage: "arrow.up.right.square")
                        .font(.footnote).multilineTextAlignment(.leading)
                }
            }
        }
        .padding(.top, 8)
    }
}

private struct BlockView: View {
    let block: Article.Block
    let tint: Color

    var body: some View {
        switch block {
        case .heading(let text):
            Text(text).font(.title3.weight(.bold)).padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            Text(text).font(.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        case .tips(let items):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(tint).accessibilityHidden(true)
                        Text(item).font(.body).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        case .image(let url, let caption):
            VStack(alignment: .leading, spacing: 6) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFit()
                    case .failure: EmptyView()  // hors ligne : on n'affiche rien plutôt qu'un trou
                    default: ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .accessibilityLabel(caption ?? "Illustration")
                if let caption { Text(caption).font(.caption).foregroundStyle(Palette.secondaryText) }
            }
        case .video(let url):
            ArticleVideo(url: url)
        }
    }
}

private struct ArticleVideo: View {
    @State private var player: AVPlayer

    init(url: URL) { _player = State(initialValue: AVPlayer(url: url)) }

    var body: some View {
        VideoPlayer(player: player)
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .onDisappear { player.pause() }
            .accessibilityLabel("Vidéo")
    }
}

#Preview("Je m'informe") {
    NavigationStack { ScrollView { InformeSection().padding() } }
}
#Preview("Article") {
    NavigationStack { ArticleView(article: Article.all[0]) }
}
