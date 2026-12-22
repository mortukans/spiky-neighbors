import SwiftUI

/// The four tiles under Play: Daily Garden, My Garden, Quick Game, Shop.
struct HomeTiles: View {
    let isShort: Bool
    let dailyDone: Bool

    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            tile("calendar", "home.daily", dot: !dailyDone) { app.go(.daily) }
            tile("seed", "home.garden") { app.go(.myGarden(.neighbors)) }
            tile("signpost", "home.quick") { app.go(.quickGame) }
            tile("basket", "home.shop") { app.go(.shop) }
        }
    }

    private func tile(_ asset: String, _ key: String, dot: Bool = false, action: @escaping () -> Void) -> some View {
        let height: CGFloat = isShort ? 82 : 100
        return Button(action: action) {
            VStack(spacing: 2) {
                Image(asset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: height * 0.52, height: height * 0.52)
                    .accessibilityHidden(true)
                Text(app.text(key))
                    .font(theme.font(.display, size: isShort ? 13 : 15))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(SpikyButtonStyle(tone: .paper, height: height, width: .infinity, fontSize: 15))
        .overlay(alignment: .topTrailing) {
            if dot { RedDot().offset(x: 2, y: -6) }
        }
        .accessibilityLabel(app.text(key))
    }
}

/// The favourite neighbor with two others in front of the house, Bramble's line, the "No ads" sign and the gift.
/// Touching the favourite makes it hop and say a new line.
struct HomeNeighbors: View {
    let showsNoAds: Bool
    let giftReady: Bool

    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var line: String?
    @State private var hop = false

    var body: some View {
        GeometryReader { space in
            let width = space.size.width
            let height = space.size.height
            let big = min(width * 0.44, height * 0.62, 230)
            let small = big * 0.62
            ZStack(alignment: .bottom) {
                // Two neighbors behind, the favourite in front.
                HStack(alignment: .bottom, spacing: 0) {
                    sideHog(at: 0, size: small)
                    Spacer(minLength: big * 0.5)
                    sideHog(at: 1, size: small)
                }
                .padding(.bottom, big * 0.12)
                favourite(size: big)
                // Tokens and bubble on top.
                VStack(spacing: 0) {
                    HStack(alignment: .top) {
                        if showsNoAds {
                            TokenButton(asset: "noads", title: app.text("home.noads")) {
                                app.openNoAdsPass(from: "home")
                            }
                        }
                        Spacer()
                        TokenButton(asset: "gift", title: app.text("home.gift"), showsDot: giftReady, wiggles: giftReady) {
                            app.go(.dailyGift)
                        }
                        .opacity(giftReady ? 1 : 0.7)
                    }
                    Spacer(minLength: 0)
                }
                if let line = line, height > 150 {
                    SpeechBubble(text: line)
                        .frame(maxWidth: min(300, width - 150))
                        .padding(.bottom, big * 0.95 + 14)
                        .transition(.scale(scale: 0.8, anchor: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: width, height: height)
        }
        .task { await talk() }
    }

    private var people: [Neighbor] {
        let progress = app.progress
        return Neighbor.movedIn(seeds: progress.seeds, hasPass: app.services.store.isPass)
            .filter { $0 != progress.favourite && $0 != .snooze }
    }

    @ViewBuilder
    private func sideHog(at index: Int, size: CGFloat) -> some View {
        let others = people
        if others.count > index {
            let neighbor = others[(app.nextLevel + index) % others.count]
            Image(neighbor.assetName(.idle))
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .accessibilityLabel(app.text(neighbor.nameKey))
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }

    private func favourite(size: CGFloat) -> some View {
        let neighbor = app.progress.favourite
        return Button {
            pet()
        } label: {
            Image(neighbor.assetName(hop ? .happy : .idle))
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .offset(y: hop && !reduceMotion ? -size * 0.12 : 0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(app.text(neighbor.nameKey))
        .accessibilityHint(app.text(neighbor.lineKey))
    }

    private func pet() {
        app.services.audio.play(.snuffle, volume: 0.7)
        app.services.haptics.tap()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.45)) { hop = true }
        withAnimation(.easeOut(duration: theme.seconds("pop"))) { line = app.text("home.say") }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { hop = false }
        }
    }

    /// The pass holder's daily Coins once ("+50 Coins from your pass"), then Bramble's usual lines.
    private func nextLine() -> String {
        let economy = app.services.economy
        let gift = economy.unseenPassGift
        guard gift > 0 else { return app.text("home.say") }
        economy.passGiftShown()
        return app.text("money.pass.gift", ["n": String(gift)])
    }

    /// A line every 7 s, shown for 3.6 s (`init` of SCREENS.home in ui.js).
    private func talk() async {
        try? await Task.sleep(nanoseconds: reduceMotion ? 0 : 700_000_000)
        while !Task.isCancelled {
            let next = nextLine()
            withAnimation(.easeOut(duration: theme.seconds("pop"))) { line = next }
            try? await Task.sleep(nanoseconds: 3_600_000_000)
            withAnimation(.easeIn(duration: 0.2)) { line = nil }
            try? await Task.sleep(nanoseconds: 3_400_000_000)
        }
    }
}
