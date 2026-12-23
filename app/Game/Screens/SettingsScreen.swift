import StoreKit
import SwiftUI

/// 28 Settings. Sounds, Music, Vibration, Auto pebbles, Stronger bed lines, Less motion, tutorial, help,
/// restore, privacy choices, terms, privacy policy, version. Plus the daily reminder switch and, for pass holders,
/// Manage subscription (SCREENS.md, states the app needs).
struct SettingsScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var store: Store
    /// Observed so the privacy row appears as soon as ConsentManager knows it is needed (`app.showsPrivacyChoicesRow`).
    @EnvironmentObject private var consent: ConsentManager
    @EnvironmentObject private var save: SaveStore
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL

    @State private var note: String?
    @State private var isBusy = false
    @State private var showsManage = false

    var body: some View {
        let palette = MetaPalette(theme: theme)
        MetaScreenFrame(scene: "scene_zen", title: app.text("settings.title"), showsShopPlus: false) {
            ScrollView {
                VStack(spacing: 14) {
                    group(app.text("settings.sound.group")) {
                        MetaSwitchRow(title: app.text("settings.sound"), isOn: setting(\.soundOn, key: "sound"))
                        MetaSwitchRow(title: app.text("settings.music"), isOn: setting(\.musicOn, key: "music"))
                        MetaSwitchRow(title: app.text("settings.haptics"), isOn: setting(\.hapticsOn, key: "haptics"))
                    }
                    group(app.text("settings.play.group")) {
                        MetaSwitchRow(title: app.text("settings.auto"), subtitle: app.text("settings.auto.sub"),
                                      isOn: progressSetting(\.autoPebbles, key: "auto_pebbles"))
                        MetaSwitchRow(title: app.text("settings.contrast"),
                                      isOn: progressSetting(\.strongLines, key: "strong_lines"))
                        MetaSwitchRow(title: app.text("settings.motion"),
                                      isOn: progressSetting(\.lessMotion, key: "less_motion"))
                        MetaSwitchRow(title: app.text("settings.remind"), subtitle: app.text("settings.remind.sub"),
                                      isOn: reminder)
                    }
                    group(app.text("settings.more.group")) {
                        row(app.text("settings.tutorial"), symbol: "graduationcap.fill") {
                            app.reset(to: .onboarding)
                        }
                        row(app.text("pause.rules"), symbol: "questionmark.circle.fill") {
                            app.go(.howToPlay)
                        }
                        row(app.text("settings.help"), symbol: "envelope.fill", action: writeToUs)
                        row(app.text("settings.restore"), symbol: "arrow.clockwise.circle.fill") {
                            Task { await restore() }
                        }
                        if store.isPass {
                            row(app.text("settings.manage"), symbol: "creditcard.fill") { showsManage = true }
                        }
                        if app.showsPrivacyChoicesRow {
                            row(app.text("settings.privacy"), symbol: "hand.raised.fill") {
                                Task { await app.showPrivacyChoices() }
                            }
                        }
                        if let terms = app.services.appConfig.termsURL {
                            row(app.text("settings.tos"), symbol: "doc.text.fill") { openURL(terms) }
                        }
                        if let privacy = app.services.appConfig.privacyURL {
                            row(app.text("settings.policy"), symbol: "lock.shield.fill") { openURL(privacy) }
                        }
                    }
                    Text(app.text("settings.version.n", ["n": version]))
                        .font(theme.font(.body, size: 14))
                        .foregroundStyle(palette.inkSoft)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 12)
                        .background(Capsule().fill(palette.paper.opacity(0.85)))
                }
                .padding(.horizontal, palette.side)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .disabled(isBusy)
        .metaToast($note)
        .manageSubscriptionsSheet(isPresented: $showsManage)
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    // MARK: Parts

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        let palette = MetaPalette(theme: theme)
        let inner = content()
        return MetaCard(padding: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(theme.font(.display, size: 15))
                    .foregroundStyle(palette.inkSoft)
                    .textCase(.uppercase)
                    .accessibilityAddTraits(.isHeader)
                inner
            }
        }
    }

    private func row(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        let palette = MetaPalette(theme: theme)
        return Button {
            SpikyFeedback.press()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(palette.color("green", .accent))
                    .frame(width: 26)
                    .accessibilityHidden(true)
                Text(title)
                    .font(theme.font(.display, size: 18))
                    .foregroundStyle(palette.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(palette.inkSoft)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Switches

    /// Sounds, Music, Vibration: GameKitLite's GameSettings. GameServices applies them to audio and haptics.
    private func setting(_ path: WritableKeyPath<GameSettings, Bool>, key: String) -> Binding<Bool> {
        return Binding(
            get: { save.data.settings[keyPath: path] },
            set: { value in
                save.update { $0.settings[keyPath: path] = value }
                log(key, value)
            }
        )
    }

    /// Auto pebbles, Stronger bed lines, Less motion: SpikyProgress. The board reads them when it opens.
    private func progressSetting(_ path: WritableKeyPath<SpikyProgress, Bool>, key: String) -> Binding<Bool> {
        return Binding(
            get: { app.progress[keyPath: path] },
            set: { value in
                app.updateProgress { $0[keyPath: path] = value }
                log(key, value)
            }
        )
    }

    private var reminder: Binding<Bool> {
        let notifications = app.services.notifications
        return Binding(
            get: { save.data.settings.reminderOn },
            set: { value in
                log("reminder", value)
                notifications.title = app.text("remind.title")
                notifications.body = app.text("remind.body")
                if value {
                    Task {
                        let granted = await notifications.turnOn()
                        if !granted { note = app.text("settings.remind.off") }
                    }
                } else {
                    notifications.turnOff()
                }
            }
        )
    }

    private func log(_ key: String, _ value: Bool) {
        SpikyFeedback.press()
        app.services.analytics.log(.custom(name: "setting", params: ["key": key, "value": value ? "1" : "0"]))
    }

    // MARK: Actions

    private func writeToUs() {
        let email = app.services.appConfig.supportEmail
        guard !email.isEmpty, let url = URL(string: "mailto:\(email)") else { return }
        openURL(url) { accepted in
            // No mail app on this iPhone: the row must not look dead (R01-11).
            guard !accepted else { return }
            UIPasteboard.general.string = email
            note = app.text("settings.help.copied", ["mail": email])
        }
    }

    private func restore() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        note = nil
        note = await app.restorePurchases()
    }
}
