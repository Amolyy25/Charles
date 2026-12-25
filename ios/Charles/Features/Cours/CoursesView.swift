import CharlesCore
import SwiftUI

/// L'onglet « Cours » : Charle accueille, puis les cours sont rangés par endroit où l'on croise le piège.
struct CoursesView: View {
    @Environment(AppModel.self) private var model

    private var readCount: Int { Course.all.count { model.readCourses.contains($0.id) } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                header
                ForEach(Course.Theme.allCases) { theme in
                    Label(theme.rawValue, systemImage: theme.symbol)
                        .font(.title3.weight(.bold))
                        .padding(.top, 12)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Course.all.filter { $0.theme == theme }) { course in
                        NavigationLink { CourseView(course: course) } label: {
                            CourseCard(course: course, isRead: model.readCourses.contains(course.id))
                        }
                        .buttonStyle(BouncyButtonStyle())
                        .accessibilityIdentifier("course-\(course.id)")
                    }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .charlesBackground()
        .navigationTitle("Cours")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        let done = readCount == Course.all.count
        return VStack(alignment: .leading, spacing: 16) {
            CharleSays(mood: done ? .celebrating : .happy, size: 116) {
                Text(done ? "Bravo, tu as tout lu !" : "On apprend ensemble ?")
                    .charlesDisplay(.title2).accessibilityAddTraits(.isHeader)
                Text(done ? "Reviens relire un cours quand tu veux." : "Un piège à la fois, en 2 minutes. Tu vas voir, ça s'apprend vite.")
                    .font(.body)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Cours lus : \(readCount) sur \(Course.all.count)")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.secondaryText)
                ProgressView(value: Double(readCount), total: Double(Course.all.count))
                    .tint(Palette.safe)
                    .accessibilityHidden(true)  // le texte porte l'information
            }
        }
    }
}

struct CourseCard: View {
    let course: Course
    let isRead: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CourseCover(course: course)
            VStack(alignment: .leading, spacing: 8) {
                Text(course.title).font(.title3.weight(.bold))
                Text(course.summary).font(.subheadline).foregroundStyle(Palette.secondaryText)
                Group {
                    if isRead {
                        Label("Lu", systemImage: "checkmark.circle.fill").foregroundStyle(Palette.safe)
                    } else {
                        Label("\(course.minutes) min de lecture", systemImage: "book.fill").foregroundStyle(Palette.accent)
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.secondary.opacity(0.15), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Charle à côté de sa bulle, toujours visible. « Cacher Charle » ne retire que le dessin : le texte est de l'information.
struct CharleSays<Content: View>: View {
    @Environment(AppModel.self) private var model
    let mood: CharleMood
    var size: CGFloat = 92
    @ViewBuilder let content: Content

    var body: some View {
        AdaptiveStack(spacing: 10) {
            if !model.charle.isHidden { CharleView(mood: mood, size: size) }
            VStack(alignment: .leading, spacing: 6) { content }
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20).fill(Palette.card))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Palette.neutral.opacity(0.3), lineWidth: 1))
        }
    }
}

#Preview("Cours") { NavigationStack { CoursesView() }.environment(AppModel.shared) }
