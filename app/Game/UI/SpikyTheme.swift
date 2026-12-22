import SwiftUI

/// Game tokens of tokens.json that the kit's `ThemeColor` does not name: brand colours, type sizes, radii, times.
/// Every Spiky screen reads colours, sizes and radii through these helpers, never as literals.
extension Theme {
    /// A brand colour of `color.*` in tokens.json, for example `theme.paint("honeyLip")`.
    func paint(_ name: String) -> Color {
        return color(path: "color.\(name)") ?? color(.text)
    }

    /// `type.h1`, `type.button` and so on, in points.
    func typeSize(_ name: String) -> CGFloat {
        return CGFloat(number("type.\(name)") ?? 16)
    }

    /// `radius.panel`, `radius.card`, `radius.button`.
    func corner(_ name: String) -> CGFloat {
        return CGFloat(number("radius.\(name)") ?? Double(radius))
    }

    /// `space.s`, `space.m`, `space.screen` ...
    func space(_ name: String) -> CGFloat {
        return CGFloat(number("space.\(name)") ?? 12)
    }

    /// `time.panel`, `time.starGap` ... in seconds (tokens.json stores milliseconds).
    func seconds(_ name: String) -> Double {
        return (number("time.\(name)") ?? 260) / 1000
    }

    /// A font file of the `font` block, for example "displayBold" (Grandstander 800) or "logo" (Titan One).
    func spikyFont(_ key: String, size: CGFloat) -> Font {
        if let file = string("font.\(key)"), let name = FontRegistry.postScriptName(file: file) {
            return Font.custom(name, size: size)
        }
        return Font.system(size: size, weight: .heavy, design: .rounded)
    }

    /// The world colours of a chapter (`world.grandma.ground` ...).
    func world(_ chapter: Chapter, _ name: String) -> Color {
        return color(path: "world.\(chapter.assetName).\(name)") ?? paint("green")
    }
}

/// Numbers with the phone's own separators (SN-UI-005): 1,240 or 1 240 or 1.240.
extension Int {
    var spikyFormatted: String {
        return formatted(.number)
    }
}
