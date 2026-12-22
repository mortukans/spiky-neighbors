import SwiftUI

/// 22 Run over. This run, best run, New run, Home. The interstitial (if the rules allow one) already ran in
/// AppModel.finishFail before this screen opened. Saves the run once (SaveData.bestScores["quick"]).
struct RunOverScreen: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    let summary: RunSummary

    @State private var best = 0
    @State private var isBest = false
    @State private var isSaved = false

    init(summary: RunSummary) {
        self.summary = summary
    }

    var body: some View {
        let palette = MetaPalette(theme: theme)
        ZStack {
            Image("scene_pumpkin").resizable().scaledToFill().ignoresSafeArea().accessibilityHidden(true)
            ScrollView {
                VStack(spacing: 16) {
                    Spacer(minLength: 24)
                    Image("hog_bramble_asleep").resizable().scaledToFit().frame(height: 130)
                        .accessibilityHidden(true)
                    MetaCard(padding: 20) {
                        VStack(spacing: 14) {
                            Text(app.text("quick.over"))
                                .font(theme.font(.display, size: 32))
                                .foregroundStyle(palette.ink)
                                .accessibilityAddTraits(.isHeader)
                            Text(app.text("quick.over.text", ["n": String(summary.gardens)]))
                                .font(theme.font(.bodyBold, size: 18))
                                .foregroundStyle(palette.inkSoft)
                                .multilineTextAlignment(.center)
                            HStack(spacing: 12) {
                                RunOverStat(value: summary.gardens, label: app.text("quick.this"), isGold: isBest)
                                RunOverStat(value: best, label: app.text("quick.best"), isGold: false)
                            }
                            if isBest && summary.gardens > 0 {
                                Text(app.text("quick.newbest"))
                                    .font(theme.font(.display, size: 22))
                                    .foregroundStyle(palette.color("greenDeep", .success))
                            }
                            if coins > 0 {
                                HStack(spacing: 6) {
                                    Image("coin").resizable().scaledToFit().frame(width: 24, height: 24)
                                        .accessibilityHidden(true)
                                    Text(app.text("quick.earned", ["n": String(coins)]))
                                        .font(theme.font(.bodyBold, size: 17))
                                        .foregroundStyle(palette.ink)
                                }
                                .accessibilityElement(children: .combine)
                            }
                            Button(app.text("quick.again"), action: newRun)
                                .buttonStyle(MetaButtonStyle(theme: theme, tone: .green, height: 60, fontSize: 26))
                            Button(app.text("pause.home")) { app.goHome() }
                                .buttonStyle(MetaButtonStyle(theme: theme, tone: .wood, height: 52, fontSize: 20))
                        }
                    }
                }
                .padding(.horizontal, palette.side + 8)
                .padding(.bottom, 24)
            }
        }
        .onAppear(perform: save)
    }

    private var coins: Int {
        return summary.coins > 0 ? summary.coins : QuickRunRules.runCoins(gardens: summary.gardens, rules: app.rules)
    }

    private func save() {
        guard !isSaved else { return }
        isSaved = true
        let economy = app.services.economy
        let newBest = economy.recordEndlessRun(mode: QuickRunRules.bestScoreKey, score: summary.gardens)
        isBest = newBest || summary.isBest
        best = app.services.save.data.bestScores[QuickRunRules.bestScoreKey] ?? summary.gardens
        app.services.analytics.log(.custom(name: "quick_over", params: ["gardens": String(summary.gardens)]))
        if isBest && summary.gardens > 0 {
            app.services.audio.play(.unlock)
            app.services.haptics.success()
        }
    }

    /// Back to the options if they are right below, otherwise open them here.
    private func newRun() {
        app.services.haptics.tap()
        if case .quickGame? = app.stack.dropLast().last {
            app.back()
        } else {
            app.replace(with: .quickGame)
        }
    }
}

private struct RunOverStat: View {
    @Environment(\.theme) private var theme
    let value: Int
    let label: String
    let isGold: Bool

    var body: some View {
        let palette = MetaPalette(theme: theme)
        VStack(spacing: 2) {
            Text(String(value))
                .font(theme.font(.display, size: 36))
                .foregroundStyle(palette.ink)
                .monospacedDigit()
            Text(label)
                .font(theme.font(.bodyBold, size: 15))
                .foregroundStyle(palette.inkSoft)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(isGold ? palette.color("honeyHi", .accent).opacity(0.6) : palette.white.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(palette.paperEdge, lineWidth: 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value)")
    }
}
