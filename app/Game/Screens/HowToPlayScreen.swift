import SwiftUI

/// 19 How to play. Four rules with pictures, Got it.
struct HowToPlayScreen: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        ScreenStub(app.text("rules.title"), isOverlay: true) {
            Text(app.text("rules.1"))
                .multilineTextAlignment(.center)
            Button(app.text("common.gotit")) { app.dismissOverlay() }
        }
    }
}
