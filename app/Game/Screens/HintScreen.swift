import SwiftUI

/// 13 Hint, as an overlay. The live hint card is drawn by SpikyBoardView (it needs the board and dims it);
/// this overlay explains what a hint does when it is opened from outside the board (for example from the shop).
struct HintScreen: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Image("hog_bramble_think").resizable().scaledToFit()
                .frame(width: 112)
                .padding(.leading, -12)
                .padding(.bottom, 10)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text(app.text("hint.title"))
                    .font(theme.playFont("display", size: 20))
                    .foregroundStyle(PlayTone.ruleGreen)
                    .accessibilityAddTraits(.isHeader)
                Text(app.text("refill.hint.text"))
                    .font(theme.playFont("body", size: 17))
                    .foregroundStyle(theme.playColor("ink"))
                    .fixedSize(horizontal: false, vertical: true)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                Button(app.text("common.gotit")) {
                    app.services.audio.play(.button, volume: 0.6)
                    app.dismissOverlay()
                }
                .buttonStyle(ChunkyButtonStyle(tone: .green, height: 52))
            }
            .padding(.trailing, 18)
            .padding(.vertical, 18)
        }
        .paperPanel(radius: 26)
        .frame(maxWidth: 420)
        .padding(.horizontal, 14)
    }
}
