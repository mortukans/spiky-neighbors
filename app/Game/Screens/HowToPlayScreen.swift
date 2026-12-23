import SwiftUI

/// 19 How to play. Four rules with pictures, Got it.
struct HowToPlayScreen: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        SpikyOverlayContainer {
            SpikyPanel(title: app.text("rules.title"), onClose: { close() }) {
                VStack(alignment: .leading, spacing: 12) {
                    rule(1) { RuleGrid(cells: [[0, 1, 0, 0], [0, 0, 0, 1], [1, 0, 0, 0], [0, 0, 1, 0]]) }
                    rule(2) { RuleGrid(cells: [[2, 2, 2, 0], [2, 1, 2, 0], [2, 2, 2, 0], [0, 0, 0, 0]]) }
                    rule(3) { Image("pebble").resizable().scaledToFit().padding(10) }
                    rule(4) { Image("heart_full").resizable().scaledToFit().padding(10) }
                }
                Button(action: close) {
                    SpikyButtonLabel(title: app.text("common.gotit"))
                }
                .buttonStyle(SpikyButtonStyle(tone: .green, height: 58, fontSize: 26))
                .padding(.top, 4)
            }
        }
        .onAppear { app.services.audio.play(.popup, volume: 0.8) }
    }

    private func rule<Picture: View>(_ number: Int, @ViewBuilder picture: () -> Picture) -> some View {
        HStack(spacing: 12) {
            picture()
                .frame(width: 66, height: 66)
                .background {
                    if number <= 2 {
                        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(SpikyShade.hex(0x6B4128))
                    }
                }
                .accessibilityHidden(true)
            Text(app.text("rules.\(number)"))
                .font(theme.font(.bodyBold, size: theme.typeSize("body") + 1))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Opened from Pause over a board: back to Pause. Elsewhere: close.
    private func close() {
        if case .play = app.current {
            app.go(.pause)
        } else {
            app.dismissOverlay()
        }
    }
}

/// The small 4x4 pictures of `mini` in ui.js: 1 = hedgehog, 2 = nobody may live here.
private struct RuleGrid: View {
    let cells: [[Int]]

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<cells.count, id: \.self) { row in
                HStack(spacing: 2) {
                    ForEach(0..<cells[row].count, id: \.self) { col in
                        cell(cells[row][col])
                    }
                }
            }
        }
        .padding(5)
    }

    private func cell(_ value: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(value == 2 ? SpikyShade.hex(0xE08A80) : SpikyShade.hex(0xB5E07A))
            if value == 1 {
                Image("hog_bramble_idle").resizable().scaledToFit()
            } else if value == 2 {
                Image(systemName: "xmark")
                    .font(.system(size: 7, weight: .black))
                    .foregroundStyle(theme.paint("white"))
            }
        }
        .frame(width: 13, height: 13)
    }
}
