import StoreKit
import SwiftUI
import UIKit

/// 16 Win. Title, stars, three hedgehogs of this board, Coins, seeds, progress to the next neighbor,
/// Next, Double Coins (reward ad), Home. The interstitial already ran before this opens (AppModel.showAdAfterWin).
/// Three beats: stars, characters, reward. Coins and seeds are the ones `AppModel.recordWin` paid (SpikyRewards).
struct WinScreen: View {
    @EnvironmentObject private var app: AppModel
    /// Observed, so "Prefer no ads?" goes away after a purchase on the pass screen over this panel.
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    @Environment(\.requestReview) private var requestReview
    @Environment(\.spikyCalm) private var reduceMotion
    let result: WinResult

    @State private var title = ""
    @State private var shownCoins = 0
    @State private var hogsIn = false
    @State private var barValue = 0.0
    @State private var doubled = false
    @State private var isBusy = false
    /// On the way out, maybe behind the consent questions: no second tap.
    @State private var isLeaving = false
    @State private var coinFlights = 0
    @State private var note: String?

    init(result: WinResult) {
        self.result = result
    }

    var body: some View {
        ZStack {
            Rays(spins: !reduceMotion)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            SpikyOverlayContainer {
                VStack(spacing: isShort ? 4 : 10) {
                    Text(title)
                        .font(theme.font(.display, size: theme.typeSize("h1") + (isShort ? 0 : 4)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(theme.paint("white"))
                        .shadow(color: theme.paint("woodDark"), radius: 0, x: 0, y: 3)
                        .shadow(color: theme.paint("ink").opacity(0.5), radius: 4)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    StarRow(stars: result.stars, size: isShort ? 58 : 78, spacing: 4, animated: true, arched: true)
                    hogs
                    panel
                }
                .frame(maxWidth: 420)
            }
            // While a reward ad is on its way nothing else may be tapped, or it opens over the next level (B-006).
            .disabled(isBusy)
            .allowsHitTesting(!isLeaving)
        }
        .onAppear(perform: begin)
    }

    // MARK: Parts

    /// iPhone SE: everything a little smaller, so the last button is on the screen.
    private var isShort: Bool { return SpikyPhone.isShort }

    private var hogs: some View {
        HStack(alignment: .bottom, spacing: -14) {
            ForEach(Array(cast.enumerated()), id: \.offset) { index, neighbor in
                Image(neighbor.assetName(.happy))
                    .resizable()
                    .scaledToFit()
                    .frame(width: hogSize(index), height: hogSize(index))
                    .offset(y: hogsIn || reduceMotion ? 0 : 40)
                    .opacity(hogsIn ? 1 : 0)
                    .animation(
                        reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.4, dampingFraction: 0.55).delay(Double(index) * 0.08),
                        value: hogsIn
                    )
            }
        }
        .padding(.bottom, -22)
        .accessibilityHidden(true)
    }

    private func hogSize(_ index: Int) -> CGFloat {
        return (index == 1 ? 126 : 106) * (isShort ? 0.74 : 1)
    }

    private var panel: some View {
        SpikyPanel(title: nil, spacing: isShort ? 8 : nil) {
            HStack(spacing: 28) {
                reward(asset: "coin", amount: shownCoins, label: app.text("win.coins"))
                reward(asset: "seed", amount: result.seeds, label: app.text("win.seeds"))
            }
            neighborProgress
            if let line = extraLine {
                Text(line)
                    .font(theme.font(.display, size: theme.typeSize("h3")))
                    .foregroundStyle(theme.paint("greenDeep"))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
            if app.showsPreferNoAds(after: result) {
                // "Prefer no ads?": only right after an interstitial, never for someone without forced ads.
                Button {
                    app.openNoAdsPass(from: "after_ad")
                } label: {
                    SpikyButtonLabel(title: app.text("ad.buy"), asset: "noads")
                }
                .buttonStyle(SpikyButtonStyle(tone: .plum, height: isShort ? 42 : 46, fontSize: 18))
            }
            if let note = note {
                Text(note)
                    .font(theme.font(.body, size: theme.typeSize("small") + 1))
                    .foregroundStyle(theme.paint("inkSoft"))
                    .multilineTextAlignment(.center)
            }
        }
        .overlay(alignment: .topTrailing) {
            if result.stars == 3 {
                Text(app.text("win.perfect"))
                    .font(theme.font(.display, size: theme.typeSize("h3") - 2))
                    .foregroundStyle(theme.paint("white"))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.paint("coralLip")))
                    .rotationEffect(.degrees(4))
                    .offset(x: -6, y: -16)
            }
        }
    }

    private func reward(asset: String, amount: Int, label: String) -> some View {
        HStack(spacing: 8) {
            Image(asset).resizable().scaledToFit().frame(width: 40, height: 40)
                .overlay {
                    if asset == "coin", !reduceMotion { CoinShower(flights: coinFlights) }
                }
            Text("+\(amount.spikyFormatted)")
                .font(theme.font(.display, size: theme.typeSize("h1")))
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("+\(amount) \(label)")
    }

    @ViewBuilder
    private var neighborProgress: some View {
        if let step = neighborStep {
            HStack(spacing: 12) {
                Group {
                    if step.movedIn {
                        Image(step.neighbor.assetName(.happy)).resizable().scaledToFit()
                    } else {
                        Image(step.neighbor.assetName(.idle))
                            .resizable()
                            .renderingMode(.template)
                            .scaledToFit()
                            .foregroundStyle(theme.paint("inkSoft").opacity(0.55))
                    }
                }
                .frame(width: isShort ? 44 : 58, height: isShort ? 44 : 58)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(step.movedIn
                         ? app.text("win.moved", ["name": app.text(step.neighbor.nameKey)])
                         : app.text("win.neighbor"))
                        .font(theme.font(.display, size: theme.typeSize("h3")))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    SpikyProgressBar(value: barValue, tone: .green, height: 16)
                }
            }
            .padding(isShort ? 8 : 12)
            .background(RoundedRectangle(cornerRadius: theme.corner("card"), style: .continuous).fill(theme.paint("white")))
            .overlay(RoundedRectangle(cornerRadius: theme.corner("card"), style: .continuous).stroke(theme.paint("paper2"), lineWidth: 3))
            .accessibilityElement(children: .combine)
        }
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            Button(action: goOn) {
                SpikyButtonLabel(title: mainTitle)
            }
            .buttonStyle(SpikyButtonStyle(tone: .green, height: isShort ? 56 : 64, fontSize: isShort ? 27 : 30))
            HStack(spacing: 10) {
                if result.coins > 0 {
                    Button {
                        Task { await doubleCoins() }
                    } label: {
                        SpikyButtonLabel(title: app.text("win.double"), isAd: true, isOneLine: true)
                    }
                    .buttonStyle(SpikyButtonStyle(tone: .honey, height: isShort ? 48 : 54, fontSize: isShort ? 16 : 17))
                    .disabled(doubled)
                    .accessibilityLabel(app.text("win.double") + ", +\(result.coins.spikyFormatted)")
                }
                if case .journey = result.target {
                    SpikyIconButton(systemImage: "arrow.counterclockwise", label: app.text("win.replay"), tone: .sky, size: isShort ? 48 : 54) {
                        leave { app.replace(with: .play(result.target)) }
                    }
                }
                SpikyIconButton(systemImage: "house.fill", label: app.text("pause.home"), tone: .wood, size: isShort ? 48 : 54) {
                    leave { app.goHome() }
                }
            }
        }
        .padding(.top, 4)
    }

    // MARK: Facts

    private var cast: [Neighbor] {
        // The hedgehogs of the board just won (PlayScreen fills `result.cast`), favourite first when it played.
        var board: [Neighbor] = []
        for neighbor in result.cast where !board.contains(neighbor) && neighbor != .snooze {
            board.append(neighbor)
        }
        if board.count >= 3 {
            let favourite = app.frontNeighbor
            if let index = board.firstIndex(of: favourite), index > 0 {
                board.remove(at: index)
                board.insert(favourite, at: 0)
            }
            return [board[1], board[0], board[2]]
        }
        let progress = app.progress
        var people = [app.frontNeighbor]
        for neighbor in Neighbor.movedIn(seeds: progress.seeds, hasPass: app.services.store.isPass)
        where !people.contains(neighbor) && neighbor != .snooze {
            people.append(neighbor)
        }
        for filler in [Neighbor.granny, .fern, .bramble] where !people.contains(filler) {
            people.append(filler)
        }
        // Favourite in the middle.
        return [people[1], people[0], people[2]]
    }

    /// Progress towards the next neighbor, measured before and after this win's seeds.
    /// A neighbor who moved in with this win (GardenCatalog.arrivals: Fern after level 3, Snooze at 220) comes first.
    private var neighborStep: (neighbor: Neighbor, from: Double, to: Double, movedIn: Bool)? {
        let now = app.progress.seeds
        let before = max(0, now - result.seeds)
        if let arrived = GardenCatalog.arrivals(from: before, to: now).last, let needed = arrived.seedsNeeded {
            let previous = Neighbor.allCases.compactMap { $0.seedsNeeded }.filter { $0 < needed }.max() ?? 0
            let span = Double(max(1, needed - previous))
            return (arrived, min(1, max(0, Double(before - previous) / span)), 1, true)
        }
        guard let next = Neighbor.next(seeds: before), let needed = next.seedsNeeded else { return nil }
        let previous = Neighbor.allCases.compactMap { $0.seedsNeeded }.filter { $0 <= before }.max() ?? 0
        let span = Double(max(1, needed - previous))
        return (next, Double(before - previous) / span, min(1, Double(now - previous) / span), now >= needed)
    }

    private var extraLine: String? {
        guard case .journey(let level) = result.target, result.isFirstWin else { return nil }
        if level >= app.levels.count { return app.text("win.last") }
        if level % Chapter.levelsPerChapter == 0 {
            return app.text("win.chapter", ["chapter": app.text("chapter.\(level / Chapter.levelsPerChapter + 1)")])
        }
        return nil
    }

    private var mainTitle: String {
        switch result.target {
        case .daily: return app.text("common.done")
        case .journey: return nextRoute == nil ? app.text("pause.home") : app.text("win.next")
        case .quick: return app.text("win.next")
        }
    }

    /// The board after this one: the next level, the next Quick Game garden, or nothing after a daily garden.
    private var nextRoute: AppRoute? {
        switch result.target {
        case .journey(let level):
            return level < app.levels.count ? .play(.journey(level: level + 1)) : nil
        case .daily:
            return nil
        case .quick(let run):
            // Hearts carry over, and a "Keep going" used in this garden stays used for the rest of the run.
            let next = run.nextGarden(
                heartsLeft: result.heartsLeft,
                revivesThisGarden: app.session?.revives ?? 0,
                rules: app.rules
            )
            return .play(.quick(next))
        }
    }

    // MARK: Actions

    private func begin() {
        guard title.isEmpty else { return }
        title = app.text("win.title")
        hogsIn = true
        let gap = theme.seconds("starGap")
        let sounds: [SoundName] = [.star1, .star2, .star3]
        for index in 0..<min(3, result.stars) {
            later(Double(index + 1) * gap + 0.06) {
                app.services.audio.play(sounds[index])
                app.services.haptics.tap()
            }
        }
        if let step = neighborStep {
            barValue = step.from
            later(0.9) {
                withAnimation(.easeOut(duration: 0.6)) { barValue = step.to }
                if step.movedIn {
                    later(0.7) {
                        app.services.audio.play(.unlock)
                        app.services.haptics.success()
                    }
                }
            }
        }
        countCoins(from: 0, to: result.coins, delay: 0.5)
        later(2.6) { askForReviewIfRight() }
        UIAccessibility.post(notification: .announcement, argument: "\(title) \(result.stars) / 3")
    }

    private func countCoins(from start: Int, to end: Int, delay: Double) {
        guard end > start else { shownCoins = end; return }
        if reduceMotion {
            shownCoins = end
            return
        }
        // 8 coins fly to the number while it counts up (GAME-DESIGN 12).
        later(delay) { coinFlights += 1 }
        let steps = min(20, end - start)
        for index in 1...steps {
            later(delay + 0.3 + Double(index) * 0.035) {
                withAnimation(.easeOut(duration: 0.05)) {
                    shownCoins = start + (end - start) * index / steps
                }
                if index == steps { app.services.audio.play(.coin, volume: 0.7) }
            }
        }
    }

    private func goOn() {
        leave {
            switch result.target {
            case .daily:
                app.goHome()
                app.go(.daily)
            default:
                if let next = nextRoute {
                    app.replace(with: next)
                } else {
                    app.goHome()
                }
            }
        }
    }

    /// Every way out: the consent questions first if they are due (after level 3), then where the player wanted to go.
    private func leave(_ go: @escaping @MainActor () -> Void) {
        guard !isLeaving, !isBusy else { return }
        isLeaving = true
        Task { @MainActor in
            await app.askConsentAfterWin(result.target)
            go()
        }
    }

    /// Apple's rating question: only on the panel of a good win, never right after an ad (R01-04). ReviewPrompt and
    /// the "review" block of remote_config.json decide.
    private func askForReviewIfRight() {
        guard case .journey(let level) = result.target, app.overlay == .win(result), app.cover == nil,
              !isBusy, !isLeaving, !app.services.director.isShowingAd else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let save = app.services.save
        let facts = ReviewPrompt.Facts(
            didWin: true,
            stars: result.stars,
            level: level,
            dayNumber: DayClock.dayNumber(of: Date(), installedAt: save.data.installedAt),
            adWasJustShown: result.sawAd || doubled,
            lastAskedAt: save.data.lastReviewAskAt,
            lastAskedVersion: save.data.lastReviewVersion,
            currentVersion: version,
            now: Date()
        )
        guard ReviewPrompt.shouldAsk(facts, rules: app.services.config.values.review) else { return }
        save.update { data in
            data.lastReviewAskAt = Date()
            data.lastReviewVersion = version
        }
        app.services.analytics.log(.reviewAsked(level: level))
        requestReview()
    }

    /// Reward ad through the money API, which pays this win's Coins once more. Once per win (`doubled`).
    private func doubleCoins() async {
        guard !isBusy, !doubled else { return }
        isBusy = true
        defer { isBusy = false }
        note = nil
        let reward = await app.watchReward(.doubleCoins(result.coins))
        if reward.isEarned {
            doubled = true
            countCoins(from: result.coins, to: result.coins * 2, delay: 0.1)
        } else {
            note = reward.message
        }
    }

    private func later(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            action()
        }
    }
}

/// Eight coins fly from above into the coin beside the number. Each change of `flights` starts them once.
private struct CoinShower: View {
    let flights: Int

    private struct Flight {
        var way: CGFloat = 0
        var alpha: Double = 0
    }

    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { index in
                coin(index)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func coin(_ index: Int) -> some View {
        let startX = CGFloat(index) * 26 - 60
        let startY: CGFloat = index.isMultiple(of: 2) ? -120 : -84
        let wait = 0.01 + Double(index) * 0.04
        return Image("coin")
            .resizable()
            .scaledToFit()
            .frame(width: 26, height: 26)
            .keyframeAnimator(initialValue: Flight(), trigger: flights) { content, value in
                content
                    .offset(x: startX * (1 - value.way), y: startY * (1 - value.way))
                    .opacity(value.alpha)
            } keyframes: { _ in
                KeyframeTrack(\.way) {
                    LinearKeyframe(CGFloat(0), duration: wait)
                    CubicKeyframe(CGFloat(1), duration: 0.42)
                }
                KeyframeTrack(\.alpha) {
                    LinearKeyframe(0.0, duration: wait)
                    LinearKeyframe(1.0, duration: 0.06)
                    LinearKeyframe(1.0, duration: 0.32)
                    LinearKeyframe(0.0, duration: 0.04)
                }
            }
    }
}

/// Soft honey rays behind the win panel. Turns slowly unless Reduce Motion is on.
private struct Rays: View {
    let spins: Bool

    @Environment(\.theme) private var theme
    @State private var angle = 0.0

    var body: some View {
        GeometryReader { space in
            let side = max(space.size.width, space.size.height) * 1.6
            ZStack {
                ForEach(0..<12, id: \.self) { index in
                    Ray()
                        .fill(theme.paint("honeyHi").opacity(0.16))
                        .frame(width: side, height: side)
                        .rotationEffect(.degrees(Double(index) * 30))
                }
            }
            .rotationEffect(.degrees(angle))
            .position(x: space.size.width / 2, y: space.size.height * 0.3)
        }
        .accessibilityHidden(true)
        .onAppear {
            guard spins else { return }
            withAnimation(.linear(duration: 40).repeatForever(autoreverses: false)) { angle = 360 }
        }
    }
}

private struct Ray: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        path.move(to: center)
        path.addLine(to: CGPoint(x: rect.midX - rect.width * 0.06, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX + rect.width * 0.06, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
