import SwiftUI

/// 15 Paused. Keep playing, How to play, Start again, Home, three switches. Never an ad when it opens.
struct PauseScreen: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        ScreenStub(app.text("pause.title"), isOverlay: true) {
            Button(app.text("pause.resume")) { app.dismissOverlay() }
            Button(app.text("pause.rules")) { app.go(.howToPlay) }
            Button(app.text("pause.restart")) {
                if case .play(let target) = app.current { app.replace(with: .play(target)) }
            }
            Button(app.text("pause.home")) { app.goHome() }
        }
    }
}
