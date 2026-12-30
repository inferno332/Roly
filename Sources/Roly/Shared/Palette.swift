// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// One colour of the paper palette in light and dark. With Increase Contrast it moves away from the paper:
/// darker on the light sheet, lighter on the dark one. `ContrastTests` measures all of them.
struct Tone: Sendable {
    typealias Parts = (red: Double, green: Double, blue: Double)
    private let light: Color, dark: Color, strongLight: Color, strongDark: Color
    /// The same tones for a place that does not know whether it is light or dark.
    private let any: Color, strongAny: Color

    init(light: Parts, dark: Parts) {
        let deep: Parts = (light.red * 0.62, light.green * 0.62, light.blue * 0.62)
        let pale: Parts = (dark.red + (1 - dark.red) * 0.4, dark.green + (1 - dark.green) * 0.4, dark.blue + (1 - dark.blue) * 0.4)
        (self.light, self.dark, any) = (Self.color(light), Self.color(dark), Self.adaptive(light, dark))
        (strongLight, strongDark, strongAny) = (Self.color(deep), Self.color(pale), Self.adaptive(deep, pale))
    }

    func callAsFunction(_ scheme: ColorScheme) -> Color {
        let isStrong = DisplayContrast.shared.isIncreased
        return scheme == .dark ? (isStrong ? strongDark : dark) : (isStrong ? strongLight : light)
    }

    var adaptive: Color { DisplayContrast.shared.isIncreased ? strongAny : any }

    private static func color(_ parts: Parts) -> Color {
        Color(.sRGB, red: parts.red, green: parts.green, blue: parts.blue, opacity: 1)
    }

    private static func adaptive(_ light: Parts, _ dark: Parts) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let parts = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: parts.red, green: parts.green, blue: parts.blue, alpha: 1)
        })
    }
}

/// Five quiet archival tones of equal weight for symbols, charts and the disk map.
/// Calibrated to sit warmly on Editorial Ledger newsprint (#E8E1D3) and charcoal (#191816).
extension Color {
    static var softBlue: Color { Tone.softBlue.adaptive }
    static var softTeal: Color { Tone.softTeal.adaptive }
    static var softViolet: Color { Tone.softViolet.adaptive }
    static var softRose: Color { Tone.softRose.adaptive }
    static var softGreen: Color { Tone.softGreen.adaptive }

    /// Roly's accent: warm terracotta ink tied directly to Roly's nose and the Ledger stamp.
    static var brand: Color { Tone.brand.adaptive }

    /// For words of less weight, where the system's `.secondary` is too pale on paper.
    static var mutedInk: Color { Tone.muted.adaptive }
}

extension Tone {
    static let softBlue = Tone(light: (0.24, 0.36, 0.56), dark: (0.50, 0.64, 0.84))
    static let softTeal = Tone(light: (0.16, 0.42, 0.39), dark: (0.45, 0.72, 0.66))
    static let softViolet = Tone(light: (0.44, 0.34, 0.54), dark: (0.68, 0.58, 0.78))
    static let softRose = Tone(light: (0.68, 0.28, 0.24), dark: (0.84, 0.46, 0.38))
    static let softGreen = Tone(light: (0.20, 0.43, 0.31), dark: (0.48, 0.72, 0.59))
    static let muted = Tone(light: (0.365, 0.338, 0.295), dark: (0.645, 0.615, 0.565))
    static let brand = Tone(light: (0.69, 0.247, 0.162), dark: (0.84, 0.425, 0.33))
}
