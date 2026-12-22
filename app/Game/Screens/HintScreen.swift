import SwiftUI

/// 13 Hint, as an overlay. The live hint card is drawn by SpikyBoardView (it needs the board);
/// this overlay is for opening a hint explanation from outside the board.
struct HintScreen: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        ScreenStub(app.text("hint.title"), isOverlay: true) {
            Button(app.text("common.gotit")) { app.dismissOverlay() }
        }
    }
}
