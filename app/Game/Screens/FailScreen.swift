import SwiftUI
import UIKit

/// 17 Fail. Worried Bramble, empty hearts, how many are still without a home.
/// 1 more heart (reward ad) goes back to the board with no other ad. Try again and Home run the interstitial first.
/// Friendly, never a punishment: the extra heart is the biggest button, Try again is easy to find.
struct FailScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy
    @Environment(\.theme) private var theme
    @State private var note: String?
    @State private var isBusy = false

    var body: some View {
        SpikyOverlayContainer {
            SpikyPanel(title: app.text("fail.title"), topper: "hog_bramble_worried", topperHeight: 130) {
                HStack(spacing: 14) {
                    ForEach(0..<3, id: \.self) { _ in
                        Image("heart_empty").resizable().scaledToFit().frame(width: 50, height: 50)
                    }
                }
                .accessibilityHidden(true)
                if let left = hedgehogsLeft {
                    Text(app.text("fail.text", ["n": String(left)]))
                        .font(theme.font(.bodyBold, size: theme.typeSize("body") + 3))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 8) {
                    if canRevive {
                        if canReviveWithAd {
                            Button {
                                Task { await revive() }
                            } label: {
                                SpikyButtonLabel(title: app.text("fail.revive"), asset: "heart_full", isAd: true)
                            }
                            .buttonStyle(SpikyButtonStyle(tone: .green, height: 66, fontSize: 28))
                        }
                        Button(action: reviveWithCoins) {
                            SpikyButtonLabel(title: app.text("fail.coins", ["n": app.rules.reviveCoins.spikyFormatted]), asset: "coin")
                        }
                        .buttonStyle(SpikyButtonStyle(tone: .honey, height: 54, fontSize: 22))
                    }
                    Button {
                        Task { await leave(again: true) }
                    } label: {
                        SpikyButtonLabel(title: isQuick ? app.text("common.done") : app.text("fail.retry"), systemImage: isQuick ? "checkmark" : "arrow.counterclockwise")
                    }
                    .buttonStyle(SpikyButtonStyle(tone: canRevive ? .sky : .green, height: 56, fontSize: 24))
                    if !isQuick {
                        Button {
                            Task { await leave(again: false) }
                        } label: {
                            SpikyButtonLabel(title: app.text("fail.home"), systemImage: "house.fill")
                        }
                        .buttonStyle(SpikyButtonStyle(tone: .wood, height: 50, fontSize: 20))
                    }
                }
                if let note = note {
                    Text(note)
                        .font(theme.font(.body, size: theme.typeSize("small") + 1))
                        .foregroundStyle(theme.paint("inkSoft"))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .disabled(isBusy)
        .onAppear {
            UIAccessibility.post(notification: .announcement, argument: app.text("fail.title"))
        }
    }

    private var target: PlayTarget? {
        if case .play(let target) = app.current { return target }
        return nil
    }

    private var isQuick: Bool {
        if case .quick = target { return true }
        return false
    }

    /// One extra heart per board (GAME-DESIGN section 2, MONETIZATION section 3). Quick Game: one "Keep going" per run,
    /// counting the ones used in earlier gardens (`QuickRun.keepGoingUsed`) and in this one (`session.revives`).
    private var canRevive: Bool {
        guard app.session != nil, app.canOfferExtraHeart else { return false }
        if case .quick(let run) = target {
            return run.canKeepGoing(
                revivesThisGarden: app.session?.revives ?? 0,
                limit: app.services.config.values.ads.endlessContinuesPerRun
            )
        }
        return true
    }

    /// The reward-ad button: also off when reward ads are switched off remotely (Quick Game, AdPacer).
    private var canReviveWithAd: Bool {
        if case .quick(let run) = target {
            return app.canOfferKeepGoing(runSoFar(run))
        }
        return true
    }

    /// The run with this garden's "Keep going" counted too.
    private func runSoFar(_ run: QuickRun) -> QuickRun {
        var copy = run
        copy.keepGoingUsed += app.session?.revives ?? 0
        return copy
    }

    /// Every row has k hedgehogs, so a board holds n x k. The session's fail score is the number placed.
    private var hedgehogsLeft: Int? {
        guard let target = target, case .some(.failed(let placed)) = app.session?.report else { return nil }
        let total: Int
        switch target {
        case .journey(let level):
            guard let board = app.record(level: level)?.level else { return nil }
            total = board.solution.count
        case .daily(let seed):
            // Same weekday rule as BoardLoader.daily: from the seed, not the clock.
            let weekday = DailyCalendar.weekday(seed: seed) ?? DayClock.calendar.component(.weekday, from: Date())
            let spec = BoardPlan.daily(weekday: weekday)
            total = spec.n * spec.k
        case .quick(let run):
            total = run.spec.n * run.spec.k
        }
        return max(1, total - placed)
    }

    private func revive() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        note = nil
        // Pays nothing itself: the heart comes back here (`session.revive()`), straight to the board, no other ad.
        let result = await app.watchReward(isQuick ? .keepGoing : .extraHeart)
        if result.isEarned {
            giveHeart(by: "ad")
        } else {
            note = result.message
        }
    }

    private func reviveWithCoins() {
        // The panel fades out for a moment after the first tap: only a lost board can be paid for (R01 B-024).
        guard !isBusy, canRevive, case .failed? = app.session?.report else { return }
        guard economy.spendCoins(app.rules.reviveCoins, item: "revive") else {
            note = app.text("shop.notenough")
            return
        }
        giveHeart(by: "coins")
    }

    /// Straight back to the board, no other ad.
    private func giveHeart(by source: String) {
        if let session = app.session {
            app.services.analytics.log(.levelRevived(mode: session.mode.rawValue, level: session.level))
            app.services.analytics.log(.custom(name: "revive", params: ["id": String(session.level), "by": source]))
            session.revive()
        }
        app.services.haptics.success()
        app.dismissOverlay()
    }

    private func leave(again: Bool) async {
        guard !isBusy, let target = target else { return }
        isBusy = true
        await app.finishFail(target)
        isBusy = false
        if case .quick(let run) = target {
            var summary = RunSummary(endOf: run, rules: app.rules)
            summary.isBest = summary.gardens > app.progress.quickBestBefore
            app.replace(with: .runOver(summary))
        } else if again {
            app.replace(with: .play(target))
        } else {
            app.goHome()
        }
    }
}
