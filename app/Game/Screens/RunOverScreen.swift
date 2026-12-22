import SwiftUI

/// 22 Run over. This run, best run, New run, Home.
struct RunOverScreen: View {
    @EnvironmentObject private var app: AppModel
    let summary: RunSummary

    init(summary: RunSummary) {
        self.summary = summary
    }

    var body: some View {
        ScreenStub(app.text("quick.over")) {
            Text("\(summary.gardens)")
            Button(app.text("quick.again")) { app.replace(with: .quickGame) }
            Button(app.text("pause.home")) { app.goHome() }
        }
    }
}
