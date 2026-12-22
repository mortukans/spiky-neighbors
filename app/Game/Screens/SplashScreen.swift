import SwiftUI

/// 01 Splash. Logo, tagline, three neighbors, loading bar. 1.7 s, then onboarding or home. Never an ad here.
struct SplashScreen: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        ScreenStub("Spiky Neighbors") {
            Text(app.text("splash.loading"))
            ProgressView()
        }
        .task {
            try? await Task.sleep(nanoseconds: 1_700_000_000)
            guard app.current == .splash else { return }
            app.reset(to: app.tutorialDone ? .home : .onboarding)
        }
    }
}
