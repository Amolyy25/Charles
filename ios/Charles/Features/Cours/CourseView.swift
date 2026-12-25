import AVKit
import CharlesCore
import SwiftUI

/// La page d'un cours. Le cours suivant remplace celui-ci sur place : « retour » ramène toujours à la liste.
struct CourseView: View {
    @Environment(AppModel.self) private var model
    @State private var course: Course

    init(course: Course) { _course = State(initialValue: course) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                CourseCover(course: course).clipShape(RoundedRectangle(cornerRadius: 20))
                Text(course.title).charlesDisplay(.title).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                CharleSays(mood: .happy) {
                    Text("L'essentiel").font(.subheadline.weight(.bold)).foregroundStyle(Palette.accent)
                    Text(course.summary).font(.body.weight(.medium))
                }
                ForEach(Array(course.body.enumerated()), id: \.offset) { _, block in BlockView(block: block) }
                CourseEnd(isRead: model.readCourses.contains(course.id), next: next,
                          onRead: { model.readCourses.insert(course.id); Haptics.success() },
                          onNext: { course = $0 })
                SourcesList(sources: course.sources)
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .id(course.id)  // nouveau cours : on repart du haut
        .charlesBackground()
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Le prochain cours non lu après celui-ci, en reprenant au début de la liste si besoin.
    private var next: Course? {
        let i = Course.all.firstIndex { $0.id == course.id } ?? 0
        return (Course.all[(i + 1)...] + Course.all[..<i]).first { !model.readCourses.contains($0.id) }
    }
}

private struct CourseEnd: View {
    let isRead: Bool
    let next: Course?
    let onRead: () -> Void
    let onNext: (Course) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            CharleSays(mood: isRead ? .celebrating : .idle) {
                Text(isRead ? "Bien joué !" : "Tout est clair ?").font(.headline)
                Text(isRead ? "Tu sais maintenant reconnaître ce piège."
                            : "Pas besoin de tout retenir : tu peux revenir ici quand tu veux.")
            }
            if !isRead {
                Button("J'ai compris", action: onRead).buttonStyle(.charles()).accessibilityIdentifier("courseRead")
            } else if let next {
                Button { onNext(next) } label: { Text("Cours suivant : \(next.trap)") }
                    .buttonStyle(.charles()).accessibilityIdentifier("courseNext")
            }
        }
        .padding(.top, 8)
    }
}

private struct SourcesList: View {
    let sources: [Course.Source]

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

// MARK: - Les blocs

private struct BlockView: View {
    let block: Course.Block

    var body: some View {
        switch block {
        case .story(let steps):
            BlockCard(title: "Comment ça se passe", symbol: "theatermasks.fill", tint: Palette.accent) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    CourseRow(text: step) { NumberDot(number: i + 1) }
                }
            }
        case .signs(let items):
            list("Ce qui doit t'alerter", "exclamationmark.triangle.fill", Palette.warning, items, bullet: "exclamationmark.circle.fill")
        case .reflexes(let items):
            list("Tes bons réflexes", "checkmark.shield.fill", Palette.safe, items, bullet: "checkmark.circle.fill")
        case .rescue(let items):
            BlockCard(title: "Si c'est déjà arrivé", symbol: "lifepreserver.fill", tint: Palette.accent) {
                Text("Respire, tu n'as rien à te reprocher. Voici quoi faire :").foregroundStyle(Palette.secondaryText)
                ForEach(items, id: \.self) { item in
                    CourseRow(text: item) { Image(systemName: "arrow.right.circle.fill").foregroundStyle(Palette.accent) }
                }
            }
        case .note(let text):
            BlockCard(title: "Bon à savoir", symbol: "lightbulb.fill", tint: Palette.neutral) { Text(markdown: text) }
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
            CourseVideo(url: url)
        }
    }

    private func list(_ title: LocalizedStringKey, _ symbol: String, _ tint: Color, _ items: [String], bullet: String) -> some View {
        BlockCard(title: title, symbol: symbol, tint: tint) {
            ForEach(items, id: \.self) { item in
                CourseRow(text: item) { Image(systemName: bullet).foregroundStyle(tint) }
            }
        }
    }
}

private struct BlockCard<Content: View>: View {
    let title: LocalizedStringKey
    let symbol: String
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        Card(tint: tint) {
            VStack(alignment: .leading, spacing: 14) {
                Label(title, systemImage: symbol).font(.title3.weight(.bold)).foregroundStyle(tint)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            .font(.body).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct CourseRow<Marker: View>: View {
    let text: String
    @ViewBuilder let marker: Marker

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            marker.accessibilityHidden(true)
            Text(markdown: text)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NumberDot: View {
    let number: Int
    @ScaledMetric(relativeTo: .body) private var size = 26.0
    var body: some View {
        Text(number, format: .number).font(.subheadline.weight(.bold)).foregroundStyle(Palette.onAccent)
            .frame(width: size, height: size).background(Circle().fill(Palette.accent))
    }
}

private extension Text {
    init(markdown: String) { self.init((try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)) }
}

private struct CourseVideo: View {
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

#Preview("Un cours") { NavigationStack { CourseView(course: Course.all[0]) }.environment(AppModel.shared) }
