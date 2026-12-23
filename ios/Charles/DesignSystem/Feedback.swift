import CharlesCore
import SwiftUI

// MARK: - Pastille d'état

enum StatusKind { case success, warning, danger, info, unknown
    var tint: Color {
        switch self {
        case .success: Palette.safe
        case .warning: Palette.warning
        case .danger: Palette.danger
        case .info: Palette.accent
        case .unknown: Palette.neutral
        }
    }
}

/// Le signe au trait de chaque état, en un seul tracé pour pouvoir se dessiner avec `trim`.
struct StatusGlyph: Shape {
    let kind: StatusKind

    func path(in r: CGRect) -> Path {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var p = Path()
        switch kind {
        case .success:
            p.move(to: pt(0.12, 0.54)); p.addLine(to: pt(0.40, 0.80)); p.addLine(to: pt(0.88, 0.22))
        case .danger:
            p.move(to: pt(0.2, 0.2)); p.addLine(to: pt(0.8, 0.8))
            p.move(to: pt(0.8, 0.2)); p.addLine(to: pt(0.2, 0.8))
        case .warning:
            p.move(to: pt(0.5, 0.08)); p.addLine(to: pt(0.5, 0.60))
            p.move(to: pt(0.5, 0.91)); p.addLine(to: pt(0.5, 0.92))
        case .info:
            p.move(to: pt(0.5, 0.08)); p.addLine(to: pt(0.5, 0.09))
            p.move(to: pt(0.5, 0.40)); p.addLine(to: pt(0.5, 0.92))
        case .unknown:
            p.move(to: pt(0.26, 0.28))
            p.addCurve(to: pt(0.5, 0.64), control1: pt(0.30, -0.08), control2: pt(1.06, 0.14))
            p.move(to: pt(0.5, 0.91)); p.addLine(to: pt(0.5, 0.92))
        }
        return p
    }
}

/// Pastille qui éclot, puis dessine son signe. Seule la réussite fait la fête (onde + étincelles) ; le danger secoue,
/// l'alerte dodeline. Décorative : le texte voisin porte toujours l'information.
struct StatusMark: View {
    let kind: StatusKind
    var size: CGFloat = 72
    var delay: TimeInterval = 0

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.charleForceStatic) private var forceStatic
    @State private var bloomed = false
    @State private var drawn = false
    @State private var burst = false
    @State private var nudge = 0

    private var still: Bool { systemReduceMotion || forceStatic }

    var body: some View {
        ZStack {
            if kind == .success && !still { celebration }
            Circle().fill(kind.tint)
                .scaleEffect(bloomed || still ? 1 : 0.01)
            StatusGlyph(kind: kind)
                .trim(from: 0, to: drawn || still ? 1 : 0)
                .stroke(Palette.onAccent, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.44, height: size * 0.44)
                .opacity(drawn || still ? 1 : 0)
        }
        .frame(width: size, height: size)
        .keyframeAnimator(initialValue: 0.0, trigger: nudge) { view, v in
            view.rotationEffect(.degrees(kind == .warning ? v * 14 : 0)).offset(x: kind == .danger ? v * size * 0.12 : 0)
        } keyframes: { _ in
            KeyframeTrack { for v in [1, -1, 0.6, -0.4, 0.0] { CubicKeyframe(v, duration: 0.08) } }
        }
        .task(id: kind) { await play() }
        .accessibilityHidden(true)
    }

    private var celebration: some View {
        ZStack {
            Circle().stroke(kind.tint, lineWidth: burst ? 0.5 : size * 0.12)
                .scaleEffect(burst ? 1.75 : 0.9)
            ForEach(0..<8, id: \.self) { i in
                Capsule().fill(kind.tint)
                    .frame(width: size * 0.06, height: size * (burst ? 0.05 : 0.2))
                    .offset(y: burst ? -size * 0.95 : -size * 0.45)
                    .rotationEffect(.degrees(Double(i) * 45 + 22.5))
            }
        }
        .opacity(bloomed && !burst ? 0.8 : 0)
        .allowsHitTesting(false)
    }

    private func play() async {
        guard !still else { return }
        bloomed = false; drawn = false; burst = false
        try? await Task.sleep(for: .seconds(delay + 0.05))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(duration: 0.45, bounce: 0.5)) { bloomed = true }
        withAnimation(.easeOut(duration: 0.35).delay(0.16)) { drawn = true }
        withAnimation(.easeOut(duration: 0.65).delay(0.2)) { burst = true }
        try? await Task.sleep(for: .milliseconds(420))
        if !Task.isCancelled { nudge += 1 }
    }
}

// MARK: - Bouclier en cours

private struct ShieldShape: Shape {
    func path(in r: CGRect) -> Path {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var p = Path()
        p.move(to: pt(0.5, 0))
        p.addCurve(to: pt(1, 0.17), control1: pt(0.64, 0.11), control2: pt(0.82, 0.16))
        p.addCurve(to: pt(0.5, 1), control1: pt(1.03, 0.60), control2: pt(0.86, 0.87))
        p.addCurve(to: pt(0, 0.17), control1: pt(0.14, 0.87), control2: pt(-0.03, 0.60))
        p.addCurve(to: pt(0.5, 0), control1: pt(0.18, 0.16), control2: pt(0.36, 0.11))
        p.closeSubpath()
        return p
    }
}

/// Un bouclier qui se trace au rythme de l'avancement, avec un éclat qui en fait le tour. Volontairement neutre (accent) :
/// terminé ne veut pas dire « fiable ». Inspiré de « Logo Trace Loader » (dqnamo.com/lab).
struct ShieldProgress<Content: View>: View {
    let value: Double
    var size: CGFloat = 132
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let line = StrokeStyle(lineWidth: size * 0.05, lineCap: .round, lineJoin: .round)
        ZStack {
            ShieldShape().fill(Palette.accent.opacity(0.08))
            ShieldShape().stroke(Palette.accent.opacity(0.18), style: line)
            ShieldShape().trim(from: 0, to: value).stroke(Palette.accent, style: line)
            if !reduceMotion && value < 1 {
                TimelineView(.animation) { ctx in
                    let head = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                    ShieldShape().trim(from: max(0, head - 0.1), to: head)
                        .stroke(Palette.accent.opacity(0.45), style: line)
                }
            }
            content
        }
        .frame(width: size, height: size * 1.12)
        .scaleEffect(value >= 1 && !reduceMotion ? 1.06 : 1)
        .animation(.spring(duration: 0.35, bounce: 0.6), value: value >= 1)
        .accessibilityHidden(true)
    }
}

// MARK: - Étapes

/// Pastilles d'étapes : celle en cours s'étire, les précédentes restent pleines.
struct StepPills: View {
    let current: Int
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(i <= current ? Palette.accent : Palette.neutral.opacity(0.3))
                    .frame(width: i == current ? 28 : 8, height: 8)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.4), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Étape \(current + 1) sur \(count)")
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - Modificateurs

private struct Staggered: ViewModifier {
    let index: Int
    let delay: TimeInterval
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 18)
            .onAppear {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3).delay(delay + Double(index) * 0.07)) { shown = true }
            }
    }
}

private struct Shake: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var count = 0

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: 0.0, trigger: count) { view, x in view.offset(x: x) } keyframes: { _ in
                KeyframeTrack { for x in [9, -8, 6, -3, 0.0] { CubicKeyframe(x, duration: 0.07) } }
            }
            .onChange(of: active) { _, now in if now && !reduceMotion { count += 1 } }
    }
}

extension View {
    /// Entrée en cascade : chaque élément arrive un peu après le précédent.
    func staggered(_ index: Int, delay: TimeInterval = 0) -> some View { modifier(Staggered(index: index, delay: delay)) }
    /// « Non non » de la tête, à chaque fois que la condition devient vraie.
    func shake(when active: Bool) -> some View { modifier(Shake(active: active)) }
}
