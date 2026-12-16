import CharlesCore
import SwiftUI

/// STUB — non branché. Deuxième implémentation de `CharleAvatar`, pour remplacer le dessin natif par une
/// animation Rive fournie par l'illustrateur, sans toucher au reste de l'app.
///
/// Pour la brancher plus tard (doc officielle : https://rive.app/docs/runtimes/apple/apple,
/// runtime « New Runtime » ; ne pas utiliser les anciens Inputs de state machine) :
///
/// 1. Ajouter le package SPM `https://github.com/rive-app/rive-ios` (produit `RiveRuntime`) dans `project.yml`,
///    puis `xcodegen generate`. Déposer `charle.riv` dans le bundle de l'app.
/// 2. Dans l'éditeur Rive, créer un View Model « Charle » avec ces propriétés (noms = contrat avec l'illustrateur) :
///    - `mood` : Enum (idle, happy, thinking, alert, protecting, sleeping, celebrating, sad), mêmes valeurs que `CharleMood.rawValue`
///    - `gazeX`, `gazeY` : Number, de -1 à 1 (`CharleInput.gaze`)
///    - `tap`, `shake` : Trigger (`CharleInput.tapCount` / `shakeCount`)
///    - `isActive` : Boolean, faux = mettre l'animation en pause (`CharleInput.isActive`)
///    Lier ce View Model à l'artboard : l'état visuel est piloté par ces seules propriétés.
/// 3. Charger : `Worker` → `File(source: .local("charle", Bundle.main), worker:)` → `file.createArtboard()` →
///    `file.createViewModelInstance(.viewModelDefault(from: .artboardDefault(artboard)))` →
///    `artboard.createStateMachine(binding: instance)` → `Rive(file:artboard:stateMachine:)`, affiché par
///    `AsyncRiveUIViewRepresentable`. Conserver `instance` dans un `@State`.
/// 4. Dans `body`, traduire : `instance.setValue(of: EnumProperty(path: "mood"), to: mood.rawValue)`,
///    `NumberProperty(path: "gazeX")` / `"gazeY"` avec `setValue`, et `instance.fire(trigger: TriggerProperty(path: "tap"))`
///    quand `input.tapCount` change (`.onChange`). Les noms exacts des types sont à revérifier dans la doc le jour J.
/// 5. Respecter `accessibilityReduceMotion` : afficher l'état figé de l'humeur (pause de la state machine).
/// 6. Dans `CharleView`, remplacer `typealias Implementation = NativeCharleAvatar` par `RiveCharleView`.
struct RiveCharleView: CharleAvatar {
    let mood: CharleMood
    let input: CharleInput

    init(mood: CharleMood, input: CharleInput) {
        self.mood = mood
        self.input = input
    }

    var body: some View { Color.clear }
}
