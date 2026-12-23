import SwiftUI

/// 14 Twist card: title sign, small live demo board, two sentences, Got it.
/// Demo boards are `DEMO` of ui.js (sleeper, pond, fog, hose); twins and confine show pictures.
struct TwistScreen: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.spikyCalm) private var reduceMotion
    let intro: TwistIntro

    @State private var demo: RunningGame?

    init(intro: TwistIntro) {
        self.intro = intro
    }

    var body: some View {
        SpikyOverlayContainer {
            SpikyPanel(title: app.text("intro.\(intro.key).title")) {
                picture
                    .frame(height: 190)
                    .accessibilityHidden(true)
                Text(app.text("intro.\(intro.key).text"))
                    .font(theme.font(.bodyBold, size: theme.typeSize("body") + 3))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: close) {
                    SpikyButtonLabel(title: app.text("common.gotit"))
                }
                .buttonStyle(SpikyButtonStyle(tone: .green, height: 58, fontSize: 26))
            }
        }
        .onAppear(perform: begin)
    }

    @ViewBuilder
    private var picture: some View {
        if let demo = demo {
            TutorialBoardView(game: demo, side: 184, isTouchable: false)
        } else if intro.key == "twins" {
            HStack(spacing: -12) {
                Image("hog_granny_happy").resizable().scaledToFit()
                Image("hog_bramble_happy").resizable().scaledToFit()
            }
        } else {
            Image(intro.key == "confine" ? "hint" : "hog_bramble_think")
                .resizable()
                .scaledToFit()
                .padding(20)
        }
    }

    private func begin() {
        markSeen()
        app.services.audio.play(.unlock, volume: 0.7)
        app.services.analytics.log(.custom(name: "twist_intro", params: ["twist": intro.key]))
        guard demo == nil, let level = TutorialBoards.demo(intro.key) else { return }
        let progress = app.progress
        let game = TutorialBoards.make(
            level,
            cast: [.granny, .fern, .bramble],
            chapter: Chapter(level: intro.level),
            plantSeed: 5,
            theme: theme,
            isCalm: reduceMotion || progress.lessMotion,
            strongLines: progress.strongLines,
            // The hedgehog lands and the spots it rules out get their pebbles (R01 B-029).
            autoPebbles: true
        )
        demo = game
        guard intro.key != "sleeper" else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard demo === game else { return }
            game.model.play(.place(7))
        }
    }

    private func markSeen() {
        guard !app.progress.seenIntros.contains(intro.key) else { return }
        app.updateProgress { progress in
            if !progress.seenIntros.contains(intro.key) { progress.seenIntros.append(intro.key) }
        }
    }

    private func close() {
        markSeen()
        demo = nil
        app.dismissOverlay()
    }
}
