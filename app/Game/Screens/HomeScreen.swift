import SwiftUI

/// 05 Home. Logo, Coins, streak, settings, neighbors, No-ads sign, gift, chapter progress, Play, four tiles.
struct HomeScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store

    var body: some View {
        ScreenStub("Spiky Neighbors") {
            Text("Coins \(economy.coins)")
            Button(app.text("home.play") + " " + app.text("home.level", ["n": String(app.nextLevel)])) {
                app.go(.play(.journey(level: app.nextLevel)))
            }
            Button(app.text("map.title")) {
                app.go(.gardenPath(chapter: Chapter(level: app.nextLevel).rawValue))
            }
            Button(app.text("home.daily")) { app.go(.daily) }
            Button(app.text("home.quick")) { app.go(.quickGame) }
            Button(app.text("home.garden")) { app.go(.myGarden(.neighbors)) }
            Button(app.text("home.shop")) { app.go(.shop) }
            if economy.isDailyGiftReady() {
                Button(app.text("home.gift")) { app.go(.dailyGift) }
            }
            if !store.isAdFree {
                Button(app.text("shop.pass.title")) { app.go(.noAdsPass(from: "home")) }
            }
            Button(app.text("settings.title")) { app.go(.settings) }
        }
    }
}
