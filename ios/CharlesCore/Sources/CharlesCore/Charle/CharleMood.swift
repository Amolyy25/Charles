import Foundation

/// Humeur de Charle. Indépendante du rendu : l'avatar natif SwiftUI et un futur avatar Rive la consomment tels quels.
public enum CharleMood: String, CaseIterable, Sendable {
    case idle, happy, thinking, alert, protecting, sleeping, celebrating, sad
}

/// Réglage utilisateur : « Charle discret » réduit les bulles au minimum, « Cacher Charle » le retire de l'app.
public enum CharleMode: String, CaseIterable, Sendable {
    case normal, discreet, hidden
}
