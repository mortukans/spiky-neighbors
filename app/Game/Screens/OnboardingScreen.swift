import SwiftUI

/// 02 to 04 Onboarding: three played steps on the 4x4 board `TUT` of ui.js. Winning step 3 opens level 1.
struct OnboardingScreen: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        ScreenStub(app.text("onb.1.title")) {
            Text(app.text("onb.1.text"))
                .multilineTextAlignment(.center)
            Button(app.text("home.play")) {
                app.finishTutorial()
                app.reset(to: .home)
                app.go(.play(.journey(level: 1)))
            }
            Button(app.text("onb.skip")) {
                app.finishTutorial()
                app.reset(to: .home)
            }
        }
    }
}
