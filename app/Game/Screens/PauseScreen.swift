import SwiftUI

/// 15 Paused. Keep playing, How to play, Start again, Home, three switches. Never an ad when it opens.
struct PauseScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var save: SaveStore
    @Environment(\.theme) private var theme

    var body: some View {
        SpikyOverlayContainer {
            SpikyPanel(title: app.text("pause.title"), topper: "hog_bramble_smug", topperHeight: 130, onClose: { app.dismissOverlay() }) {
                VStack(spacing: 8) {
                    Button {
                        app.dismissOverlay()
                    } label: {
                        SpikyButtonLabel(title: app.text("pause.resume"), systemImage: "play.fill")
                    }
                    .buttonStyle(SpikyButtonStyle(tone: .green, height: 60, fontSize: 26))
                    Button {
                        app.go(.howToPlay)
                    } label: {
                        SpikyButtonLabel(title: app.text("pause.rules"), systemImage: "questionmark")
                    }
                    .buttonStyle(SpikyButtonStyle(tone: .honey, height: 52, fontSize: 21))
                    Button(action: restart) {
                        SpikyButtonLabel(title: app.text("pause.restart"), systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(SpikyButtonStyle(tone: .sky, height: 52, fontSize: 21))
                    Button {
                        app.goHome()
                    } label: {
                        SpikyButtonLabel(title: app.text("pause.home"), systemImage: "house.fill")
                    }
                    .buttonStyle(SpikyButtonStyle(tone: .wood, height: 52, fontSize: 21))
                }
                VStack(spacing: 2) {
                    Toggle(app.text("settings.sound"), isOn: setting(\.soundOn)).toggleStyle(SpikyToggleStyle())
                    Toggle(app.text("settings.music"), isOn: setting(\.musicOn)).toggleStyle(SpikyToggleStyle())
                    Toggle(app.text("settings.haptics"), isOn: setting(\.hapticsOn)).toggleStyle(SpikyToggleStyle())
                }
                .padding(.horizontal, 6)
            }
        }
    }

    private func setting(_ path: WritableKeyPath<GameSettings, Bool>) -> Binding<Bool> {
        return Binding(
            get: { save.data.settings[keyPath: path] },
            set: { isOn in save.update { $0.settings[keyPath: path] = isOn } }
        )
    }

    /// Same board from the start. Quick Game keeps the hearts of this moment (GAME-DESIGN section 8): the board saves
    /// itself after every move (`SpikyProgress.openBoard`), so they are read from there before the restart clears it.
    /// A "Keep going" used in this garden stays used for the run.
    private func restart() {
        if case .play(let target) = app.current {
            app.services.analytics.log(.custom(name: "level_quit", params: [
                "id": String(target.level), "seconds": String(app.session?.secondsPlayed ?? 0)
            ]))
            if case .quick(let run) = target {
                var again = run.restarted(hearts: app.savedBoard(for: target)?.hearts ?? run.hearts)
                again.keepGoingUsed += app.session?.revives ?? 0
                app.replace(with: .play(.quick(again)))
            } else {
                app.replace(with: .play(target))
            }
        } else {
            app.dismissOverlay()
        }
    }
}
