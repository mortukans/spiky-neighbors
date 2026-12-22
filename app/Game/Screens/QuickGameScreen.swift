import SwiftUI

/// 21 Quick Game. Size 5 to 10, Easy, Medium, Hard, Two per row (9 and 10 only), best run, Start.
struct QuickGameScreen: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        ScreenStub(app.text("quick.title")) {
            Button(app.text("quick.start")) {
                app.go(.play(.quick(QuickRun(seed: UInt32.random(in: 1...UInt32.max)))))
            }
            Button(app.text("common.back")) { app.back() }
        }
    }
}
