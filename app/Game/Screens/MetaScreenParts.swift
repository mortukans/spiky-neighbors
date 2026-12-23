import SwiftUI

// Small building blocks of the meta screens (Daily Garden, Quick Game, Run over, My Garden, neighbor card, shop,
// gift, settings). Buttons, signs, pills and cards draw with the shared kit in Game/UI, so every screen looks the same.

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

    var shared: SpikyTone {
        switch self {
        case .green: return .green
        case .honey: return .honey
        case .wood: return .wood
        case .sky: return .sky
        case .plum: return .plum
        case .paper: return .paper
        }
    }
}

struct MetaButtonStyle: ButtonStyle {
    let theme: Theme
    var tone: MetaButtonTone = .green
    var height: CGFloat = 56
    var fontSize: CGFloat = 22

    func makeBody(configuration: Configuration) -> some View {
        return SpikyButtonStyle(tone: tone.shared, height: height, fontSize: fontSize)
            .makeBody(configuration: configuration)
    }
}

/// Paper card with a warm lip, the base of the shop and settings cards.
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
            .background(
                shape.fill(LinearGradient(
                    colors: [fill ?? SpikyShade.paperTop, fill ?? palette.paper2],
                    startPoint: .top, endPoint: .bottom
                ))
                .overlay(shape.inset(by: 1.5).stroke(palette.white.opacity(0.9), lineWidth: 3))
            )
            .background(shape.fill(SpikyShade.cardLip).offset(y: 5))
            .padding(.bottom, 5)
    }
}

/// Speech bubble next to a neighbor.
struct MetaBubble: View {
    @Environment(\.theme) var theme
    let text: String
    var pointsLeft = false

    var body: some View {
        let palette = MetaPalette(theme: theme)
        Text(text)
            .font(theme.font(.display, size: SpikyPhone.isShort ? 15 : 17))
            .foregroundStyle(palette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(SpikyShade.paperTop)
                    .overlay(alignment: pointsLeft ? .leading : .bottom) {
                        Rectangle()
                            .fill(SpikyShade.paperTop)
                            .frame(width: 15, height: 15)
                            .rotationEffect(.degrees(45))
                            .offset(x: pointsLeft ? -5 : 0, y: pointsLeft ? 0 : 6)
                    }
                    .shadow(color: palette.ink.opacity(0.25), radius: 5, y: 4)
            )
    }
}

/// A neighbor with a speech bubble, the head of the Daily Garden and Quick Game panels.
struct MetaSpeaker: View {
    let image: String
    let text: String
    var size: CGFloat = 110

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(image).resizable().scaledToFit()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
            MetaBubble(text: text, pointsLeft: true)
            Spacer(minLength: 0)
        }
    }
}

/// A neighbor who stands behind the panel and says one line: Daily Garden and Quick Game (.dhogs in style.css).
struct MetaSpeakerPanel<Content: View>: View {
    let image: String
    let text: String
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        let isShort = SpikyPhone.isShort
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 4) {
                Image(image).resizable().scaledToFit()
                    .frame(width: isShort ? 112 : 158, height: isShort ? 112 : 158)
                    .accessibilityHidden(true)
                MetaBubble(text: text, pointsLeft: true)
                    .padding(.bottom, isShort ? 54 : 48)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // The row can be measured one text line too low, which slides the sign over the face: 141 = three lines.
            .frame(minHeight: isShort ? 141 : 158)
            .padding(.bottom, isShort ? -46 : -52)
            SpikyPanel(title: title, spacing: isShort ? 8 : 12, content: content)
        }
        .frame(maxWidth: 420)
    }
}

/// Back, optional title sign, Coins. The same on every meta screen.
struct MetaTopBar: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var economy: Economy
    @Environment(\.theme) var theme

    var title: String?
    var showsShopPlus = true

    var body: some View {
        HStack(spacing: 8) {
            SpikyIconButton(systemImage: "chevron.left", label: app.text("common.back"), size: 50) { app.back() }
            Spacer(minLength: 0)
            if let title = title {
                WoodSign(title: title, fontSize: 23, isCompact: true)
                Spacer(minLength: 0)
            }
            CoinPill(
                amount: economy.coins,
                isCompact: title != nil,
                onAdd: showsShopPlus && app.current != .shop ? { app.go(.shop) } : nil
            )
            .layoutPriority(1)
        }
        .padding(.horizontal, MetaPalette(theme: theme).side)
        .padding(.top, 4)
        .padding(.bottom, 4)
        // Three things in one row: more than this and the title reads "Set..." (R01 B-022).
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// The honey face and the dark track of a segmented choice (.seg and .tabs in style.css).
struct SegmentFace: View {
    let isOn: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if isOn {
            shape
                .fill(LinearGradient(colors: [SpikyShade.honeyTop, SpikyShade.honeyFace], startPoint: .top, endPoint: .bottom))
                .overlay(shape.strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5))
                .background(shape.fill(SpikyShade.hex(0xC97A0A)).offset(y: 2))
        } else {
            Color.clear
        }
    }
}

struct SegmentTrack: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 19, style: .continuous)
            .fill(SpikyShade.track.shadow(.inner(color: .black.opacity(0.4), radius: 3, y: 3)))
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
            MetaTopBar(title: title, showsShopPlus: showsShopPlus)
            content()
        }
        .background {
            Image(scene).resizable().scaledToFill()
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .background(palette.paper.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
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

/// A note over the lower edge of the screen, so it is read wherever the player has scrolled to (R01 B-015).
/// Goes away after 4 seconds or with a tap.
private struct MetaToast: ViewModifier {
    @Binding var note: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let text = note {
                    MetaCard(padding: 14) { MetaNote(text: text) }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 10)
                        .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                        .onTapGesture { note = nil }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: note)
            .task(id: note) {
                guard note != nil else { return }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if !Task.isCancelled { note = nil }
            }
            .metaAnnounce(note)
    }
}

extension View {
    func metaToast(_ note: Binding<String?>) -> some View {
        return modifier(MetaToast(note: note))
    }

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
