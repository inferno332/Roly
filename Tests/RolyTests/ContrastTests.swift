// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import Testing
@testable import Roly
@testable import RolyArt

/// Measures the real colours of the app with the formula of WCAG 2.2: 4.5:1 for words, 3:1 for marks.
/// The outlines of controls are quieter than that by choice, and pass it with Increase Contrast.
@MainActor
struct ContrastTests {
    private struct Shade {
        var red, green, blue: Double

        init(_ color: Color, on ground: Shade? = nil, _ scheme: ColorScheme) {
            var environment = EnvironmentValues()
            environment.colorScheme = scheme
            let parts = color.resolve(in: environment)
            let share = Double(parts.opacity)
            red = Double(parts.red) * share + (ground?.red ?? 0) * (1 - share)
            green = Double(parts.green) * share + (ground?.green ?? 0) * (1 - share)
            blue = Double(parts.blue) * share + (ground?.blue ?? 0) * (1 - share)
        }

        init(red: Double, green: Double, blue: Double) { (self.red, self.green, self.blue) = (red, green, blue) }

        private var luminance: Double {
            func linear(_ part: Double) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        func ratio(to other: Shade) -> Double {
            (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05)
        }
    }

    /// Lays `layers` on the page, the last one on top.
    private func ground(_ layers: Color..., scheme: ColorScheme) -> Shade {
        layers.reduce(Shade(Surface.page(scheme), scheme)) { Shade($1, on: $0, scheme) }
    }

    /// Runs `body` as if Increase Contrast was on. Nothing else runs on the main actor meanwhile.
    private func withMoreContrast(_ body: () -> Void) {
        DisplayContrast.shared.isIncreased = true
        defer { DisplayContrast.shared.isIncreased = false }
        body()
    }

    private func expect(_ color: Color, on grounds: [String: Shade], atLeast least: Double, _ name: String, _ scheme: ColorScheme) {
        for (place, ground) in grounds {
            let ratio = Shade(color, on: ground, scheme).ratio(to: ground)
            #expect(ratio >= least, "\(name) on \(place), \(scheme): \(ratio)")
        }
    }

    /// Every ground that rows and bars put behind their words.
    private func grounds(_ scheme: ColorScheme) -> [String: Shade] {
        [
            "page": ground(scheme: scheme),
            "card": ground(Surface.card(scheme), scheme: scheme),
            "strip": ground(Surface.strip(scheme), scheme: scheme),
            "popover": ground(Surface.popoverSheen(scheme), scheme: scheme),
            "hovered row": ground(Surface.ink(scheme).opacity(0.045), scheme: scheme),
            "chosen row": ground(Surface.tintWash(.brand, scheme), scheme: scheme),
        ]
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func wordsCanBeRead(_ scheme: ColorScheme) {
        let badge = Surface.ink(scheme).opacity(0.08)
        let deeper = [
            "top bar": ground(Surface.topBar(scheme), scheme: scheme),
            "badge in the top bar": ground(Surface.topBar(scheme), badge, scheme: scheme),
            "groove": ground(Surface.groove(scheme), scheme: scheme),
            "badge in a groove": ground(Surface.groove(scheme), badge, scheme: scheme),
            "lit row": ground(Surface.ink(scheme).opacity(0.09), scheme: scheme),
        ]
        for (name, color) in ["ink": Surface.ink(scheme), "muted": Surface.muted(scheme), "mutedInk": .mutedInk] {
            expect(color, on: grounds(scheme).merging(deeper) { $1 }, atLeast: 4.5, name, scheme)
        }
        for (name, color) in ["warn": Surface.warn(scheme), "ok": Surface.ok(scheme)] {
            expect(color, on: grounds(scheme), atLeast: 4.5, name, scheme)
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func stampsAndFilledButtonsCanBeRead(_ scheme: ColorScheme) {
        for (name, tint) in ["warn": Surface.warn(scheme), "ok": Surface.ok(scheme), "muted": Surface.muted(scheme), "updates": Page.updates.accent(scheme)] {
            expect(tint, on: ["its stamp": ground(Surface.tintWash(tint, scheme), scheme: scheme)], atLeast: 4.5, name, scheme)
        }
        expect(Surface.warnText(scheme), on: ["warn": ground(Surface.warn(scheme), scheme: scheme)], atLeast: 4.5, "warnText", scheme)
        // Pressed, the main button is at its palest.
        expect(Surface.page(scheme), on: ["main button": ground(Surface.ink(scheme).opacity(0.8), scheme: scheme)], atLeast: 4.5, "page", scheme)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func pagesThatWriteWithTheirAccentCanBeRead(_ scheme: ColorScheme) {
        for page in [Page.status, .clean, .disk, .history, .updates] {
            expect(page.accent(scheme), on: ["page": ground(scheme: scheme)], atLeast: 4.5, page.rawValue, scheme)
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func marksCanBeSeen(_ scheme: ColorScheme) {
        let page = ground(scheme: scheme), card = ground(Surface.card(scheme), scheme: scheme)
        for item in Page.allCases {
            let accent = item.accent(scheme)
            expect(accent, on: ["page": page, "card": card, "top bar": ground(Surface.topBar(scheme), scheme: scheme)], atLeast: 3, item.rawValue, scheme)
            expect(Surface.check(scheme), on: ["\(item.rawValue) box": ground(accent, scheme: scheme)], atLeast: 3, "check", scheme)
        }
        for (name, color) in ["blue": Color.softBlue, "teal": .softTeal, "violet": .softViolet, "rose": .softRose, "green": .softGreen] {
            expect(color, on: ["its badge": ground(Surface.tintWash(color, scheme), scheme: scheme)], atLeast: 3, name, scheme)
        }
        expect(Surface.warnText(scheme), on: ["a switch that is on": ground(Surface.ok(scheme), scheme: scheme)], atLeast: 3, "thumb", scheme)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func increasedContrastIsStronger(_ scheme: ColorScheme) {
        let usual = Shade(Surface.hairline(scheme), on: ground(scheme: scheme), scheme).ratio(to: ground(scheme: scheme))
        withMoreContrast {
            let sheets = ["page": ground(scheme: scheme), "card": ground(Surface.card(scheme), scheme: scheme)]
            for (name, color) in ["ink": Surface.ink(scheme), "muted": Surface.muted(scheme), "warn": Surface.warn(scheme), "ok": Surface.ok(scheme), "brand": .brand] {
                expect(color, on: sheets, atLeast: 7, name, scheme)
            }
            let controls = sheets.merging(["groove": ground(Surface.groove(scheme), scheme: scheme)]) { $1 }
            expect(Surface.controlEdge(.clear, scheme), on: controls, atLeast: 4.5, "outline", scheme)
            expect(Surface.hairline(scheme), on: sheets, atLeast: usual * 1.5, "hairline", scheme)
        }
        #expect(!DisplayContrast.shared.isIncreased)
    }

    /// GitHub's Intel Macs are virtual and have no graphics chip that Metal knows. macOS then ends the whole test run.
    private nonisolated static let canDraw: Bool = {
        #if arch(x86_64)
        var isVirtual: Int32 = 0, size = MemoryLayout<Int32>.size
        return sysctlbyname("kern.hv_vmm_present", &isVirtual, &size, nil, 0) != 0 || isVirtual == 0
        #else
        return true
        #endif
    }()

    /// The name and size of a folder or app stand on coloured paper, also while the pointer lifts it.
    @Test(.enabled(if: canDraw), arguments: [ColorScheme.light, .dark], [false, true])
    func labelsOnThePaperMapsCanBeRead(_ scheme: ColorScheme, isLifted: Bool) throws {
        let colors = (0..<6).map { CottonCenoteStage.mineralColor(rank: $0, dark: scheme == .dark) } + [.gray, .clear]
        for (rank, color) in colors.enumerated() {
            let paper = try #require(shadeOfPiece(PaperPiece(color: color, seed: 5, isLifted: isLifted).environment(\.colorScheme, scheme)))
            let ratio = Shade(Surface.ink(scheme), on: paper, scheme).ratio(to: paper)
            #expect(ratio >= 4.5, "piece \(rank), \(scheme), lifted \(isLifted): \(ratio)")
        }
    }

    /// The average of the corner that holds the label. The grain of the paper is finer than a letter.
    private func shadeOfPiece(_ piece: some View) -> Shade? {
        let renderer = ImageRenderer(content: piece.frame(width: 200, height: 120))
        renderer.scale = 1
        guard let image = renderer.cgImage, let label = image.cropping(to: CGRect(x: 12, y: 12, width: 120, height: 50)),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .high
        context?.draw(label, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Shade(red: Double(pixel[0]) / 255, green: Double(pixel[1]) / 255, blue: Double(pixel[2]) / 255)
    }
}
