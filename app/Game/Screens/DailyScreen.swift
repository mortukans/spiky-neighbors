import SwiftUI

/// 20 Daily Garden. Day streak, best streak, month calendar with a plant on finished days, reward, Play today.
struct DailyScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy

    var body: some View {
        ScreenStub(app.text("daily.title")) {
            Text(app.text("daily.streak") + " \(economy.currentStreak())")
            Button(app.text("daily.play")) {
                app.go(.play(.daily(seed: DayClock.seed(for: Date()))))
            }
            .disabled(economy.isDailyDone())
            Button(app.text("common.back")) { app.back() }
        }
    }
}
