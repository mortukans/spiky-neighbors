import SwiftUI

/// White-cream capsule for Coins, seeds, streak, hearts. Numbers in Grandstander 900.
struct SpikyPill<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: spacing) {
            content()
        }
        .foregroundStyle(theme.paint("ink"))
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .frame(minHeight: 48)
        .background(Capsule().fill(theme.paint("paper")))
        .background(Capsule().fill(theme.paint("paperEdge")).offset(y: 4))
        .padding(.bottom, 4)
    }
}

/// A picture and a number in a pill: seeds, streak, sniffs. Not a button.
struct CountPill: View {
    /// Asset, for example "seed" or "can".
    let asset: String
    let amount: Int
    /// VoiceOver text, for example "4 day streak".
    let label: String

    @Environment(\.theme) private var theme

    var body: some View {
        SpikyPill {
            Image(asset)
                .resizable()
                .scaledToFit()
                .frame(width: 32, height: 32)
            Text(amount.spikyFormatted)
                .font(theme.font(.display, size: theme.typeSize("number")))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// Coins with the green plus that opens the shop. `onAdd` nil hides the plus (play screen: shown, not tappable).
struct CoinPill: View {
    let amount: Int
    /// Smaller, for a top bar that also holds a sign.
    var isCompact = false
    var onAdd: (() -> Void)?

    @Environment(\.theme) private var theme

    var body: some View {
        let label = "\(amount.spikyFormatted) \(GameText.shared("common.coins"))"
        if let onAdd = onAdd {
            Button {
                SpikyFeedback.press()
                onAdd()
            } label: { content(showsPlus: true) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityHint(GameText.shared("shop.title"))
                .accessibilityAddTraits(.isButton)
        } else {
            content(showsPlus: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        }
    }

    private func content(showsPlus: Bool) -> some View {
        SpikyPill(spacing: isCompact ? 5 : 8) {
            Image("coin")
                .resizable()
                .scaledToFit()
                .frame(width: isCompact ? 26 : 32, height: isCompact ? 26 : 32)
            // Never cut off: a Coins number that ends in dots is useless.
            Text(amount.spikyFormatted)
                .font(theme.font(.display, size: isCompact ? 18 : theme.typeSize("number") - 2))
                .lineLimit(1)
                .fixedSize()
                .contentTransition(.numericText())
            if showsPlus {
                Image(systemName: "plus")
                    .font(.system(size: isCompact ? 14 : 16, weight: .black, design: .rounded))
                    .foregroundStyle(theme.paint("white"))
                    .frame(width: isCompact ? 26 : 30, height: isCompact ? 26 : 30)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.paint("green")))
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.paint("greenLip")).offset(y: 3))
                    .padding(.trailing, -6)
            }
        }
    }
}

/// Three stars. With `animated`, each won star spins in from 2.6x scale, `time.starGap` apart (GAME-DESIGN 12).
/// Reduce Motion: stars fade in instead.
struct StarRow: View {
    let stars: Int
    var size: CGFloat = 22
    var spacing: CGFloat = 2
    var animated = false
    /// The middle star sits a little higher and larger, as on the win panel.
    var arched = false

    @Environment(\.theme) private var theme
    @Environment(\.spikyCalm) private var reduceMotion
    @State private var shown = 0

    var body: some View {
        HStack(alignment: arched ? .top : .center, spacing: spacing) {
            ForEach(1...3, id: \.self) { index in
                let big = arched && index == 2
                ZStack {
                    Image("star_empty").resizable().scaledToFit()
                    if index <= stars {
                        Image("star_won")
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(isOn(index) ? 1 : (reduceMotion ? 1 : 2.6))
                            .rotationEffect(.degrees(isOn(index) || reduceMotion ? 0 : -90))
                            .opacity(isOn(index) ? 1 : 0)
                        if animated, !reduceMotion {
                            StarBurst(isOn: isOn(index), size: big ? size * 1.2 : size)
                        }
                    }
                }
                .frame(width: big ? size * 1.2 : size, height: big ? size * 1.2 : size)
                .offset(y: arched && !big ? size * 0.12 : 0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stars) / 3")
        .task {
            // `task` runs again when a full-screen ad closes: the stars must not fly in a second time (R01-02).
            guard animated, shown == 0 else { return }
            let gap = theme.seconds("starGap")
            for index in 1...max(1, stars) {
                try? await Task.sleep(nanoseconds: UInt64(gap * 1_000_000_000))
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.34, dampingFraction: 0.55)) {
                    shown = index
                }
            }
        }
    }

    private func isOn(_ index: Int) -> Bool {
        return !animated || index <= shown
    }
}

/// A ring and six sparks when a star lands.
private struct StarBurst: View {
    let isOn: Bool
    let size: CGFloat

    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            Circle()
                .stroke(theme.paint("honeyHi"), lineWidth: isOn ? 0.5 : 6)
                .frame(width: size, height: size)
                .scaleEffect(isOn ? 1.5 : 0.5)
            ForEach(0..<6, id: \.self) { index in
                Circle()
                    .fill(index % 2 == 0 ? theme.paint("honeyHi") : theme.paint("white"))
                    .frame(width: size * 0.1, height: size * 0.1)
                    .offset(y: isOn ? -size * 0.86 : -size * 0.3)
                    .rotationEffect(.degrees(Double(index) * 60 + 30))
            }
        }
        // Visible only on the way: from 1 at the moment of landing to 0 at the end.
        .opacity(isOn ? 0 : 1)
        .animation(.easeOut(duration: 0.5).delay(0.12), value: isOn)
        .opacity(isOn ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Rounded bar: tan track, green or honey fill.
struct SpikyProgressBar: View {
    /// 0 to 1.
    let value: Double
    var tone: SpikyTone = .green
    var height: CGFloat = 16

    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.paint("paperEdge"))
                Capsule()
                    .fill(LinearGradient(colors: [tone.top(theme), tone.face(theme)], startPoint: .top, endPoint: .bottom))
                    .frame(width: max(height, space.size.width * min(1, max(0, value))))
                    .opacity(value <= 0 ? 0 : 1)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Red notification dot on tiles and the gift token.
struct RedDot: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Circle()
            .fill(theme.paint("coral"))
            .overlay(Circle().stroke(theme.paint("white"), lineWidth: 3))
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
    }
}

/// A floating picture on a round wooden token with a caption: "No ads" and "Gift" on Home (SN-UI-006).
struct TokenButton: View {
    let asset: String
    let title: String
    var showsDot = false
    var wiggles = false
    let action: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.spikyCalm) private var reduceMotion
    @State private var tilt = false

    var body: some View {
        Button {
            SpikyFeedback.press()
            action()
        } label: {
            VStack(spacing: 2) {
                ZStack(alignment: .topTrailing) {
                    Circle()
                        .fill(LinearGradient(colors: [theme.paint("wood").opacity(0.85), theme.paint("wood")], startPoint: .top, endPoint: .bottom))
                        .background(Circle().fill(theme.paint("woodDark")).offset(y: 4))
                        .frame(width: 62, height: 62)
                        .overlay(
                            Image(asset)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 50, height: 50)
                                .rotationEffect(.degrees(wiggles ? (tilt ? 6 : -6) : 0))
                        )
                    if showsDot {
                        RedDot().offset(x: 4, y: -4)
                    }
                }
                Text(title)
                    .font(theme.font(.display, size: theme.typeSize("small") + 2))
                    .foregroundStyle(theme.paint("white"))
                    .shadow(color: theme.paint("ink").opacity(0.9), radius: 0, x: 0, y: 1.5)
                    .shadow(color: theme.paint("ink").opacity(0.6), radius: 2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(minWidth: 70, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .onAppear {
            guard wiggles, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { tilt = true }
        }
    }
}
