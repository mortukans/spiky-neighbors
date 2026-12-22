import SwiftUI

/// 14 Twist card: title sign, small live demo board, two sentences, Got it.
struct TwistScreen: View {
    @EnvironmentObject private var app: AppModel
    let intro: TwistIntro

    init(intro: TwistIntro) {
        self.intro = intro
    }

    var body: some View {
        ScreenStub(app.text("intro.\(intro.key).title"), isOverlay: true) {
            Text(app.text("intro.\(intro.key).text"))
                .multilineTextAlignment(.center)
            Button(app.text("common.gotit")) {
                app.updateProgress { progress in
                    if !progress.seenIntros.contains(intro.key) { progress.seenIntros.append(intro.key) }
                }
                app.dismissOverlay()
            }
        }
    }
}
