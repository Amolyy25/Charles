// Généré par ios/Mascot/build.mjs : ne pas modifier à la main.
import CoreGraphics

/// Les pièces du dessin de Charle (images `Charle/<nom>`) et leur place dans son espace de 200 × 200.
enum CharlePart: String {
    case shadow, tail, torso, leg, mitt, palm, chin, ear, earSad, face, hair, blush, brow, eyeWhite, pupil, eyeRing, lidStern, lidSad, eyeJoy, eyeSleep, nose, mouthSmile, mouthPout, mouthOh, mouthJoy, curl, arms, shield, egg, eggTop, eggBottom, eggInside, nest, tick, question, zed, heart, star, tear

    var box: CGRect {
        switch self {
        case .shadow: CGRect(x: 18, y: 184, width: 164, height: 15)
        case .tail: CGRect(x: 14, y: 131, width: 60, height: 63)
        case .torso: CGRect(x: 44, y: 105, width: 112, height: 91)
        case .leg: CGRect(x: 60, y: 125, width: 42, height: 72)
        case .mitt: CGRect(x: 48, y: 112, width: 38, height: 39)
        case .palm: CGRect(x: 48, y: 112, width: 38, height: 39)
        case .chin: CGRect(x: 103, y: 100, width: 44, height: 56)
        case .ear: CGRect(x: 21, y: 8, width: 70, height: 80)
        case .earSad: CGRect(x: 10, y: 38, width: 66, height: 58)
        case .face: CGRect(x: 20, y: 19, width: 160, height: 107)
        case .hair: CGRect(x: 79, y: 12, width: 43, height: 31)
        case .blush: CGRect(x: 50, y: 94, width: 24, height: 16)
        case .brow: CGRect(x: 62, y: 51, width: 26, height: 16)
        case .eyeWhite: CGRect(x: -17, y: -19, width: 34, height: 38)
        case .pupil: CGRect(x: -12, y: -15, width: 24, height: 30)
        case .eyeRing: CGRect(x: -17, y: -19, width: 34, height: 38)
        case .lidStern: CGRect(x: -21, y: -21, width: 42, height: 24)
        case .lidSad: CGRect(x: -21, y: -22, width: 42, height: 24)
        case .eyeJoy: CGRect(x: -19, y: -12, width: 38, height: 20)
        case .eyeSleep: CGRect(x: -19, y: -8, width: 38, height: 20)
        case .nose: CGRect(x: 91, y: 86, width: 18, height: 14)
        case .mouthSmile: CGRect(x: 87, y: 96, width: 26, height: 14)
        case .mouthPout: CGRect(x: 89, y: 98, width: 22, height: 12)
        case .mouthOh: CGRect(x: 92, y: 97, width: 16, height: 18)
        case .mouthJoy: CGRect(x: 84, y: 96, width: 32, height: 28)
        case .curl: CGRect(x: 13, y: 128, width: 174, height: 68)
        case .arms: CGRect(x: 50, y: 154, width: 100, height: 43)
        case .shield: CGRect(x: 73, y: 130, width: 54, height: 63)
        case .egg: CGRect(x: 42, y: 43, width: 116, height: 153)
        case .eggTop: CGRect(x: 42, y: 43, width: 116, height: 86)
        case .eggBottom: CGRect(x: 42, y: 107, width: 116, height: 89)
        case .eggInside: CGRect(x: 44, y: 98, width: 112, height: 44)
        case .nest: CGRect(x: 16, y: 152, width: 168, height: 47)
        case .tick: CGRect(x: -5, y: -9, width: 10, height: 18)
        case .question: CGRect(x: -12, y: -18, width: 24, height: 36)
        case .zed: CGRect(x: -10, y: -10, width: 20, height: 20)
        case .heart: CGRect(x: -10, y: -10, width: 20, height: 20)
        case .star: CGRect(x: -9, y: -9, width: 18, height: 18)
        case .tear: CGRect(x: -5, y: -7, width: 10, height: 14)
        }
    }
}
