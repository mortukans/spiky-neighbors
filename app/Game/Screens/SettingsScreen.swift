import SwiftUI

/// 28 Settings. Sounds, Music, Vibration, Auto pebbles, Stronger bed lines, Less motion, tutorial, help,
/// restore, privacy choices, terms, privacy policy, version.
struct SettingsScreen: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        ScreenStub(app.text("settings.title")) {
            Button(app.text("common.back")) { app.back() }
        }
    }
}
