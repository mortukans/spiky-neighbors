import SwiftUI

/// 16 Win. Title, stars, three hedgehogs of this board, Coins, seeds, progress to the next neighbor,
/// Next, Double Coins (reward ad), Home. The interstitial already ran before this opens (AppModel.finishWin).
struct WinScreen: View {
    @EnvironmentObject private var app: AppModel
    let result: WinResult

    init(result: WinResult) {
        self.result = result
    }

    var body: some View {
        ScreenStub(app.text("win.title"), isOverlay: true) {
            Text("\(result.stars) / 3")
            Text("\(result.coins) " + app.text("win.coins"))
            if let next = nextRoute {
                Button(app.text("win.next")) { app.replace(with: next) }
            }
            Button(app.text("pause.home")) { app.goHome() }
        }
    }

    /// The board after this one: the next level, the next Quick Game garden, or nothing after a daily garden.
    private var nextRoute: AppRoute? {
        switch result.target {
        case .journey(let level):
            return level < app.levels.count ? .play(.journey(level: level + 1)) : nil
        case .daily:
            return nil
        case .quick(var run):
            run.hearts = SpikyRewards.quickHearts(after: run.garden, hearts: result.heartsLeft, rules: app.rules)
            run.garden += 1
            return .play(.quick(run))
        }
    }
}
