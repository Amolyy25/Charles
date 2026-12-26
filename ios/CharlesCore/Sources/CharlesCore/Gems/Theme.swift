import Foundation

/// Couleur sRVB, sans dépendance d'interface.
public struct RGB: Equatable, Sendable {
    public let red, green, blue: Double

    public init(_ hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    init(red: Double, green: Double, blue: Double) { self.red = red; self.green = green; self.blue = blue }

    public func mixed(with other: RGB, _ amount: Double) -> RGB {
        RGB(red: red + (other.red - red) * amount, green: green + (other.green - green) * amount,
            blue: blue + (other.blue - blue) * amount)
    }

    /// Rapport de contraste WCAG 2 (1 à 21).
    public func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
    private var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    static let white = RGB(0xFFFFFF), black = RGB(0x000000)
}

/// Une couleur dans ses quatre situations : clair / sombre, contraste normal / renforcé.
public struct Tone: Equatable, Sendable {
    public let light, dark, lightHC, darkHC: RGB

    public init(light: UInt32, dark: UInt32, lightHC: UInt32, darkHC: UInt32) {
        self.init(light: RGB(light), dark: RGB(dark), lightHC: RGB(lightHC), darkHC: RGB(darkHC))
    }
    init(light: RGB, dark: RGB, lightHC: RGB, darkHC: RGB) {
        self.light = light; self.dark = dark; self.lightHC = lightHC; self.darkHC = darkHC
    }

    /// Texte ou élément au premier plan : le contraste renforcé l'éloigne du fond.
    static func ink(_ light: RGB, _ dark: RGB) -> Tone {
        Tone(light: light, dark: dark, lightHC: light.mixed(with: .black, 0.3), darkHC: dark.mixed(with: .white, 0.4))
    }
    /// Fond : le contraste renforcé le rapproche du blanc ou du noir.
    static func paper(_ light: RGB, _ dark: RGB) -> Tone {
        Tone(light: light, dark: dark, lightHC: light.mixed(with: .white, 0.6), darkHC: dark.mixed(with: .black, 0.35))
    }

    // Couleurs de sens : les mêmes dans tous les thèmes. « Dangereux » ne change jamais de couleur.
    public static let safe = Tone(light: 0x17703A, dark: 0x5DD68A, lightHC: 0x0E5228, darkHC: 0x8CF0B0)
    public static let safeEdge = Tone(light: 0x0D4A25, dark: 0x359A5B, lightHC: 0x083518, darkHC: 0x55C27E)
    public static let warning = Tone(light: 0x8F5200, dark: 0xFFB454, lightHC: 0x6B3D00, darkHC: 0xFFCF8A)
    public static let danger = Tone(light: 0xB3261E, dark: 0xFF8A80, lightHC: 0x8C1912, darkHC: 0xFFB3AD)
    public static let neutral = Tone(light: 0x566074, dark: 0xB0B8C6, lightHC: 0x3A4254, darkHC: 0xD2D8E2)
    public static let onAccent = Tone(light: 0xFFFFFF, dark: 0x0B1220, lightHC: 0xFFFFFF, darkHC: 0x000000)
}

/// Dessin des lettres du texte courant : toujours la police système, pour garder graisses et Dynamic Type.
public enum TextDesign: Sendable { case standard, rounded, serif, monospaced }

/// Tout ce qu'une gemme change dans l'app. Chaque texte reste ≥ 4,5:1 sur chaque fond (vérifié par `ThemeTests`).
public struct Theme: Equatable, Sendable {
    public let accent, accentEdge, secondaryText: Tone
    public let background, backgroundGlow, card: Tone
    public let text: TextDesign
    /// Nom PostScript d'une police livrée avec iOS, pour les grands titres.
    public let displayFont: String

    /// Le thème d'origine : crème le jour, prune la nuit, comme Charle.
    public static let original = Theme(
        accent: Tone(light: 0x0B57D0, dark: 0x8AB4FF, lightHC: 0x083E96, darkHC: 0xB5CFFF),
        accentEdge: Tone(light: 0x07388A, dark: 0x4A78C8, lightHC: 0x052862, darkHC: 0x7CA3E6),
        secondaryText: Tone(light: 0x4F4240, dark: 0xCABDC6, lightHC: 0x382D2B, darkHC: 0xE6DCE2),
        background: Tone(light: 0xF4EADD, dark: 0x211C28, lightHC: 0xFAF5EE, darkHC: 0x16121C),
        backgroundGlow: Tone(light: 0xFCE3CC, dark: 0x43303C, lightHC: 0xFAF5EE, darkHC: 0x16121C),
        card: Tone(light: 0xFFFAF3, dark: 0x302936, lightHC: 0xFFFDFA, darkHC: 0x241E2B),
        text: .standard, displayFont: "Optima-Bold")
}

extension Theme {
    /// Chaque paire est (clair, sombre) ; tranche, texte secondaire et contraste renforcé en découlent.
    fileprivate init(accent: (UInt32, UInt32), background: (UInt32, UInt32), glow: (UInt32, UInt32), card: (UInt32, UInt32),
                     text: TextDesign, displayFont: String) {
        let (light, dark) = (RGB(accent.0), RGB(accent.1))
        self.init(accent: .ink(light, dark),
                  accentEdge: .ink(light.mixed(with: .black, 0.38), dark.mixed(with: .black, 0.38)),
                  secondaryText: .ink(light.mixed(with: RGB(0x444048), 0.75), dark.mixed(with: RGB(0xC8C2C8), 0.75)),
                  background: .paper(RGB(background.0), RGB(background.1)),
                  backgroundGlow: .paper(RGB(glow.0), RGB(glow.1)),
                  card: .paper(RGB(card.0), RGB(card.1)),
                  text: text, displayFont: displayFont)
    }
}

extension Gem {
    // Ni rouge, ni orange, ni vert en couleur d'accent : ces teintes sont réservées aux verdicts.
    public var theme: Theme {
        switch self {
        case .roseQuartz:
            Theme(accent: (0xA8286F, 0xFF9CCB), background: (0xF9E6EC, 0x2A1A24), glow: (0xFED4E1, 0x5A2B45), card: (0xFFF7F9, 0x3A2632),
                  text: .rounded, displayFont: "ArialRoundedMTBold")
        case .topaz:
            Theme(accent: (0x07609A, 0x7CCBFF), background: (0xE2F0F9, 0x0F2130), glow: (0xC0E4FA, 0x164264), card: (0xF7FCFF, 0x1B3142),
                  text: .standard, displayFont: "AvenirNext-Heavy")
        case .amethyst:
            Theme(accent: (0x6A35B5, 0xC9A6FF), background: (0xEFE6F9, 0x20162F), glow: (0xE7D9F8, 0x46296E), card: (0xFBF7FF, 0x2F2342),
                  text: .serif, displayFont: "Georgia-Bold")
        case .turquoise:
            Theme(accent: (0x00656F, 0x5FDDE3), background: (0xDDF1EF, 0x0B2427), glow: (0xB5E9E6, 0x0F464C), card: (0xF4FCFB, 0x173439),
                  text: .rounded, displayFont: "Futura-Bold")
        case .opal:
            Theme(accent: (0x4A50AE, 0xB9BDFF), background: (0xF0EFF6, 0x1D1E2B), glow: (0xFAD9E8, 0x25434E), card: (0xFDFCFF, 0x2B2C3D),
                  text: .standard, displayFont: "Cochin-Bold")
        case .lapis:
            Theme(accent: (0x1C3FA6, 0xA3BBFF), background: (0xE4E9F6, 0x0E1738), glow: (0xF3E2B3, 0x2A3A7E), card: (0xF9FAFF, 0x1B2650),
                  text: .serif, displayFont: "Baskerville-Bold")
        case .pearl:
            Theme(accent: (0x665063, 0xE6D3DF), background: (0xF3F0EC, 0x24211F), glow: (0xFFFFFF, 0x453E3B), card: (0xFFFDFB, 0x35302D),
                  text: .serif, displayFont: "HoeflerText-Black")
        case .fluorite:
            Theme(accent: (0x84298F, 0xEDA3F5), background: (0xE4F3EC, 0x172523), glow: (0xE8DAF0, 0x4B2A57), card: (0xF8FDFA, 0x263634),
                  text: .rounded, displayFont: "ChalkboardSE-Bold")
        case .amber:  // brun et miel, jamais l'orange des alertes
            Theme(accent: (0x633C1C, 0xF3DDB4), background: (0xF8EDD6, 0x261B12), glow: (0xFFE1A0, 0x553A1C), card: (0xFFFBF1, 0x35281B),
                  text: .rounded, displayFont: "Rockwell-Bold")
        case .obsidian:
            Theme(accent: (0x2C2C36, 0xE9E9F2), background: (0xE6E6EA, 0x0C0C10), glow: (0xDEDEE4, 0x2A2A36), card: (0xF8F8FA, 0x1B1B22),
                  text: .monospaced, displayFont: "Menlo-Bold")
        case .labradorite:
            Theme(accent: (0x29566E, 0x8FD2EA), background: (0xE1E7E9, 0x141D22), glow: (0xD3E1E8, 0x423F2E), card: (0xF6F9FA, 0x222E35),
                  text: .serif, displayFont: "Palatino-Bold")
        case .tanzanite:
            Theme(accent: (0x4430B0, 0xB3A9FF), background: (0xE6E4F8, 0x15123A), glow: (0xDFDCF8, 0x3E2D90), card: (0xF9F8FF, 0x242052),
                  text: .standard, displayFont: "GillSans-Bold")
        case .diamond:
            Theme(accent: (0x0F5679, 0xC8F1FF), background: (0xEEF6FA, 0x0A141C), glow: (0xD3F1FF, 0x1F4255), card: (0xFFFFFF, 0x182630),
                  text: .standard, displayFont: "Didot-Bold")
        }
    }
}
