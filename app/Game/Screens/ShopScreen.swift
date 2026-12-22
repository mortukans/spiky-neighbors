import SwiftUI

/// 26 Shop. Pass card, free Coins, three Coin packs, helpers, Remove Ads forever, Restore.
struct ShopScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy

    var body: some View {
        ScreenStub(app.text("shop.title")) {
            Text("Coins \(economy.coins)")
            Button(app.text("shop.pass.title")) { app.go(.noAdsPass(from: "shop")) }
            Button(app.text("common.back")) { app.back() }
        }
    }
}
