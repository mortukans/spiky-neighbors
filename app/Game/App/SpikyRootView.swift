import SwiftUI

/// Shows the top screen of `AppModel.stack` and the overlay over it, and hands every screen its services.
/// Replaces GameKitLite's AppShell. The order of the calls for ads and consent is in AppModel and PlayScreen.
struct SpikyRootView: View {
    @ObservedObject var app: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let services = app.services
        ZStack {
            services.theme.color(.background).ignoresSafeArea()
                .zIndex(-Double.greatestFiniteMagnitude)

            // One element per screen change, so the old screen keeps its place above the new one while it fades.
            ForEach([ScreenOnShow(id: app.screenID, order: app.screenCount, route: app.current)]) { shown in
                screen(shown.route)
                    .accessibilityHidden(app.overlay != nil || app.cover != nil)
                    .transition(SpikyRootView.screenChange)
                    .zIndex(-Double(shown.order))
            }

            if let overlay = app.overlay {
                // Blocks the screen below; overlays close only through their own buttons.
                services.theme.scrim(isWin: app.isWinOpen)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .transition(.opacity)
                overlayView(overlay)
                    // VoiceOver stays inside the panel.
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityHidden(app.cover != nil)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }

            if let cover = app.cover {
                screen(cover)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .overlay(alignment: .bottom) {
            FetchingAdLine(app: app)
        }
        .animation(.easeInOut(duration: 0.2), value: app.isFetchingAd)
        .animation(.easeInOut(duration: 0.2), value: app.cover)
        .animation(.easeInOut(duration: 0.2), value: app.screenID)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: app.overlay)
        .environmentObject(app)
        .environment(\.spikyCalm, reduceMotion || app.progress.lessMotion)
        .environment(\.theme, services.theme)
        .environmentObject(services)
        .environmentObject(services.economy)
        .environmentObject(services.store)
        .environmentObject(services.director)
        .environmentObject(services.consent)
        .environmentObject(services.save)
        .task {
            await services.start()
        }
        #if DEBUG
        .task { await ScreenTour.runIfAsked(app) }
        #endif
        .onChange(of: scenePhase) { _, phase in
            services.scenePhaseChanged(to: phase)
            if phase == .active { app.refreshDay() }
        }
        // Midnight, or the clock was changed.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            app.refreshDay()
        }
    }

    /// The new screen is there at once and whole, below the old one, and the old one fades out over it. Two fades by the
    /// clock let the plain cream background through whenever a new screen needed longer to build (R01-13).
    private static let screenChange = AnyTransition.asymmetric(
        insertion: .identity,
        removal: .modifier(active: LeavingScreen(isGone: true), identity: LeavingScreen(isGone: false))
    )

    private struct ScreenOnShow: Identifiable {
        let id: UUID
        let order: Int
        let route: AppRoute
    }

    /// Fades, and takes no more touches from the first moment.
    private struct LeavingScreen: ViewModifier {
        let isGone: Bool

        func body(content: Content) -> some View {
            content
                .opacity(isGone ? 0 : 1)
                .allowsHitTesting(!isGone)
        }
    }

    @ViewBuilder
    private func screen(_ route: AppRoute) -> some View {
        switch route {
        case .splash:
            SplashScreen()
        case .onboarding:
            OnboardingScreen()
        case .home:
            HomeScreen()
        case .gardenPath(let chapter):
            GardenPathScreen(chapter: chapter)
        case .play(let target):
            if let session = app.session {
                PlayScreen(target: target, session: session)
            }
        case .daily:
            DailyScreen()
        case .quickGame:
            QuickGameScreen()
        case .runOver(let summary):
            RunOverScreen(summary: summary)
        case .myGarden(let tab):
            MyGardenScreen(tab: tab)
        case .neighborCard(let neighbor):
            NeighborCardScreen(neighbor: neighbor)
        case .shop:
            ShopScreen()
        case .noAdsPass(let from):
            NoAdsPassScreen(from: from)
        case .settings:
            SettingsScreen()
        case .hint, .twist, .pause, .win, .fail, .outOfHints, .howToPlay, .dailyGift:
            // Overlays never sit on the stack (AppModel.go puts them in `overlay`).
            HomeScreen()
        }
    }

    @ViewBuilder
    private func overlayView(_ route: AppRoute) -> some View {
        switch route {
        case .hint:
            HintScreen()
        case .twist(let intro):
            TwistScreen(intro: intro)
        case .pause:
            PauseScreen()
        case .win(let result):
            WinScreen(result: result)
        case .fail:
            FailScreen()
        case .outOfHints(let helper):
            OutOfHintsScreen(helper: helper)
        case .howToPlay:
            HowToPlayScreen()
        case .dailyGift:
            DailyGiftScreen()
        case .splash, .onboarding, .home, .gardenPath, .play, .daily, .quickGame, .runOver, .myGarden,
             .neighborCard, .shop, .noAdsPass, .settings:
            EmptyView()
        }
    }
}

/// "One moment, the ad is coming.": the first reward ad after the consent questions can take up to 8 seconds.
private struct FetchingAdLine: View {
    @ObservedObject var app: AppModel
    @EnvironmentObject private var director: AdDirector
    @Environment(\.theme) private var theme

    var body: some View {
        if app.isFetchingAd, !director.isShowingAd {
            HStack(spacing: 10) {
                ProgressView()
                Text(app.text("money.ad.wait"))
                    .font(theme.font(.bodyBold, size: 16))
                    .foregroundStyle(theme.paint("ink"))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Capsule().fill(theme.paint("paper")).shadow(color: .black.opacity(0.3), radius: 8, y: 4))
            .padding(.bottom, 10)
            .allowsHitTesting(false)
            .transition(.opacity)
            .accessibilityElement(children: .combine)
        }
    }
}
