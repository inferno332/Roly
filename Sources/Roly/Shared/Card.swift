// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RolyArt

extension EnvironmentValues {
    /// The surface of the page on screen, so cards and bars can match it.
    @Entry var paper: Color = .clear
    /// The page's own colour, for the few marks that belong to the page: progress and success.
    @Entry var pageTint: Color = .brand
}

/// Warm Tactile Studio Paper corner tokens — soft print-sheet radii with zero glass/glow slop.
enum Radius {
    static let badge: CGFloat = 3.5
    static let control: CGFloat = 5
    static let card: CGFloat = 8
    static let tab: CGFloat = 6
}

/// Warm archival studio cotton paper palette: 300gsm cold-press cotton (#ECE6DA) in light mode,
/// matte Charcoal Cotton Rag (#22201D) in dark mode — calibrated 1:1 to `CottonStudioArt` margins.
enum Surface {
    static func page(_ scheme: ColorScheme) -> Color {
        CottonStudioArt.paperColor(scheme)
    }

    static func tabRail(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(.sRGB, red: 0.102, green: 0.096, blue: 0.088, opacity: 1)
            : Color(.sRGB, red: 0.882, green: 0.858, blue: 0.808, opacity: 1)
    }

    static func card(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(.sRGB, red: 0.165, green: 0.156, blue: 0.143, opacity: 1)
            : Color(.sRGB, red: 0.962, green: 0.945, blue: 0.908, opacity: 1)
    }

    static func ink(_ scheme: ColorScheme) -> Color { inkTone(scheme) }

    static func muted(_ scheme: ColorScheme) -> Color { Tone.muted(scheme) }

    static func hairline(_ scheme: ColorScheme) -> Color {
        line(scheme, light: 0.095, dark: 0.13, strong: 0.45)
    }

    static func edge(_ scheme: ColorScheme) -> Color {
        line(scheme, light: 0.12, dark: 0.16, strong: 0.50)
    }

    static func strongEdge(_ scheme: ColorScheme) -> Color {
        line(scheme, light: 0.30, dark: 0.26, strong: 0.70)
    }

    /// The outline of something to click or type in: `usual`, or a line nobody can miss with Increase Contrast.
    static func controlEdge(_ usual: Color, _ scheme: ColorScheme) -> Color {
        DisplayContrast.shared.isIncreased ? ink(scheme).opacity(0.85) : usual
    }

    static func rim(_ scheme: ColorScheme) -> Color {
        ink(scheme).opacity(scheme == .dark ? 0.24 : 0.07)
    }

    /// The slightly darker ground of a strip along the edge of a page or panel.
    static func strip(_ scheme: ColorScheme) -> Color {
        .black.opacity(scheme == .dark ? 0.16 : 0.032)
    }

    /// The still darker ground of the bar with the tabs.
    static func topBar(_ scheme: ColorScheme) -> Color {
        .black.opacity(scheme == .dark ? 0.24 : 0.042)
    }

    /// Lifts the paper of a popover a tone above the page it lies on.
    static func popoverSheen(_ scheme: ColorScheme) -> Color {
        .white.opacity(scheme == .dark ? 0.06 : 0.5)
    }

    /// The groove a segmented control lies in.
    static func groove(_ scheme: ColorScheme) -> Color {
        tabRail(scheme).opacity(scheme == .dark ? 0.9 : 0.72)
    }

    static func tintWash(_ color: Color, _ scheme: ColorScheme) -> Color {
        color.opacity(scheme == .dark ? 0.16 : 0.11)
    }

    static func warn(_ scheme: ColorScheme) -> Color { warnTone(scheme) }

    /// Words on a ground of `warn` or `ok`.
    static func warnText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.078, green: 0.071, blue: 0.063) : Color(red: 0.969, green: 0.945, blue: 0.894)
    }

    static func ok(_ scheme: ColorScheme) -> Color { okTone(scheme) }

    /// The tick on a box filled with the page's accent.
    static func check(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? page(scheme) : Color(red: 0.98, green: 0.96, blue: 0.92)
    }

    /// How much still shows of a control that cannot be used: `usual`, or more of it with Increase Contrast.
    static func disabledOpacity(_ usual: Double) -> Double { DisplayContrast.shared.isIncreased ? 0.62 : usual }

    private static let inkTone = Tone(light: (0.114, 0.098, 0.084), dark: (0.945, 0.922, 0.875))
    private static let warnTone = Tone(light: (0.635, 0.228, 0.152), dark: (0.908, 0.492, 0.403))
    private static let okTone = Tone(light: (0.175, 0.409, 0.306), dark: (0.471, 0.722, 0.600))

    private static func line(_ scheme: ColorScheme, light: Double, dark: Double, strong: Double) -> Color {
        ink(scheme).opacity(DisplayContrast.shared.isIncreased ? strong : scheme == .dark ? dark : light)
    }
}

/// Continuous photographic cotton / Charcoal Rag paper backing — zero color-space seam across panes.
struct DotGridBackdrop: View {
    var spacing: CGFloat = 18
    var opacityScale: Double = 1.0

    var body: some View {
        CottonPaperFill()
            .ignoresSafeArea()
    }
}

/// A warm tactile print-sheet container: solid matte paper fill, continuous rounded corners,
/// crisp 1 pt ink border, subtle 1 pt hard bottom press rim, and an optional 2 pt top accent bar.
private struct CardSurface: ViewModifier {
    let radius: CGFloat
    let accent: Color?
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let border = accent ?? Surface.hairline(scheme)
        content.background {
            ZStack(alignment: .top) {
                shape.fill(Surface.rim(scheme)).offset(y: 1)
                shape.fill(Surface.card(scheme))
                shape.strokeBorder(border.opacity(accent != nil ? 0.85 : 1.0), lineWidth: 1)
                if let accent {
                    Rectangle().fill(accent).frame(height: 2).clipShape(shape)
                }
            }
        }
    }
}

/// The ground of a small stamp: its own tint on plain paper, so the words read the same on a row that is lit or chosen.
private struct StampGround: ViewModifier {
    let tint: Color
    let edge: Double
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.badge, style: .continuous)
        content.background {
            shape.fill(Surface.page(scheme))
                .overlay { shape.fill(Surface.tintWash(tint, scheme)) }
                .overlay { shape.strokeBorder(tint.opacity(DisplayContrast.shared.isIncreased ? 1 : edge), lineWidth: 1) }
        }
    }
}

/// A scene laid into the page: crisp softly rounded ink frame, no blur or shadow.
private struct SceneSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        content
            .clipShape(shape)
            .overlay { shape.strokeBorder(Surface.strongEdge(scheme), lineWidth: 1.2) }
    }
}

extension View {
    /// Applies the unified photographic cold-press cotton / Charcoal Rag sheet across auxiliary windows and sheets.
    func cottonSheetBackground() -> some View {
        background { CottonPaperFill().ignoresSafeArea() }
    }

    /// Frames an illustrated scene on the page.
    func sceneSurface() -> some View { modifier(SceneSurface()) }

    /// Lays the view on an archival index card.
    func paperSheet(radius: CGFloat = Radius.card, accent: Color? = nil) -> some View { modifier(CardSurface(radius: radius, accent: accent)) }

    /// Lays the words of a stamp on their own tint. `edge` is how strong its outline is.
    func stampGround(_ tint: Color, edge: Double = 0.65) -> some View { modifier(StampGround(tint: tint, edge: edge)) }

    func cardBackground(accent: Color? = nil) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).paperSheet(accent: accent)
    }
}
