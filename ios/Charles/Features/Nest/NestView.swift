import CharlesCore
import SwiftUI

// MARK: - Carte de l'accueil

struct NestHomeCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let nest = model.nest.nest
        NavigationLink { NestView() } label: {
            Card {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(nest.stage == .hatched ? "Le petit de Charle" : "L'œuf de Charle").font(.headline)
                        Text(nest.stage.cardText).font(.subheadline).foregroundStyle(Palette.secondaryText)
                        if nest.stage != .hatched { FriendHearts(count: nest.friends, size: 24).padding(.top, 2) }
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
        .accessibilityIdentifier("nestCard")
    }
}

/// Un cœur par proche prévenu.
private struct FriendHearts: View {
    let count: Int
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: size * 0.35) {
            ForEach(0..<Nest.goal, id: \.self) { i in
                Image("Charle/heart").resizable().frame(width: size, height: size)
                    .grayscale(i < count ? 0 : 1).opacity(i < count ? 1 : 0.3)
                    .scaleEffect(i < count ? 1 : 0.8)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.6), value: count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Proches prévenus : \(count) sur \(Nest.goal)")
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - Écran du nid

struct NestView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .callout) private var bubbleSpace = 64.0
    @State private var isInviting = false
    @State private var isHatching = false
    @State private var justHatched = false

    var body: some View {
        let nest = model.nest.nest
        ScrollView {
            VStack(spacing: 24) {
                scene(nest)
                VStack(spacing: 8) {
                    Text(nest.stage.title).charlesDisplay(.largeTitle).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("nestTitle")
                    Text(nest.stage.story).font(.title3).foregroundStyle(Palette.secondaryText)
                        .accessibilityIdentifier("nestStory")
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                if nest.stage != .hatched { FriendHearts(count: nest.friends, size: 40) }
                VStack(spacing: 12) {
                    if nest.stage == .ready {
                        Button("Faire éclore l'œuf") { Task { await hatch() } }
                            .buttonStyle(.charles()).disabled(isHatching)
                            .accessibilityIdentifier("hatchButton")
                    } else {
                        Button { Task { await invite() } } label: {
                            Label("Envoyer Charles à un proche", systemImage: "message.fill")
                        }
                        .buttonStyle(.charles(nest.stage == .hatched ? .secondary : .primary)).disabled(isInviting)
                        .accessibilityIdentifier("inviteButton")
                        Text("Tu choisis à qui écrire et c'est toi qui envoies. Je ne garde ni nom ni numéro.")
                            .font(.footnote).foregroundStyle(Palette.secondaryText).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .charlesBackground()
        .navigationTitle(nest.stage == .hatched ? "Le petit de Charle" : "L'œuf de Charle")
        .navigationBarTitleDisplayMode(.inline)
        // Une gemme ne doit ni recouvrir l'éclosion, ni s'ouvrir derrière Contacts ou Messages.
        .holdsGemCelebration(when: isInviting || isHatching || justHatched)
    }

    // MARK: Charle et son nid

    private func scene(_ nest: Nest) -> some View {
        let coach = model.charle
        return VStack(spacing: 12) {
            ZStack(alignment: .bottom) {
                if let bubble = coach.bubble, bubble.spot == .nest {
                    CharleBubble(text: bubble.text, informative: bubble.informative).transition(.opacity).id(bubble.id)
                }
            }
            .frame(maxWidth: .infinity, minHeight: bubbleSpace, alignment: .bottom)
            .animation(reduceMotion ? nil : .charles, value: coach.bubble)

            HStack(alignment: .bottom, spacing: -22) {
                CharleView(mood: charleMood(nest.stage), size: 186,
                           onTap: { coach.say(.tap, in: .nest) }, onShake: { coach.say(.shaken, in: .nest) })
                NestlingView(stage: nest.stage, size: 146, isHatching: isHatching) { touchNestling(nest.stage) }
                    .background { if justHatched && !reduceMotion { HatchBurst(size: 146) } }
                    .zIndex(1)
            }
        }
    }

    private func charleMood(_ stage: Nest.Stage) -> CharleMood {
        if justHatched { return .celebrating }
        return stage == .ready ? .alert : .happy
    }

    private func touchNestling(_ stage: Nest.Stage) {
        switch stage {
        case .egg: model.charle.say(.egg, in: .nest)
        case .ready: Task { await hatch() }
        case .hatched: model.charle.say(.cub, in: .nest)
        }
    }

    // MARK: Actions

    private func invite() async {
        guard !isInviting else { return }
        isInviting = true
        defer { isInviting = false }
        switch await model.nest.invite() {
        case .sent:
            Haptics.success()
            let stage = model.nest.nest.stage
            if stage == .hatched { model.showToast(String(localized: "Merci d'avoir parlé de moi !"), kind: .success) }
            else { model.announce(String(localized: stage.title)) }
        case .alreadyInvited:
            model.showToast(String(localized: "Cette personne me connaît déjà. Choisis quelqu'un d'autre !"), kind: .info)
        case .unavailable:
            Haptics.warning()
            model.showToast(String(localized: "Cet iPhone ne peut pas envoyer de message."), kind: .error)
        case .failed:
            Haptics.error()
            model.showToast(String(localized: "Le message n'est pas parti. Réessaie."), kind: .error)
        case .notSaved:
            Haptics.error()
            model.showToast(String(localized: "Ton message est parti, mais je n'ai pas pu le noter. Libère un peu de place sur ton iPhone."), kind: .error)
        case .cancelled: break
        }
    }

    /// Le suspense se sent dans la main : l'œuf s'agite et l'haptique monte, puis la coquille éclate.
    private func hatch() async {
        guard !isHatching else { return }
        isHatching = true
        if !reduceMotion {
            for step in 1...12 {
                Haptics.tap(intensity: Double(step) / 12)
                try? await Task.sleep(for: .milliseconds(130))
            }
        }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.5)) {
            justHatched = model.hatchEgg()
            isHatching = false
        }
        guard justHatched else {
            Haptics.error()
            model.showToast(String(localized: "L'œuf n'a pas pu éclore. Libère un peu de place sur ton iPhone, puis réessaie."), kind: .error)
            return
        }
        Haptics.success()
        model.announce(String(localized: model.nest.nest.stage.title))
        try? await Task.sleep(for: .seconds(5))
        justHatched = false
        model.gems.celebrate(after: .seconds(0.5))
    }
}

// MARK: - Textes de chaque étape

private extension Nest.Stage {
    var title: LocalizedStringResource {
        switch self {
        case .egg(0): "Chut, il dort"
        case .egg(1): "Oh ! Il a bougé"
        case .egg: "Il te regarde !"
        case .ready: "C'est le moment !"
        case .hatched: "Il est né !"
        }
    }
    var story: LocalizedStringResource {
        switch self {
        case .egg(0): "Parle de moi à 3 proches pour le faire éclore."
        case .egg(1): "La coquille se fend. Encore 2 proches."
        case .egg: "Plus qu'un proche, et il sort."
        case .ready: "Touche l'œuf pour l'aider à sortir."
        case .hatched: "C'est grâce à toi. Fais-lui des câlins, il adore ça."
        }
    }
    var cardText: LocalizedStringResource {
        switch self {
        case .ready: "Il va éclore. Viens vite !"
        case .hatched: "Il attend tes câlins."
        case .egg: story
        }
    }
}

#Preview("Nid") { NavigationStack { NestView() }.environment(AppModel.shared) }
