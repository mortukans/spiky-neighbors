import SwiftUI

/// Colour = meaning (05-UI-AND-SCREENS-AGENT, component rules): green goes on, honey pays or offers, sky repeats,
/// coral closes or warns, wood goes home, plum belongs to the pass, paper is a quiet round button.
enum SpikyTone: String, CaseIterable {
    case green, honey, coral, sky, plum, wood, paper

    /// Sky, coral, plum and wood are the darker button shades of style.css (.btn.sky ...). The flat colours of
    /// tokens.json are too light under white text: 2.55:1 on sky, 2.78:1 on coral (R01 B-045).
    func face(_ theme: Theme) -> Color {
        switch self {
        case .sky: return SpikyShade.hex(0x2F7FC8)
        case .coral: return SpikyShade.hex(0xD6414F)
        case .plum: return SpikyShade.hex(0x7E53C9)
        case .wood: return SpikyShade.hex(0x9A6237)
        default: return theme.paint(rawValue)
        }
    }

    /// The lighter top third of the face.
    func top(_ theme: Theme) -> Color {
        switch self {
        case .sky: return SpikyShade.hex(0x6CB8F5)
        case .coral: return SpikyShade.hex(0xFF8A80)
        case .plum: return SpikyShade.hex(0xB08BF0)
        case .wood: return SpikyShade.hex(0xC98B52)
        case .paper: return theme.paint("white")
        default: return theme.paint(rawValue + "Hi")
        }
    }

    /// The darker 6 pt lip below.
    func lip(_ theme: Theme) -> Color {
        switch self {
        case .sky: return SpikyShade.hex(0x1F568F)
        case .coral: return SpikyShade.hex(0x97222F)
        case .plum: return SpikyShade.hex(0x53329A)
        case .wood: return SpikyShade.hex(0x6A3C1C)
        case .paper: return theme.paint("paperEdge")
        default: return theme.paint(rawValue + "Lip")
        }
    }

    /// The dark edge under white button text. Clear on honey and paper, their text is dark.
    func textShade(_ theme: Theme) -> Color {
        switch self {
        case .green: return theme.paint("greenDeep")
        case .sky: return SpikyShade.hex(0x17446F)
        case .coral: return SpikyShade.hex(0x7C1624)
        case .plum: return SpikyShade.hex(0x40237C)
        case .wood: return SpikyShade.hex(0x54300F)
        case .honey, .paper: return .clear
        }
    }

    /// Text colour on the face.
    func ink(_ theme: Theme) -> Color {
        switch self {
        case .honey, .paper: return theme.paint("ink")
        default: return theme.paint("white")
        }
    }
}

/// The game's glossy button: radius 22, lighter top third, 6 pt lip, one highlight line, Grandstander 900.
/// Pressed: 5 pt down onto its lip in 80 ms, scale 0.985. Disabled: 45 % colour, no lip.
///
///     Button { ... } label: { SpikyButtonLabel(title: app.text("win.next")) }
///         .buttonStyle(SpikyButtonStyle(tone: .green, height: 64))
struct SpikyButtonStyle: ButtonStyle {
    var tone: SpikyTone = .green
    var height: CGFloat = 56
    /// `.infinity` fills the width; a number makes a square or fixed-width button.
    var width: CGFloat = .infinity
    /// Nil takes `type.button` (22) scaled to the height.
    var fontSize: CGFloat?

    func makeBody(configuration: Configuration) -> some View {
        SpikyButtonBody(configuration: configuration, tone: tone, height: height, width: width, fontSize: fontSize)
    }
}

private struct SpikyButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let tone: SpikyTone
    let height: CGFloat
    let width: CGFloat
    let fontSize: CGFloat?

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let isDown = configuration.isPressed && isEnabled
        let fills = width == .infinity
        let lip: CGFloat = 6
        let shape = RoundedRectangle(cornerRadius: min(theme.corner("button"), height / 2), style: .continuous)
        let size = fontSize ?? max(17, theme.typeSize("button") * min(1.3, height / 58))
        return configuration.label
            .font(theme.font(.display, size: size))
            .foregroundStyle(tone.ink(theme))
            .shadow(color: tone.textShade(theme), radius: 0, x: 0, y: 2)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, fills ? 18 : 6)
            .padding(.vertical, 6)
            .frame(minWidth: fills ? nil : width, maxWidth: width)
            .frame(minHeight: height)
            .background(
                shape
                    .fill(LinearGradient(
                        stops: [
                            .init(color: tone.top(theme), location: 0),
                            .init(color: tone.face(theme), location: 0.36),
                            .init(color: tone.face(theme), location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        Capsule()
                            .fill(Color.white.opacity(0.38))
                            .frame(height: max(3, height * 0.07))
                            .padding(.horizontal, height * 0.32)
                            .padding(.top, height * 0.08)
                    }
            )
            .offset(y: isDown ? 5 : 0)
            .background(shape.fill(tone.lip(theme)).offset(y: lip).opacity(isEnabled ? 1 : 0))
            .padding(.bottom, lip)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(isDown ? 0.985 : 1)
            .animation(.easeOut(duration: theme.seconds("tapDown")), value: isDown)
            // Every button of this style sounds and taps by itself (R01 B-016).
            .onChange(of: isDown) { _, down in
                if down { SpikyFeedback.press() }
            }
            .contentShape(Rectangle())
    }
}

/// Title, optional second line, optional picture. `isAd` puts the film icon first: every button that starts a
/// reward ad carries it, and its title says what you get.
struct SpikyButtonLabel: View {
    let title: String
    var subtitle: String?
    /// SF Symbol name, for example "house.fill".
    var systemImage: String?
    /// Asset name, for example "heart_full" or "coin".
    var asset: String?
    var isAd = false
    var isOneLine = false

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            if isAd {
                Image(systemName: "play.rectangle.fill")
                    .imageScale(.medium)
                    .accessibilityHidden(true)
            }
            if let asset = asset {
                Image(asset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 30, height: 30)
                    .accessibilityHidden(true)
            }
            if let systemImage = systemImage {
                Image(systemName: systemImage)
                    .fontWeight(.heavy)
                    .accessibilityHidden(true)
            }
            if !title.isEmpty || subtitle != nil {
                VStack(spacing: 0) {
                    if !title.isEmpty {
                        Text(title)
                            .lineLimit(isOneLine ? 1 : 2)
                    }
                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(theme.font(.display, size: theme.typeSize("h3")))
                            .opacity(0.95)
                    }
                }
            }
        }
    }
}

/// A square glossy button with an SF Symbol: back, settings, home, pause. Always 44 pt or larger.
struct SpikyIconButton: View {
    let systemImage: String
    /// VoiceOver name.
    let label: String
    var tone: SpikyTone = .paper
    var size: CGFloat = 52
    let action: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.42, weight: .black, design: .rounded))
        }
        .buttonStyle(SpikyButtonStyle(tone: tone, height: max(44, size), width: max(44, size)))
        .accessibilityLabel(label)
    }
}

/// Plays the button sound and a light tap. `SpikyButtonStyle` calls `press` itself; use it only for touchable things
/// without that style (cards, pills, stones, tabs).
@MainActor
enum SpikyFeedback {
    /// Set once by AppModel.
    static weak var services: GameServices?

    static func press() {
        guard let services = services else { return }
        tap(services)
    }

    static func tap(_ services: GameServices) {
        services.audio.play(.button, volume: 0.6)
        services.haptics.tap()
    }
}
