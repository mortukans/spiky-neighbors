import SwiftUI

// Small pieces of the play screen, the hint card and the "Out of hints" panel: paper buttons, pills, badges,
// outlined titles, Bramble's speech bubble. Colours come from tokens.json ("color" block) through Theme.

extension Theme {
    /// A colour of the "color" block of tokens.json, for example `playColor("ink")`.
    func playColor(_ name: String) -> Color {
        return color(path: "color.\(name)") ?? Color(uiColor: PlayTone.fallback(name))
    }

    /// tokens.json "font": display (Grandstander 900), displayBold (800), body (Nunito 700), bodyBold (900).
    func playFont(_ name: String, size: CGFloat) -> Font {
        if let file = string("font.\(name)"), let postScript = FontRegistry.postScriptName(file: file) {
            return Font.custom(postScript, size: size)
        }
        return Font.system(size: size, weight: name.hasPrefix("body") ? .bold : .black, design: .rounded)
    }
}

enum PlayTone {
    static func fallback(_ name: String) -> UIColor {
        switch name {
        case "ink": return UIColor(hex: 0x43261A)
        case "inkSoft": return UIColor(hex: 0x7A5743)
        case "paper": return UIColor(hex: 0xFFF7E6)
        case "paper2": return UIColor(hex: 0xFCE9C8)
        case "green": return UIColor(hex: 0x45A033)
        case "greenHi": return UIColor(hex: 0x7DD456)
        case "greenLip": return UIColor(hex: 0x2A6B22)
        case "honey": return UIColor(hex: 0xFFB52E)
        case "honeyHi": return UIColor(hex: 0xFFD766)
        case "honeyLip": return UIColor(hex: 0xC97A0A)
        case "coral": return UIColor(hex: 0xFF6B6B)
        case "coralLip": return UIColor(hex: 0xBF3547)
        case "wood": return UIColor(hex: 0xB9773F)
        case "woodDark": return UIColor(hex: 0x7E4A24)
        default: return .white
        }
    }

    /// Paper surfaces of the prototype: #FFFDF6 to #FBE6C2 with a #C99C66 lip.
    static let paperTop = Color(uiColor: UIColor(hex: 0xFFFDF6))
    static let paperBottom = Color(uiColor: UIColor(hex: 0xFBE6C2))
    static let lip = Color(uiColor: UIColor(hex: 0xC99C66))
    static let shade = Color(red: 0.2, green: 0.06, blue: 0.12)
    static let badge = Color(uiColor: UIColor(hex: 0xC2313F))
    static let badgeLip = Color(uiColor: UIColor(hex: 0x7C1624))
    static let modeWell = Color(uiColor: UIColor(hex: 0x6A3F24))
    static let modeText = Color(uiColor: UIColor(hex: 0xFFE9CB))
    static let ruleGreen = Color(uiColor: UIColor(hex: 0x35802A))
}

/// The paper surface with its lip, used by buttons, pills and tools.
struct PaperSurface<S: InsettableShape>: View {
    let shape: S
    var lip: CGFloat = 4
    var isDown = false

    var body: some View {
        shape
            .fill(LinearGradient(colors: [PlayTone.paperTop, PlayTone.paperBottom], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) {
                shape.inset(by: 1).stroke(Color.white.opacity(0.9), lineWidth: 1.5).mask(
                    LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .center)
                )
            }
            .background(shape.fill(PlayTone.lip).offset(y: isDown ? 1 : lip))
            .shadow(color: PlayTone.shade.opacity(0.28), radius: 6, y: isDown ? 2 : lip + 3)
    }
}

/// Paper buttons sink 4 pt onto their lip when pressed (80 ms), with the button sound and a light tap.
struct PaperButtonStyle: ButtonStyle {
    var radius: CGFloat = 17
    var lip: CGFloat = 4

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed
        return configuration.label
            .background(PaperSurface(shape: RoundedRectangle(cornerRadius: radius, style: .continuous), lip: lip, isDown: isDown))
            .offset(y: isDown ? lip - 1 : 0)
            .scaleEffect(isDown ? 0.985 : 1)
            .animation(.easeOut(duration: 0.08), value: isDown)
            .contentShape(Rectangle())
    }
}

/// Green, honey or coral chunky buttons of the panels.
struct ChunkyButtonStyle: ButtonStyle {
    enum Tone {
        case green, honey, coral
    }

    @Environment(\.theme) private var theme
    var tone: Tone = .green
    var height: CGFloat = 58

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed
        let names: (String, String, String)
        switch tone {
        case .green: names = ("greenHi", "green", "greenLip")
        case .honey: names = ("honeyHi", "honey", "honeyLip")
        case .coral: names = ("coralHi", "coral", "coralLip")
        }
        let shape = RoundedRectangle(cornerRadius: height * 0.38, style: .continuous)
        return configuration.label
            .font(theme.playFont("display", size: height * 0.4))
            .foregroundStyle(tone == .honey ? theme.playColor("ink") : Color.white)
            .shadow(color: tone == .honey ? .clear : theme.playColor(names.2).opacity(0.8), radius: 0, y: 2)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(
                shape
                    .fill(LinearGradient(colors: [theme.playColor(names.0), theme.playColor(names.1)], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        Capsule().fill(Color.white.opacity(0.3)).frame(height: height * 0.14)
                            .padding(.horizontal, height * 0.32).padding(.top, height * 0.08)
                    }
            )
            .offset(y: isDown ? 4 : 0)
            .background(shape.fill(theme.playColor(names.2)).offset(y: 6))
            .padding(.bottom, 6)
            .scaleEffect(isDown ? 0.985 : 1)
            .animation(.easeOut(duration: 0.08), value: isDown)
            .contentShape(Rectangle())
    }
}

/// Capsule with a paper surface, for hearts, hedgehogs left and Coins.
struct PaperPill<Content: View>: View {
    var height: CGFloat = 44
    let content: () -> Content

    init(height: CGFloat = 44, @ViewBuilder content: @escaping () -> Content) {
        self.height = height
        self.content = content
    }

    var body: some View {
        content()
            .padding(.horizontal, height * 0.22)
            .frame(height: height)
            .background(PaperSurface(shape: Capsule(), lip: 3))
    }
}

/// The red number on the Hint and Sniff tools. "+" when none are left.
struct CountBadge: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(theme.playFont("display", size: 14))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(minWidth: 25, minHeight: 25)
            .background(Capsule().fill(PlayTone.badge))
            .overlay(Capsule().stroke(Color.white, lineWidth: 2.5))
    }
}

/// White display text with a dark ink outline, like the titles over the scene pictures.
struct OutlinedTitle: View {
    @Environment(\.theme) private var theme
    let text: String
    var size: CGFloat = 24

    var body: some View {
        Text(text)
            .font(theme.playFont("display", size: size))
            .foregroundStyle(.white)
            .shadow(color: theme.playColor("ink"), radius: 0, x: 0, y: 2)
            .shadow(color: theme.playColor("ink").opacity(0.9), radius: 2.5)
            .shadow(color: theme.playColor("ink").opacity(0.7), radius: 3.5)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// Bramble's words. The tail points down at Bramble, or left on short phones where the bubble sits beside him.
struct PlaySpeechBubble: View {
    @Environment(\.theme) private var theme
    let text: String
    var pointsLeft = false
    var size: CGFloat = 15

    var body: some View {
        Text(text)
            .font(theme.playFont("displayBold", size: size))
            .foregroundStyle(theme.playColor("ink"))
            .multilineTextAlignment(.center)
            .lineSpacing(-1)
            .padding(.horizontal, size * 0.85)
            .padding(.vertical, size * 0.55)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(PlayTone.paperTop)
                    .overlay(alignment: pointsLeft ? .leading : .bottom) {
                        Rectangle()
                            .fill(PlayTone.paperTop)
                            .frame(width: 14, height: 14)
                            .rotationEffect(.degrees(45))
                            .offset(x: pointsLeft ? -5 : 0, y: pointsLeft ? 0 : 6)
                    }
                    .shadow(color: PlayTone.shade.opacity(0.28), radius: 5, y: 4)
            )
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Cream panel with a wooden lip, for the hint card and the "Out of hints" panel.
struct PaperPanel: ViewModifier {
    var radius: CGFloat = 28

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return content
            .background(
                shape
                    .fill(LinearGradient(colors: [Color(uiColor: UIColor(hex: 0xFFFBF0)), Color(uiColor: UIColor(hex: 0xFCEBCF))], startPoint: .top, endPoint: .bottom))
                    .overlay(shape.inset(by: 7).stroke(Color(uiColor: UIColor(hex: 0xF1D9B1)), lineWidth: 2))
                    .background(shape.fill(Color(uiColor: UIColor(hex: 0xC48B52))).offset(y: 7))
                    .shadow(color: PlayTone.shade.opacity(0.35), radius: 14, y: 12)
            )
    }
}

extension View {
    func paperPanel(radius: CGFloat = 28) -> some View {
        modifier(PaperPanel(radius: radius))
    }
}

/// The wooden sign over a panel ("Out of hints").
struct PlayWoodSign: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(theme.playColor("honeyHi")).frame(width: 9, height: 9)
            Text(text)
                .font(theme.playFont("display", size: 25))
                .foregroundStyle(.white)
                .shadow(color: theme.playColor("woodDark"), radius: 0, y: 2)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Circle().fill(theme.playColor("honeyHi")).frame(width: 9, height: 9)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(uiColor: UIColor(hex: 0xD99A5C)), theme.playColor("wood")], startPoint: .top, endPoint: .bottom))
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.playColor("woodDark")).offset(y: 5))
                .shadow(color: PlayTone.shade.opacity(0.3), radius: 5, y: 6)
        )
    }
}

/// Layout numbers of the play screen. Phones under 740 pt use the compact sizes of `.short` in style.css.
struct PlayMetrics {
    let isCompact: Bool

    init(screenHeight: CGFloat) {
        isCompact = screenHeight < 740
    }

    var header: CGFloat { return isCompact ? 48 : 56 }
    var hud: CGFloat { return isCompact ? 62 : 96 }
    var pill: CGFloat { return isCompact ? 38 : 44 }
    var heart: CGFloat { return isCompact ? 25 : 29 }
    var peek: CGFloat { return isCompact ? 104 : 136 }
    var rules: CGFloat { return isCompact ? 30 : 34 }
    var tools: CGFloat { return isCompact ? 64 : 74 }
    var toolIcon: CGFloat { return isCompact ? 38 : 48 }
    var title: CGFloat { return isCompact ? 21 : 24 }
    /// Room the board must leave for the rule line, the tools and the gaps between them.
    var belowBoard: CGFloat { return rules + tools + (isCompact ? 18 : 30) }
}
