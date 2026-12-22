import SwiftUI

// Small building blocks of the meta screens (Daily Garden, Quick Game, Run over, My Garden, neighbor card, shop,
// gift, settings). Prefixed "Meta" so they never clash with the shared UI kit in Game/UI. Once that kit is on main,
// these can be swapped for it one by one.

/// A token colour from tokens.json ("color.green"), with a kit colour as the fallback.
struct MetaPalette {
    let theme: Theme

    func color(_ path: String, _ fallback: ThemeColor = .text) -> Color {
        return theme.color(path: "color.\(path)") ?? theme.color(fallback)
    }

    var ink: Color { color("ink", .text) }
    var inkSoft: Color { color("inkSoft", .textSoft) }
    var paper: Color { color("paper", .background) }
    var paper2: Color { color("paper2", .card) }
    var paperEdge: Color { color("paperEdge", .textSoft) }
    var wood: Color { color("wood", .accentDark) }
    var woodDark: Color { color("woodDark", .accentDark) }
    var white: Color { color("white", .background) }

    func number(_ path: String, _ fallback: CGFloat) -> CGFloat {
        return theme.number(path).map { CGFloat($0) } ?? fallback
    }

    var panelRadius: CGFloat { number("radius.panel", 30) }
    var cardRadius: CGFloat { number("radius.card", 22) }
    var buttonRadius: CGFloat { number("radius.button", 22) }
    var side: CGFloat { number("space.screen", 16) }
}

/// The three glossy button colours of the design: green (main), honey (buy), wood (home), plus sky and plum.
enum MetaButtonTone {
    case green, honey, wood, sky, plum, paper

    func colors(_ palette: MetaPalette) -> (face: Color, lip: Color, text: Color) {
        switch self {
        case .green: return (palette.color("green", .accent), palette.color("greenLip", .accentDark), palette.white)
        case .honey: return (palette.color("honey", .accent), palette.color("honeyLip", .accentDark), palette.ink)
        case .wood: return (palette.wood, palette.woodDark, palette.white)
        case .sky: return (palette.color("sky", .accent), palette.color("skyLip", .accentDark), palette.white)
        case .plum: return (palette.color("plum", .accent), palette.color("plumLip", .accentDark), palette.white)
        case .paper: return (palette.paper, palette.paperEdge, palette.ink)
        }
    }
}

struct MetaButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) var isEnabled
    let theme: Theme
    var tone: MetaButtonTone = .green
    var height: CGFloat = 56
    var fontSize: CGFloat = 22

    func makeBody(configuration: Configuration) -> some View {
        let palette = MetaPalette(theme: theme)
        let colors = tone.colors(palette)
        let shape = RoundedRectangle(cornerRadius: min(palette.buttonRadius, height / 2), style: .continuous)
        let isDown = configuration.isPressed
        return configuration.label
            .font(theme.font(.display, size: fontSize))
            .foregroundStyle(colors.text)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(
                shape.fill(colors.face)
                    .overlay(alignment: .top) {
                        Capsule().fill(Color.white.opacity(0.28))
                            .frame(height: 6)
                            .padding(.horizontal, 22)
                            .padding(.top, 6)
                    }
            )
            .offset(y: isDown ? 5 : 0)
            .background(shape.fill(colors.lip).offset(y: 5))
            .padding(.bottom, 5)
            .opacity(isEnabled ? 1 : 0.5)
            .animation(.easeOut(duration: 0.08), value: isDown)
            .contentShape(Rectangle())
    }
}

/// Paper card with a soft edge, the base of every panel.
struct MetaCard<Content: View>: View {
    @Environment(\.theme) var theme
    var padding: CGFloat = 16
    var fill: Color?
    @ViewBuilder let content: () -> Content

    var body: some View {
        let palette = MetaPalette(theme: theme)
        let shape = RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous)
        content()
            .padding(padding)
            .frame(maxWidth: .infinity)
            .background(shape.fill(fill ?? palette.paper))
            .overlay(shape.strokeBorder(palette.paperEdge, lineWidth: 2))
    }
}

/// Wooden sign with the screen title.
struct MetaSign: View {
    @Environment(\.theme) var theme
    let title: String

    var body: some View {
        let palette = MetaPalette(theme: theme)
        Text(title)
            .font(theme.font(.display, size: 26))
            .foregroundStyle(palette.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 22)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.wood)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.woodDark).offset(y: 5))
            )
            .accessibilityAddTraits(.isHeader)
    }
}

/// Round paper button with an SF Symbol, 56 pt (back, close).
struct MetaRoundButton: View {
    @Environment(\.theme) var theme
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        let palette = MetaPalette(theme: theme)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .black))
                .foregroundStyle(palette.ink)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.paper))
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.paperEdge).offset(y: 4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Coins in the top right corner. `onAdd` shows the green plus that opens the shop.
struct MetaCoinPill: View {
    @Environment(\.theme) var theme
    let coins: Int
    var label: String
    var onAdd: (() -> Void)?

    var body: some View {
        let palette = MetaPalette(theme: theme)
        HStack(spacing: 6) {
            Image("coin").resizable().scaledToFit().frame(width: 28, height: 28)
                .accessibilityHidden(true)
            Text(coins.formatted())
                .font(theme.font(.display, size: 20))
                .foregroundStyle(palette.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let onAdd = onAdd {
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .black))
                        .foregroundStyle(palette.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(palette.color("green", .accent)))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(GameText.shared("home.shop"))
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, onAdd == nil ? 14 : 2)
        .frame(minHeight: 48)
        .background(Capsule().fill(palette.paper))
        .background(Capsule().fill(palette.paperEdge).offset(y: 4))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(coins) \(label)")
    }
}

/// Speech bubble next to a neighbor.
struct MetaBubble: View {
    @Environment(\.theme) var theme
    let text: String

    var body: some View {
        let palette = MetaPalette(theme: theme)
        Text(text)
            .font(theme.font(.display, size: 17))
            .foregroundStyle(palette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(palette.paper))
            .shadow(color: palette.ink.opacity(0.12), radius: 4, y: 2)
    }
}

/// A neighbor with a speech bubble, the head of the Daily Garden and Quick Game panels.
struct MetaSpeaker: View {
    let image: String
    let text: String
    var size: CGFloat = 110

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Image(image).resizable().scaledToFit()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
            MetaBubble(text: text)
            Spacer(minLength: 0)
        }
    }
}

/// Background picture, top bar (back, optional title sign, coins) and the content below it.
struct MetaScreenFrame<Content: View>: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var economy: Economy
    @Environment(\.theme) var theme

    let scene: String
    var title: String?
    var showsShopPlus = true
    @ViewBuilder let content: () -> Content

    var body: some View {
        let palette = MetaPalette(theme: theme)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                MetaRoundButton(symbol: "chevron.left", label: app.text("common.back")) { app.back() }
                Spacer(minLength: 0)
                if let title = title {
                    MetaSign(title: title)
                    Spacer(minLength: 0)
                }
                MetaCoinPill(
                    coins: economy.coins,
                    label: app.text("common.coins"),
                    onAdd: showsShopPlus && app.current != .shop ? { app.go(.shop) } : nil
                )
            }
            .padding(.horizontal, palette.side)
            .padding(.top, 8)
            .padding(.bottom, 6)
            content()
        }
        .background {
            Image(scene).resizable().scaledToFill()
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .background(palette.paper.ignoresSafeArea())
    }
}

/// One switch row of Settings and Quick Game.
struct MetaSwitchRow: View {
    @Environment(\.theme) var theme
    let title: String
    var subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        let palette = MetaPalette(theme: theme)
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(theme.font(.display, size: 19))
                    .foregroundStyle(palette.ink)
                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(theme.font(.body, size: 14))
                        .foregroundStyle(palette.inkSoft)
                }
            }
        }
        .tint(palette.color("green", .accent))
        .frame(minHeight: 48)
    }
}

/// Short message under a button ("No ad is available right now.").
struct MetaNote: View {
    @Environment(\.theme) var theme
    let text: String

    var body: some View {
        let palette = MetaPalette(theme: theme)
        Text(text)
            .font(theme.font(.body, size: 15))
            .foregroundStyle(palette.inkSoft)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

extension View {
    /// Reads the note to VoiceOver when it appears.
    func metaAnnounce(_ text: String?) -> some View {
        return onChange(of: text) { _, new in
            guard let new = new, !new.isEmpty else { return }
            UIAccessibility.post(notification: .announcement, argument: new)
        }
    }
}

/// The words of a reward ad outcome, or nil when the reward was earned.
func metaRewardNote(_ outcome: RewardedOutcome, text: GameText) -> String? {
    switch outcome {
    case .earned: return nil
    case .closedEarly: return text("ad.early")
    case .notAvailable: return text("ad.none")
    }
}
