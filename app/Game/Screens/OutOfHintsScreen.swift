import SwiftUI

/// 18 Out of hints / out of sniffs. What it does, Get 1 free (reward ad), Buy 3 for Coins. Back to the board.
struct OutOfHintsScreen: View {
    @EnvironmentObject private var app: AppModel
    let helper: Helper

    init(helper: Helper) {
        self.helper = helper
    }

    var body: some View {
        ScreenStub(app.text(helper == .hint ? "refill.hint.title" : "refill.sniff.title"), isOverlay: true) {
            Text(app.text(helper == .hint ? "refill.hint.text" : "refill.sniff.text"))
                .multilineTextAlignment(.center)
            Button(app.text("common.close")) { app.dismissOverlay() }
        }
    }
}
