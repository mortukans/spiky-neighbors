import SwiftUI

/// Shows the top screen of `AppModel.stack` and the overlay over it, and hands every screen its services.
/// Replaces GameKitLite's AppShell. The order of the calls for ads and consent is in AppModel and PlayScreen.
struct SpikyRootView: View {
    @ObservedObject var app: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let services = app.services
        ZStack {
            services.theme.color(.background).ignoresSafeArea()

            screen(app.current)
                .id(app.screenID)
                .transition(.opacity)

            if let overlay = app.overlay {
                // Blocks the screen below; overlays close only through their own buttons.
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .transition(.opacity)
                overlayView(overlay)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: app.screenID)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: app.overlay)
        .environmentObject(app)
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
