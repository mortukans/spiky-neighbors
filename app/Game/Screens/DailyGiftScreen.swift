import SwiftUI

/// 29 Daily gift. 30 Coins and 1 hint, Take it twice (reward ad: 60 Coins and 2 hints), Take it.
/// Pass holders get 50 Coins more (MONETIZATION.md section 3 and 4). Once a day (Economy.claimDailyGift).
struct DailyGiftScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var note: String?
    @State private var isBusy = false
    @State private var got: (coins: Int, hints: Int)?
    @State private var wiggle = false

    var body: some View {
        let palette = MetaPalette(theme: theme)
        let isReady = economy.isDailyGiftReady() && got == nil
        VStack(spacing: 14) {
            Text(app.text("gift.title"))
                .font(theme.font(.display, size: 30))
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
            Image("gift").resizable().scaledToFit().frame(width: 120, height: 120)
                .rotationEffect(.degrees(wiggle && !isCalm ? 6 : 0))
                .accessibilityHidden(true)
            Text(app.text("gift.text"))
                .font(theme.font(.bodyBold, size: 17))
                .foregroundStyle(palette.inkSoft)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            rewards(factor: 1)
            if store.isPass {
                Text(app.text("gift.pass", ["n": String(app.services.config.values.economy.passDailyCoins)]))
                    .font(theme.font(.bodyBold, size: 15))
                    .foregroundStyle(palette.color("plum", .accent))
            }
            if let got = got {
                Text(app.text("gift.got", ["coins": String(got.coins), "hints": String(got.hints)]))
                    .font(theme.font(.display, size: 19))
                    .foregroundStyle(palette.color("greenDeep", .success))
                    .multilineTextAlignment(.center)
                Button(app.text("common.continue")) { app.dismissOverlay() }
                    .buttonStyle(MetaButtonStyle(theme: theme, tone: .green, height: 54, fontSize: 21))
            } else if isReady {
                Button {
                    Task { await takeTwice() }
                } label: {
                    Label(app.text("gift.double"), systemImage: "play.rectangle.fill")
                }
                .buttonStyle(MetaButtonStyle(theme: theme, tone: .green, height: 56, fontSize: 21))
                Button(app.text("gift.take")) { take(factor: 1) }
                    .buttonStyle(MetaButtonStyle(theme: theme, tone: .honey, height: 50, fontSize: 19))
            } else {
                MetaNote(text: app.text("gift.done"))
                Button(app.text("common.close")) { app.dismissOverlay() }
                    .buttonStyle(MetaButtonStyle(theme: theme, tone: .wood, height: 50, fontSize: 19))
            }
            if let note = note {
                MetaNote(text: note)
            }
        }
        .padding(22)
        .frame(maxWidth: 380)
        .background(RoundedRectangle(cornerRadius: palette.panelRadius, style: .continuous).fill(palette.paper))
        .overlay(RoundedRectangle(cornerRadius: palette.panelRadius, style: .continuous).strokeBorder(palette.paperEdge, lineWidth: 3))
        .padding(20)
        .disabled(isBusy)
        .metaAnnounce(note)
        .onAppear {
            app.services.audio.play(.popup)
            guard !isCalm else { return }
            withAnimation(.easeInOut(duration: 0.5).repeatCount(3, autoreverses: true)) { wiggle = true }
        }
    }

    private var isCalm: Bool {
        return reduceMotion || app.progress.lessMotion
    }

    private var giftCoins: Int {
        let next = economy.nextGiftCoins
        return next > 0 ? next : app.rules.giftCoins
    }

    private func rewards(factor: Int) -> some View {
        let palette = MetaPalette(theme: theme)
        return HStack(spacing: 18) {
            HStack(spacing: 6) {
                Image("coin").resizable().scaledToFit().frame(width: 34, height: 34)
                Text(String(giftCoins * factor)).font(theme.font(.display, size: 26))
            }
            HStack(spacing: 6) {
                Image("hint").resizable().scaledToFit().frame(width: 34, height: 34)
                Text(String(app.rules.giftHints * factor)).font(theme.font(.display, size: 26))
            }
        }
        .foregroundStyle(palette.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(giftCoins * factor) \(app.text("common.coins")), \(app.rules.giftHints * factor) \(app.text("play.hint"))")
    }

    // MARK: Actions

    private func take(factor: Int) {
        let coins = economy.claimDailyGift()
        guard coins > 0 else {
            note = app.text("gift.done")
            return
        }
        var total = coins
        if factor > 1 {
            economy.addCoins(coins * (factor - 1), source: "daily_gift_x2")
            total += coins * (factor - 1)
        }
        let hints = app.rules.giftHints * factor
        economy.addBooster(Economy.hintKey, count: hints)
        total += economy.claimPassGift(isPass: store.isPass)
        app.services.audio.play(.unlock)
        app.services.haptics.success()
        got = (total, hints)
    }

    private func takeTwice() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        note = nil
        let outcome = await app.services.watchRewarded(.dailyGiftDouble)
        if let text = metaRewardNote(outcome, text: app.text) {
            note = text
            return
        }
        take(factor: 2)
    }
}
