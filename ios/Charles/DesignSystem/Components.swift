import CharlesCore
import SwiftUI

// MARK: - Carte

struct Card<Content: View>: View {
    var tint: Color?
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder((tint ?? Color.secondary).opacity(tint == nil ? 0.15 : 0.5), lineWidth: tint == nil ? 1 : 2))
    }
}

// MARK: - Verdict

struct VerdictBadge: View {
    let verdict: Verdict
    var size: CGFloat = 56
    @ScaledMetric(relativeTo: .largeTitle) private var scale = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        let d = min(size * scale, size * 2)
        Image(systemName: verdict.symbol)
            .font(.system(size: d * 0.55, weight: .semibold))
            .foregroundStyle(verdict.tint)
            .frame(width: d, height: d)
            .background(Circle().fill(verdict.tint.opacity(0.15)))
            .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? false : appeared)
            .onAppear { appeared = true }
            .accessibilityHidden(true)  // le titre porte l'information
    }
}

// MARK: - Skeleton (shimmer)

struct Shimmer: ViewModifier {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content
            .redacted(reason: active ? .placeholder : [])
            .overlay {
                if active && !reduceMotion {  // réduit : simple état fixe
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, Color.white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.6)
                            .offset(x: phase * geo.size.width * 1.6)
                            .blendMode(.plusLighter)
                    }
                    .clipped()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onAppear {
                guard active, !reduceMotion else { return }
                withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1 }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: active)  // fondu skeleton → contenu
            .accessibilityElement(children: active ? .ignore : .contain)
            .accessibilityLabel(active ? Text("Chargement en cours") : Text(""))
    }
}

extension View {
    func skeleton(_ active: Bool) -> some View { modifier(Shimmer(active: active)) }
}

// MARK: - États vides / erreur

struct EmptyState: View {
    let symbol: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(Palette.secondaryText)
                .padding(20)
                .background(Circle().fill(Palette.neutral.opacity(0.12)))
                .accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            Text(message).font(.body).foregroundStyle(Palette.secondaryText).multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.charles()).padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .accessibilityElement(children: .contain)
    }
}

struct ErrorState: View {
    let message: LocalizedStringKey
    var retryTitle: LocalizedStringKey = "Réessayer"
    var isRetrying = false
    let retry: () -> Void

    var body: some View {
        EmptyStateLike(symbol: "exclamationmark.arrow.triangle.2.circlepath", message: message) {
            Button(retryTitle, action: retry).buttonStyle(.charles(.secondary, loading: isRetrying)).disabled(isRetrying)
        }
    }

    private struct EmptyStateLike<Action: View>: View {
        let symbol: String
        let message: LocalizedStringKey
        @ViewBuilder var action: Action
        var body: some View {
            VStack(spacing: 12) {
                Image(systemName: symbol).font(.title).foregroundStyle(Palette.warning).accessibilityHidden(true)
                Text(message).multilineTextAlignment(.center)
                action
            }
            .frame(maxWidth: .infinity).padding(16)
            .accessibilityElement(children: .contain)
        }
    }
}

// MARK: - Mise en page adaptative (Dynamic Type)

struct AdaptiveStack<Content: View>: View {
    var spacing: CGFloat = 12
    var alignment: VerticalAlignment = .center
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        if size.isAccessibilitySize {
            VStack(alignment: .leading, spacing: spacing) { content }
        } else {
            HStack(alignment: alignment, spacing: spacing) { content }
        }
    }
}

// MARK: - Toast

enum ToastKind { case success, error, info
    var symbol: String { switch self { case .success: "checkmark.circle.fill"; case .error: "exclamationmark.triangle.fill"; case .info: "info.circle.fill" } }
    var tint: Color { switch self { case .success: Palette.safe; case .error: Palette.danger; case .info: Palette.accent } }
}
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let kind: ToastKind
}

struct ToastBanner: View {
    let toast: Toast
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.kind.symbol).foregroundStyle(toast.kind.tint).accessibilityHidden(true)
            Text(toast.message).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Capsule().fill(Palette.card))
        .overlay(Capsule().strokeBorder(toast.kind.tint.opacity(0.6), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
    }
}

struct ToastHost: ViewModifier {
    let toast: Toast?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let toast {
                ToastBanner(toast: toast)
                    .padding(.top, 8)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .id(toast.id)
                    .zIndex(1)
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .charles, value: toast)
    }
}
extension View { func toastHost(_ toast: Toast?) -> some View { modifier(ToastHost(toast: toast)) } }
