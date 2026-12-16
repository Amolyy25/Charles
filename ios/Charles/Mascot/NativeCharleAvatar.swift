import CharlesCore
import SwiftUI

// MARK: - Pose : tout ce qui change d'une humeur à l'autre

/// Paramètres continus du visage et du corps. Chaque humeur en a une ; SwiftUI interpole entre deux poses
/// (spring court) parce que tout passe par des propriétés animables.
private struct CharlePose {
    var eyeOpen: CGFloat = 1          // 1 yeux ronds, 0 yeux fermés (arc)
    var eyeScale: CGFloat = 1
    var lid: CGFloat = -0.5           // courbure des yeux fermés : +1 joyeux (^), -1 endormi (‿)
    var gaze = CGPoint.zero
    var browTilt: CGFloat = 0         // + sévère (intérieur bas), - triste (intérieur haut)
    var browRaiseL: CGFloat = 0
    var browRaiseR: CGFloat = 0
    var mouthCurve: CGFloat = 0.6     // + sourire, - moue
    var mouthOpen: CGFloat = 0
    var earDroop: CGFloat = 0
    var earPerk: CGFloat = 0
    var pawLiftL: CGFloat = 0
    var pawLiftR: CGFloat = 0
    var headTilt: Double = 0
    var headDrop: CGFloat = 0
    var glyph: Glyph = .none

    enum Glyph { case none, question, ticks, zzz, shield }

    init(_ mood: CharleMood) {
        switch mood {
        case .idle: break
        case .happy:
            mouthCurve = 1; mouthOpen = 0.35; browRaiseL = 0.3; browRaiseR = 0.3; earPerk = 0.2
        case .thinking:
            gaze = CGPoint(x: 0.7, y: -0.7); browRaiseL = 0.1; browRaiseR = 0.9; mouthCurve = 0.05
            headTilt = 6; pawLiftR = 0.7; glyph = .question
        case .alert:
            eyeScale = 1.12; browRaiseL = 0.9; browRaiseR = 0.9; mouthCurve = 0; mouthOpen = 0.6
            earPerk = 1; glyph = .ticks
        case .protecting:
            browTilt = 1; mouthCurve = -0.05; earPerk = 0.5; pawLiftL = 0.4; pawLiftR = 0.4; glyph = .shield
        case .sleeping:
            eyeOpen = 0; lid = -1; mouthCurve = 0.3; earDroop = 0.5; headDrop = 14; browRaiseL = -0.3; browRaiseR = -0.3
            glyph = .zzz
        case .celebrating:
            eyeOpen = 0; lid = 1; mouthCurve = 1; mouthOpen = 1; pawLiftL = 1; pawLiftR = 1; earPerk = 0.3; glyph = .ticks
        case .sad:
            eyeScale = 0.95; gaze = CGPoint(x: 0, y: 0.5); browTilt = -1; browRaiseL = 0.3; browRaiseR = 0.3
            mouthCurve = -1; earDroop = 1
        }
    }
}

// MARK: - Couleurs (le panda garde ses couleurs ; seuls le contour et le corps s'adaptent au mode sombre)

private struct CharleColors {
    let orange = Color(red: 0.851, green: 0.384, blue: 0.169)
    let orangeDeep = Color(red: 0.659, green: 0.282, blue: 0.102)
    let cream = Color(red: 0.984, green: 0.902, blue: 0.800)
    let ink = Color(red: 0.137, green: 0.067, blue: 0.067)
    let brow = Color(red: 0.290, green: 0.114, blue: 0.071)
    let blue = Color(red: 0.235, green: 0.420, blue: 0.769)
    let gold = Color(red: 0.961, green: 0.651, blue: 0.137)
    let body: Color
    let outline: Color
    init(_ scheme: ColorScheme) {
        if scheme == .dark {
            body = Color(red: 0.353, green: 0.212, blue: 0.212); outline = Color(red: 0.984, green: 0.902, blue: 0.800)
        } else {
            body = Color(red: 0.239, green: 0.125, blue: 0.125); outline = Color(red: 0.165, green: 0.078, blue: 0.078)
        }
    }
}

// MARK: - Formes animables

private struct EarShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.06, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.midX, y: r.minY), control: CGPoint(x: r.minX, y: r.minY + r.height * 0.35))
        p.addQuadCurve(to: CGPoint(x: r.maxX - r.width * 0.06, y: r.maxY), control: CGPoint(x: r.maxX, y: r.minY + r.height * 0.35))
        p.closeSubpath()
        return p
    }
}

private struct ChestShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.closeSubpath()
        return p
    }
}

private struct MouthShape: Shape {
    var curve: CGFloat
    var open: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(curve, open) }
        set { curve = newValue.first; open = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        let w = r.width * (1 - 0.35 * open), y = r.midY - r.height * 0.25
        let l = CGPoint(x: r.midX - w / 2, y: y), rt = CGPoint(x: r.midX + w / 2, y: y)
        let dip = curve * r.height * 0.5
        var p = Path()
        p.move(to: l)
        p.addQuadCurve(to: rt, control: CGPoint(x: r.midX, y: y + dip))
        p.addQuadCurve(to: l, control: CGPoint(x: r.midX, y: y + dip + open * r.height * 1.1))
        return p
    }
}

private struct BrowShape: Shape {
    var tilt: CGFloat
    var raise: CGFloat
    let isLeft: Bool
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(tilt, raise) }
        set { tilt = newValue.first; raise = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        let base = r.midY - raise * r.height * 0.9
        let inner = CGPoint(x: isLeft ? r.maxX : r.minX, y: base + tilt * r.height * 0.8)
        let outer = CGPoint(x: isLeft ? r.minX : r.maxX, y: base - tilt * r.height * 0.3)
        var p = Path()
        p.move(to: outer)
        p.addQuadCurve(to: inner, control: CGPoint(x: r.midX, y: min(inner.y, outer.y) - r.height * 0.25))
        return p
    }
}

private struct ClosedEyeShape: Shape {
    var curve: CGFloat
    var animatableData: CGFloat { get { curve } set { curve = newValue } }
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.midY), control: CGPoint(x: r.midX, y: r.midY - curve * r.height * 1.4))
        return p
    }
}

private struct SpiralShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let steps = 60, turns = 2.5
        for i in 0...steps {
            let t = Double(i) / Double(steps), a = t * turns * 2 * .pi, rad = t * r.width / 2
            let pt = CGPoint(x: r.midX + CGFloat(cos(a) * rad), y: r.midY + CGFloat(sin(a) * rad))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        return p
    }
}

// MARK: - Avatar natif

struct NativeCharleAvatar: CharleAvatar {
    let mood: CharleMood
    let input: CharleInput

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.charleForceStatic) private var forceStatic
    @Environment(\.colorScheme) private var scheme
    @State private var blink = false
    @State private var dizzy = false

    init(mood: CharleMood, input: CharleInput = CharleInput()) {
        self.mood = mood
        self.input = input
    }

    private var reduceMotion: Bool { systemReduceMotion || forceStatic }
    private var animating: Bool { input.isActive && !reduceMotion }

    var body: some View {
        GeometryReader { geo in
            // Pause réelle : hors écran ou avec « Réduire les animations », le TimelineView ne tourne plus.
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animating)) { ctx in
                let t = animating ? ctx.date.timeIntervalSinceReferenceDate : 0
                figure(time: t)
                    .frame(width: 200, height: 200)
                    .scaleEffect(geo.size.width / 200, anchor: .topLeading)
                    .frame(width: geo.size.width, height: geo.size.width, alignment: .topLeading)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.3), value: mood)
        .task(id: animating) { await blinkLoop() }
        .task(id: input.shakeCount) { await dizzyPulse() }
    }

    // Clignement à intervalles irréguliers, uniquement tant que l'animation est permise et visible.
    private func blinkLoop() async {
        guard animating else { blink = false; return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Double.random(in: 2.2...5.8)))
            guard !Task.isCancelled else { return }
            for _ in 0..<(Int.random(in: 0..<5) == 0 ? 2 : 1) {
                withAnimation(.easeInOut(duration: 0.07)) { blink = true }
                try? await Task.sleep(for: .milliseconds(110))
                withAnimation(.easeInOut(duration: 0.09)) { blink = false }
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
    }

    private func dizzyPulse() async {
        guard input.shakeCount > 0, !reduceMotion else { return }
        dizzy = true
        try? await Task.sleep(for: .seconds(1.6))
        if !Task.isCancelled { dizzy = false }
    }

    // MARK: Dessin (espace de 200 × 200)

    @ViewBuilder private func figure(time t: TimeInterval) -> some View {
        let c = CharleColors(scheme)
        let pose = CharlePose(mood)
        let breath = CGFloat(sin(t * 2 * .pi / 3.8))
        let wag = Angle.degrees(Double(breath) * 3)
        let lw: CGFloat = 3
        let gx = pose.gaze.x + input.gaze.x, gy = pose.gaze.y + input.gaze.y
        let eyeOpen = blink && pose.eyeOpen > 0.5 ? 0 : pose.eyeOpen
        let lid = blink && pose.eyeOpen > 0.5 ? -0.6 : pose.lid

        ZStack {
            // Queue rayée
            tail(c, lw: lw)
                .rotationEffect(wag, anchor: UnitPoint(x: 0.9, y: 0.6))
                .position(x: 44, y: 160)

            // Corps
            Ellipse().fill(c.body).overlay(Ellipse().stroke(c.outline, lineWidth: lw)).frame(width: 98, height: 76).position(x: 100, y: 158)
            ChestShape().fill(c.orange).overlay(ChestShape().stroke(c.outline, style: StrokeStyle(lineWidth: lw, lineJoin: .round)))
                .frame(width: 30, height: 30).position(x: 100, y: 132)
            ForEach([78.0, 122.0], id: \.self) { x in
                Ellipse().fill(c.body).overlay(Ellipse().stroke(c.outline, lineWidth: lw)).frame(width: 28, height: 15).position(x: x, y: 190)
            }

            // Bouclier tenu par Charle quand il protège
            Image(systemName: "shield.fill")
                .font(.system(size: 46, weight: .bold)).foregroundStyle(c.blue)
                .overlay(Image(systemName: "checkmark").font(.system(size: 20, weight: .heavy)).foregroundStyle(.white))
                .position(x: 100, y: 166)
                .opacity(pose.glyph == .shield ? 1 : 0).scaleEffect(pose.glyph == .shield ? 1 : 0.4)

            // Tête
            head(c, pose: pose, lw: lw, gaze: CGPoint(x: gx, y: gy), eyeOpen: eyeOpen, lid: lid)
                .rotationEffect(.degrees(pose.headTilt + Double(input.gaze.x) * 3), anchor: UnitPoint(x: 0.5, y: 0.8))
                .offset(x: input.gaze.x * 3, y: pose.headDrop - breath * 1.5)

            // Pattes avant
            paw(c, lw: lw, lift: pose.pawLiftL, rest: CGPoint(x: 80, y: 172), up: CGPoint(x: 62, y: 144))
            paw(c, lw: lw, lift: pose.pawLiftR, rest: CGPoint(x: 120, y: 172), up: CGPoint(x: 138, y: 144))

            glyphs(c, pose: pose, breath: breath)
        }
        .frame(width: 200, height: 200)
        .scaleEffect(x: 1 - breath * 0.006, y: 1 + breath * 0.016, anchor: .bottom)
        .keyframeAnimator(initialValue: JumpValues(), trigger: reduceMotion ? 0 : input.tapCount) { view, v in
            view.scaleEffect(x: v.sx, y: v.sy, anchor: .bottom).offset(y: v.y)
        } keyframes: { _ in
            KeyframeTrack(\.y) { CubicKeyframe(-18, duration: 0.14); CubicKeyframe(0, duration: 0.16); CubicKeyframe(-4, duration: 0.08); CubicKeyframe(0, duration: 0.08) }
            KeyframeTrack(\.sy) { CubicKeyframe(1.06, duration: 0.14); CubicKeyframe(0.94, duration: 0.16); CubicKeyframe(1, duration: 0.16) }
            KeyframeTrack(\.sx) { CubicKeyframe(0.95, duration: 0.14); CubicKeyframe(1.05, duration: 0.16); CubicKeyframe(1, duration: 0.16) }
        }
        .keyframeAnimator(initialValue: 0.0, trigger: reduceMotion ? 0 : input.shakeCount) { view, r in
            view.rotationEffect(.degrees(r), anchor: .bottom)
        } keyframes: { _ in
            KeyframeTrack { CubicKeyframe(-9, duration: 0.12); CubicKeyframe(9, duration: 0.2); CubicKeyframe(-7, duration: 0.2)
                CubicKeyframe(6, duration: 0.2); CubicKeyframe(-3, duration: 0.2); CubicKeyframe(0, duration: 0.2) }
        }
    }

    private struct JumpValues { var y: CGFloat = 0; var sx: CGFloat = 1; var sy: CGFloat = 1 }

    private func tail(_ c: CharleColors, lw: CGFloat) -> some View {
        ZStack {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in Rectangle().fill(i.isMultiple(of: 2) ? c.orange : c.orangeDeep) }
            }
            .frame(width: 84, height: 48)
            .clipShape(Ellipse())
            Ellipse().stroke(c.outline, lineWidth: lw).frame(width: 84, height: 48)
        }
        .rotationEffect(.degrees(-18))
    }

    private func paw(_ c: CharleColors, lw: CGFloat, lift: CGFloat, rest: CGPoint, up: CGPoint) -> some View {
        Ellipse().fill(c.body).overlay(Ellipse().stroke(c.outline, lineWidth: lw)).frame(width: 24, height: 26)
            .position(x: rest.x + (up.x - rest.x) * lift, y: rest.y + (up.y - rest.y) * lift)
    }

    private func head(_ c: CharleColors, pose: CharlePose, lw: CGFloat, gaze: CGPoint, eyeOpen: CGFloat, lid: CGFloat) -> some View {
        ZStack {
            // Oreilles
            ForEach([true, false], id: \.self) { left in
                let dir: Double = left ? -1 : 1
                ZStack {
                    EarShape().fill(c.cream).overlay(EarShape().stroke(c.outline, style: StrokeStyle(lineWidth: lw, lineJoin: .round)))
                    EarShape().fill(Color(red: 0.357, green: 0.165, blue: 0.118)).frame(width: 20, height: 24).offset(y: 8)
                }
                .frame(width: 44, height: 48)
                .scaleEffect(y: 1 + pose.earPerk * 0.12, anchor: .bottom)
                .rotationEffect(.degrees(dir * (22 + Double(pose.earDroop) * 38)), anchor: .bottom)
                .position(x: left ? 54 : 146, y: 56 + pose.earDroop * 10 - pose.earPerk * 4)
            }
            // Touffes de joues
            ForEach([true, false], id: \.self) { left in
                Ellipse().fill(c.cream).overlay(Ellipse().stroke(c.outline, lineWidth: lw)).frame(width: 30, height: 22)
                    .rotationEffect(.degrees(left ? 18 : -18)).position(x: left ? 38 : 162, y: 118)
            }
            // Visage
            Ellipse().fill(c.orange).overlay(Ellipse().stroke(c.outline, lineWidth: lw)).frame(width: 132, height: 104).position(x: 100, y: 100)
            ForEach([true, false], id: \.self) { left in
                Ellipse().fill(c.cream).frame(width: 46, height: 36).rotationEffect(.degrees(left ? -14 : 14))
                    .position(x: left ? 70 : 130, y: 101)
            }
            Ellipse().fill(c.cream).frame(width: 58, height: 40).position(x: 100, y: 120)

            // Sourcils
            BrowShape(tilt: pose.browTilt, raise: pose.browRaiseL, isLeft: true)
                .stroke(c.brow, style: StrokeStyle(lineWidth: 4, lineCap: .round)).frame(width: 28, height: 12).position(x: 70, y: 76)
            BrowShape(tilt: pose.browTilt, raise: pose.browRaiseR, isLeft: false)
                .stroke(c.brow, style: StrokeStyle(lineWidth: 4, lineCap: .round)).frame(width: 28, height: 12).position(x: 130, y: 76)

            // Yeux
            ForEach([true, false], id: \.self) { left in
                eye(c, open: eyeOpen, lid: lid, scale: pose.eyeScale, gaze: gaze, mirrored: !left)
                    .position(x: left ? 71 : 129, y: 100)
            }

            // Nez et bouche
            Ellipse().fill(c.ink).frame(width: 13, height: 9).position(x: 100, y: 111)
            Rectangle().fill(c.ink).frame(width: 2.5, height: 5).position(x: 100, y: 118)
            ZStack {
                MouthShape(curve: pose.mouthCurve, open: pose.mouthOpen).fill(Color(red: 0.42, green: 0.10, blue: 0.12))
                    .opacity(min(1, pose.mouthOpen * 8))
                MouthShape(curve: pose.mouthCurve, open: pose.mouthOpen)
                    .stroke(c.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 26, height: 14).position(x: 100, y: 126)
        }
        .frame(width: 200, height: 200)
    }

    private func eye(_ c: CharleColors, open: CGFloat, lid: CGFloat, scale: CGFloat, gaze: CGPoint, mirrored: Bool) -> some View {
        ZStack {
            if dizzy {
                Circle().fill(.white).frame(width: 28, height: 28)
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animating)) { ctx in
                    SpiralShape().stroke(c.ink, lineWidth: 2.5).frame(width: 24, height: 24)
                        .rotationEffect(.degrees((ctx.date.timeIntervalSinceReferenceDate * 360 * (mirrored ? -1 : 1)).truncatingRemainder(dividingBy: 360)))
                }
            } else {
                ZStack {
                    Ellipse().fill(c.ink).frame(width: 26 * scale, height: 30 * scale)
                    Circle().fill(.white).frame(width: 9, height: 9).offset(x: 4, y: -6)
                    Circle().fill(.white).frame(width: 4, height: 4).offset(x: -4, y: 6)
                }
                .offset(x: gaze.x * 4, y: gaze.y * 4)
                .opacity(open)
                ClosedEyeShape(curve: lid).stroke(c.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: 24, height: 10).opacity(1 - open)
            }
        }
        .frame(width: 32, height: 34)
    }

    @ViewBuilder private func glyphs(_ c: CharleColors, pose: CharlePose, breath: CGFloat) -> some View {
        let show = { (g: CharlePose.Glyph) -> Double in pose.glyph == g ? 1 : 0 }
        Image(systemName: "questionmark").font(.system(size: 30, weight: .heavy)).foregroundStyle(c.blue)
            .rotationEffect(.degrees(12)).position(x: 168, y: 34)
            .opacity(show(.question)).scaleEffect(pose.glyph == .question ? 1 : 0.4)
        Image(systemName: "zzz").font(.system(size: 34, weight: .heavy)).foregroundStyle(c.blue)
            .position(x: 166, y: 32 + breath * 2).opacity(show(.zzz))
        ForEach(0..<3, id: \.self) { i in
            let a = Double(i - 1) * 32
            Capsule().fill(c.gold).frame(width: 6, height: 20)
                .offset(y: -12).rotationEffect(.degrees(a), anchor: .bottom)
                .position(x: 100 + CGFloat(i - 1) * 4, y: 24)
                .opacity(show(.ticks))
        }
    }
}

// MARK: - Previews : chaque humeur, clair/sombre, avec et sans « Réduire les animations »

private struct MoodGrid: View {
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], spacing: 16) {
            ForEach(CharleMood.allCases, id: \.self) { m in
                VStack(spacing: 4) {
                    CharleView(mood: m, size: 120)
                    Text(m.rawValue).font(.caption).foregroundStyle(Palette.secondaryText)
                }
            }
        }
        .padding()
        .background(Palette.background)
    }
}

#Preview("Humeurs · clair") { MoodGrid() }
#Preview("Humeurs · sombre") { MoodGrid().preferredColorScheme(.dark) }
#Preview("Humeurs · clair, Réduire les animations") { MoodGrid().environment(\.charleForceStatic, true) }
#Preview("Humeurs · sombre, Réduire les animations") {
    MoodGrid().preferredColorScheme(.dark).environment(\.charleForceStatic, true)
}
#Preview("Interactif") { CharleView(mood: .happy, size: 220).padding().background(Palette.background) }
