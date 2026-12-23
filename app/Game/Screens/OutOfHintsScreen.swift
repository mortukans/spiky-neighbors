import SwiftUI

/// 18 Out of hints / out of sniffs. What it does, Get 1 free (reward ad), Buy 3 for Coins. Back to the board.
/// Coins are only spent when the player taps Buy here; the board never charges on its own (ISSUES SN-DEV-004).
struct OutOfHintsScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy
    @Environment(\.theme) private var theme
    let helper: Helper

    @State private var note: String?
    @State private var isBusy = false

    init(helper: Helper) {
        self.helper = helper
    }

    private var price: Int {
        return helper == .hint ? app.rules.threeHintsCoins : app.rules.threeSniffsCoins
    }

    var body: some View {
        VStack(spacing: 0) {
            PlayWoodSign(text: app.text(helper == .hint ? "refill.hint.title" : "refill.sniff.title"))
                .padding(.horizontal, 30)
                .zIndex(1)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 16) {
                picture
                Text(app.text(helper == .hint ? "refill.hint.text" : "refill.sniff.text"))
                    .font(theme.playFont("body", size: 18))
                    .foregroundStyle(theme.playColor("ink"))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                if let note = note {
                    Text(note)
                        .font(theme.playFont("bodyBold", size: 15))
                        .foregroundStyle(theme.playColor("coralLip"))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
                Button {
                    Task { await watch() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 22, weight: .heavy))
                        Text(app.text("refill.watch"))
                    }
                }
                .buttonStyle(ChunkyButtonStyle(tone: .green, height: 58))
                Button {
                    buy()
                } label: {
                    HStack(spacing: 8) {
                        Image("coin").resizable().scaledToFit().frame(width: 30, height: 30)
                        Text(app.text(helper == .hint ? "refill.buy" : "refill.sniff.buy"))
                        Text("\(price)")
                            .font(theme.playFont("display", size: 17))
                    }
                }
                .buttonStyle(ChunkyButtonStyle(tone: .honey, height: 58))
                .accessibilityLabel("\(app.text(helper == .hint ? "refill.buy" : "refill.sniff.buy")), \(app.text("play.a11y.coins", ["n": String(price)]))")
            }
            .padding(.horizontal, 22)
            .padding(.top, 34)
            .padding(.bottom, 22)
            .paperPanel(radius: 30)
            .padding(.top, -22)
            .overlay(alignment: .topTrailing) {
                Button {
                    app.services.audio.play(.button, volume: 0.6)
                    app.dismissOverlay()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 22, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(ChunkyCloseStyle())
                .offset(x: 10, y: -12)
                .accessibilityLabel(app.text("common.close"))
            }
        }
        .disabled(isBusy)
        .frame(maxWidth: 400)
        .padding(.horizontal, 22)
        .animation(.easeOut(duration: 0.2), value: note)
    }

    private var picture: some View {
        Image(helper == .hint ? "hint" : "sniff")
            .resizable()
            .scaledToFit()
            .frame(width: 130, height: 130)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(RadialGradient(
                        colors: [Color(uiColor: UIColor(hex: 0xFFF8E6)), Color(uiColor: UIColor(hex: 0xF9DDB0))],
                        center: .center, startRadius: 10, endRadius: 180
                    ))
            )
            .accessibilityHidden(true)
    }

    /// A reward only on the SDK's reward callback. Closed early or no ad: a friendly line, the button stays.
    private func watch() async {
        guard !isBusy else { return }
        app.services.audio.play(.button, volume: 0.6)
        isBusy = true
        defer { isBusy = false }
        // The money API pays the hint (Economy) or the sniff (SpikyProgress) itself.
        let reward = await app.watchReward(helper == .hint ? .hint : .sniff)
        if reward.isEarned {
            done()
        } else {
            note = reward.message
        }
    }

    private func buy() {
        // The panel fades out for a moment after buying: a second tap must not pay again (R01-03).
        guard !isBusy else { return }
        app.services.audio.play(.button, volume: 0.6)
        let item = helper == .hint ? "hints_3" : "sniffs_3"
        guard economy.spendCoins(price, item: item) else {
            note = app.text("shop.notenough")
            app.services.haptics.mistake()
            return
        }
        isBusy = true
        app.services.audio.play(.coin)
        give(3)
    }

    private func give(_ count: Int) {
        switch helper {
        case .hint:
            economy.addBooster(Economy.hintKey, count: count)
        case .sniff:
            app.updateProgress { $0.sniffs += count }
        }
        done()
    }

    private func done() {
        app.services.audio.play(.unlock, volume: 0.7)
        app.services.haptics.success()
        app.dismissOverlay()
    }
}

/// The round coral close button in the corner of a panel.
private struct ChunkyCloseStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        return configuration.label
            .background(shape.fill(LinearGradient(colors: [Color(uiColor: UIColor(hex: 0xFF8A80)), Color(uiColor: UIColor(hex: 0xD6414F))], startPoint: .top, endPoint: .bottom)))
            .offset(y: isDown ? 3 : 0)
            .background(shape.fill(Color(uiColor: UIColor(hex: 0x97222F))).offset(y: 4))
            .shadow(color: PlayTone.shade.opacity(0.3), radius: 5, y: 6)
            .animation(.easeOut(duration: 0.08), value: isDown)
    }
}
