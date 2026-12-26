import CharlesCore
import SwiftUI

// MARK: - Taille

/// Un solide convexe, décrit par ses facettes. Construit en empilant des couronnes de sommets autour d'un axe vertical.
/// Sans facette (`pearl`) : une sphère lisse.
struct GemMesh {
    struct Facet {
        let points: [SIMD3<Double>]
        let normal: SIMD3<Double>
        /// Entre -1 et 1, stable : ce qui distingue une facette de ses voisines.
        let grain: Double
    }

    /// Couronne : rayon nul = pointe ; `turned` = décalée d'une demi-facette, ce qui crée des triangles.
    private struct Ring { var radius: Double; var y: Double; var turned = false }

    let facets: [Facet]

    private init(facets: [Facet]) { self.facets = facets }

    private init(sides: Int, depth: Double = 1, _ rings: [Ring]) {
        func vertex(_ ring: Ring, _ k: Int) -> SIMD3<Double> {
            let angle = (Double(k) + (ring.turned ? 0.5 : 0)) / Double(sides) * 2 * .pi
            return SIMD3(cos(angle) * ring.radius, ring.y, sin(angle) * ring.radius * depth)
        }
        func cap(_ ring: Ring) -> [SIMD3<Double>] { (0..<sides).map { vertex(ring, $0) } }

        var polygons: [[SIMD3<Double>]] = []
        if let top = rings.first, top.radius > 0 { polygons.append(cap(top)) }
        for (a, b) in zip(rings, rings.dropFirst()) {
            for k in 0..<sides {
                if a.radius == 0 { polygons.append([vertex(a, 0), vertex(b, k), vertex(b, k + 1)]) }
                else if b.radius == 0 { polygons.append([vertex(b, 0), vertex(a, k), vertex(a, k + 1)]) }
                else if a.turned == b.turned { polygons.append([vertex(a, k), vertex(a, k + 1), vertex(b, k + 1), vertex(b, k)]) }
                else {
                    let (outer, inner) = a.turned ? (b, a) : (a, b)  // un sommet de `inner` tombe entre deux de `outer`
                    polygons.append([vertex(inner, k), vertex(outer, k), vertex(outer, k + 1)])
                    polygons.append([vertex(outer, k + 1), vertex(inner, k), vertex(inner, k + 1)])
                }
            }
        }
        if let bottom = rings.last, bottom.radius > 0 { polygons.append(cap(bottom)) }

        facets = polygons.enumerated().map { index, points in
            let u = points[1] - points[0], v = points[2] - points[0]
            var normal = SIMD3(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
            normal /= max((normal * normal).sum().squareRoot(), 1e-9)
            if (normal * points[0]).sum() < 0 { normal = -normal }  // convexe autour de l'origine : vers l'extérieur
            return Facet(points: points, normal: normal, grain: sin(Double(index) * 12.9898))
        }
    }

    static let brilliant = GemMesh(sides: 8, [Ring(radius: 0.58, y: 0.46), Ring(radius: 0.86, y: 0.3, turned: true),
                                              Ring(radius: 1, y: 0.1), Ring(radius: 0.62, y: -0.36, turned: true), Ring(radius: 0, y: -0.86)])
    static let crystal = GemMesh(sides: 6, [Ring(radius: 0, y: 1.05), Ring(radius: 0.52, y: 0.5), Ring(radius: 0.58, y: -0.55), Ring(radius: 0, y: -1.05)])
    static let cluster = GemMesh(sides: 7, [Ring(radius: 0, y: 1), Ring(radius: 0.56, y: 0.42), Ring(radius: 0.78, y: -0.2, turned: true), Ring(radius: 0, y: -0.95)])
    static let cushion = GemMesh(sides: 4, depth: 0.8, [Ring(radius: 0.7, y: 0.62, turned: true), Ring(radius: 1.02, y: 0.34, turned: true),
                                                        Ring(radius: 1.08, y: 0, turned: true), Ring(radius: 0.9, y: -0.4, turned: true), Ring(radius: 0.5, y: -0.72, turned: true)])
    static let pebble = GemMesh(sides: 9, depth: 0.8, [Ring(radius: 0.36, y: 0.8), Ring(radius: 0.76, y: 0.52, turned: true), Ring(radius: 0.96, y: 0.02),
                                                      Ring(radius: 0.74, y: -0.5, turned: true), Ring(radius: 0.34, y: -0.78)])
    static let octahedron = GemMesh(sides: 4, [Ring(radius: 0, y: 1.05), Ring(radius: 0.86, y: 0.08), Ring(radius: 0.86, y: -0.08), Ring(radius: 0, y: -1.05)])
    static let shard = GemMesh(sides: 5, depth: 0.62, [Ring(radius: 0, y: 1.1), Ring(radius: 0.6, y: 0.3, turned: true), Ring(radius: 0.72, y: -0.25), Ring(radius: 0, y: -1)])
    static let drop = GemMesh(sides: 8, [Ring(radius: 0, y: 1.1), Ring(radius: 0.4, y: 0.42), Ring(radius: 0.72, y: -0.12, turned: true),
                                         Ring(radius: 0.7, y: -0.48), Ring(radius: 0.36, y: -0.84, turned: true)])
    static let egg = GemMesh(sides: 8, [Ring(radius: 0.26, y: 1), Ring(radius: 0.6, y: 0.6, turned: true), Ring(radius: 0.8, y: 0),
                                        Ring(radius: 0.72, y: -0.5, turned: true), Ring(radius: 0.36, y: -0.86)])
    static let pearl = GemMesh(facets: [])
}

// MARK: - Rendu

/// Une gemme en volume, dessinée facette par facette. Décorative : le texte voisin porte l'information.
struct GemView: View {
    enum Motion {
        /// Immobile (grilles, petites tailles).
        case still
        /// Tourne doucement, et se laisse faire tourner au doigt.
        case turning
        /// Comme `turning`, après une arrivée en toupie.
        case entrance
    }

    let gem: Gem
    var isLocked = false
    let size: CGFloat
    var motion = Motion.still

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var born = Date()
    @State private var turned = 0.0
    @GestureState private var dragging = 0.0

    var body: some View {
        let look = isLocked ? gem.look.locked(dark: colorScheme == .dark) : gem.look
        let frozen = motion == .still || reduceMotion
        TimelineView(.animation(minimumInterval: 1 / 60, paused: frozen || scenePhase != .active)) { timeline in
            let yaw = 0.35 + turned + dragging + (frozen ? 0 : spin(at: timeline.date.timeIntervalSince(born)))
            Canvas { context, canvas in Self.draw(look, yaw: yaw, in: &context, size: canvas) }
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 6)
                .updating($dragging) { value, state, _ in state = Self.angle(value.translation.width, size) }
                .onEnded { turned += Self.angle($0.translation.width, size) },
            including: motion == .still ? .none : .all)
        .accessibilityHidden(true)
    }

    private func spin(at elapsed: TimeInterval) -> Double {
        elapsed * 0.5 + (motion == .entrance ? 14 * (1 - exp(-1.9 * elapsed)) : 0)
    }
    private static func angle(_ distance: CGFloat, _ size: CGFloat) -> Double { Double(distance / size) * .pi }

    private static let light = SIMD3(-0.42, 0.72, 0.55)
    /// À mi-chemin entre la lumière et l'œil : là où une facette lance un éclat.
    private static let glint = SIMD3(-0.24, 0.41, 0.88)
    private static let tilt = (sin: sin(0.32), cos: cos(0.32))

    private static func draw(_ look: GemLook, yaw: Double, in context: inout GraphicsContext, size: CGSize) {
        guard !look.cut.facets.isEmpty else { return drawPearl(look, yaw: yaw, in: &context, size: size) }
        let scale = min(size.width, size.height) * 0.44
        let (s, c) = (sin(yaw), cos(yaw))
        func rotate(_ p: SIMD3<Double>) -> SIMD3<Double> {
            let x = p.x * c + p.z * s, z = p.z * c - p.x * s
            return SIMD3(x, p.y * tilt.cos - z * tilt.sin, p.y * tilt.sin + z * tilt.cos)
        }
        func path(_ facet: GemMesh.Facet) -> Path {
            Path { path in
                path.addLines(facet.points.map { let p = rotate($0); return CGPoint(x: size.width / 2 + p.x * scale, y: size.height / 2 - p.y * scale) })
                path.closeSubpath()
            }
        }

        // Convexe : les facettes de dos d'abord, celles de face ensuite. Aucun tri nécessaire.
        let facets = look.cut.facets.map { (facet: $0, normal: rotate($0.normal)) }
        for (facet, normal) in facets where normal.z <= 0 {
            context.fill(path(facet), with: .color(color(look.stops, 0.12 + 0.3 * abs(facet.grain))))
        }
        for (facet, normal) in facets where normal.z > 0 {
            let shape = path(facet), bounds = shape.boundingRect
            let tone = 0.2 + 0.62 * max(0, (normal * light).sum()) + facet.grain * look.fire
            context.fill(shape, with: .linearGradient(
                Gradient(colors: [color(look.stops, tone + 0.14).opacity(0.94), color(look.stops, tone - 0.12).opacity(0.86)]),
                startPoint: CGPoint(x: bounds.minX, y: bounds.minY), endPoint: CGPoint(x: bounds.maxX, y: bounds.maxY)))
            context.stroke(shape, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: max(0.5, scale * 0.012), lineJoin: .round))
            let shine = pow(max(0, (normal * glint).sum()), 26)
            if shine > 0.02 { context.fill(shape, with: .color(.white.opacity(shine * 0.75))) }
        }
    }

    /// Pas de facettes : la lumière reste en place et c'est le reflet nacré qui glisse quand elle tourne.
    private static func drawPearl(_ look: GemLook, yaw: Double, in context: inout GraphicsContext, size: CGSize) {
        let radius = min(size.width, size.height) * 0.4
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: center.x + x * radius, y: center.y + y * radius) }
        let sphere = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        context.fill(sphere, with: .radialGradient(Gradient(colors: look.stops.reversed().map { Color($0) }),
                                                   center: at(-0.35, -0.42), startRadius: 0, endRadius: radius * 1.55))
        for (hue, phase) in [(RGB(0xFFB9D6), 0.0), (RGB(0xB5D8FF), 2.4)] where look.fire > 0 {
            context.fill(sphere, with: .radialGradient(Gradient(colors: [Color(hue).opacity(0.5), Color(hue).opacity(0)]),
                                                       center: at(0.6 * sin(yaw + phase), 0.45), startRadius: 0, endRadius: radius * 0.8))
        }
        context.fill(sphere, with: .radialGradient(Gradient(colors: [.white.opacity(0.95), .white.opacity(0)]),
                                                   center: at(-0.38, -0.46), startRadius: 0, endRadius: radius * 0.34))
    }

    private static func color(_ stops: [RGB], _ position: Double) -> Color {
        let x = min(max(position, 0), 1) * Double(stops.count - 1)
        let i = min(Int(x), stops.count - 2)
        return Color(stops[i].mixed(with: stops[i + 1], x - Double(i)))
    }
}

#Preview("Toutes les gemmes") {
    LazyVGrid(columns: Array(repeating: GridItem(), count: 3), spacing: 20) {
        ForEach(Gem.allCases) { gem in
            VStack { GemView(gem: gem, size: 90, motion: .turning); Text(gem.name).font(.caption) }
        }
        GemView(gem: .topaz, isLocked: true, size: 90)
    }.padding()
}
