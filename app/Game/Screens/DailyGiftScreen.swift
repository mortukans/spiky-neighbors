import SwiftUI

/// 29 Daily gift. 30 Coins and 1 hint, Take it twice (reward ad), Take it.
struct DailyGiftScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy

    var body: some View {
        ScreenStub(app.text("gift.title"), isOverlay: true) {
            Button(app.text("gift.take")) {
                if economy.claimDailyGift() > 0 {
                    economy.addBooster(Economy.hintKey, count: app.rules.giftHints)
                }
                app.dismissOverlay()
            }
        }
    }
}
