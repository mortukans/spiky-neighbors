import SwiftUI
import UIKit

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

extension Theme {
    /// The dark plum layer behind panels: 62 % behind most of them, 72 % behind the win panel (style.css).
    func scrim(isWin: Bool = false) -> Color {
        return paint("scrim").opacity(isWin ? 0.72 : 0.62)
    }
}

/// Reduce Motion of iOS or "Less motion" in Settings (R01 B-032). Set once in SpikyRootView.
private struct SpikyCalmKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var spikyCalm: Bool {
        get { return self[SpikyCalmKey.self] }
        set { self[SpikyCalmKey.self] = newValue }
    }
}

/// Shades of wood and paper that only style.css names (.sign, .panel, .seg), not tokens.json.
enum SpikyShade {
    static func hex(_ value: UInt32) -> Color {
        return Color(uiColor: UIColor(hex: value))
    }

    static let signTop = hex(0xC98B52)
    static let signBottom = hex(0x955B30)
    static let signLip = hex(0x6A3C1C)
    static let signText = hex(0x54300F)
    static let grain = hex(0x50230A)
    static let paperTop = hex(0xFFFDF6)
    static let panelLine = hex(0xE8C795)
    static let panelLip = hex(0xB07B45)
    static let cardLip = hex(0xC99C66)
    static let track = hex(0x6A3F24)
    static let honeyTop = hex(0xFFE79E)
    static let honeyFace = hex(0xFFC043)
}

/// Phones like the iPhone SE (667 pt) get the smaller sizes of `.short` in style.css.
@MainActor
enum SpikyPhone {
    static var isShort: Bool {
        return UIScreen.main.bounds.height < 700
    }
}

/// Numbers with the phone's own separators (SN-UI-005): 1,240 or 1 240 or 1.240.
extension Int {
    var spikyFormatted: String {
        return formatted(.number)
    }
}
