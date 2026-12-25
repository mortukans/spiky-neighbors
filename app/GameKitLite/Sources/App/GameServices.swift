import Combine
import SwiftUI

/// Builds every service once and wires them together. Create one in the App struct and pass it to AppShell.
@MainActor
final class GameServices: ObservableObject {
    enum Mode {
        case live
        /// Mock ads, no consent windows, a throw-away save file. For previews, UI tests and store screenshots.
        case preview
    }

    let appConfig: AppConfig
    let config: RemoteConfig
    let save: SaveStore
    let analytics: AnalyticsLogging
    let economy: Economy
    let store: Store
    let director: AdDirector
    let consent: ConsentManager
    let audio: AudioManager
    let haptics: Haptics
    let notifications: Notifications
    let theme: Theme

    private let gameSounds: [SoundName]
    private var isStarted = false
    /// The game says when no app open ad may come: on the pass screen and in Settings.
    var allowsAppOpenAd: () -> Bool = { true }
    private var watchers: Set<AnyCancellable> = []

    init(mode: Mode = .live, gameSounds: [SoundName] = []) {
        self.gameSounds = gameSounds
        let appConfig = AppConfig.load()
        let analytics: AnalyticsLogging = ConsoleAnalytics()
        let isLive = mode == .live

        let folder: URL? = isLive ? nil : FileManager.default.temporaryDirectory
            .appendingPathComponent("preview-\(UUID().uuidString)")
        let save = SaveStore(folder: folder, usesCloud: isLive && appConfig.usesCloudSave)
        let config = RemoteConfig(hostedURL: isLive ? appConfig.remoteConfigURL : nil)
        let economy = Economy(save: save, config: config, analytics: analytics)
        let store = Store(productPrefix: appConfig.productPrefix, analytics: analytics)
        let ads: AdsManaging
        if isLive {
            ads = AdMobAdsManager(config: appConfig, analytics: analytics)
        } else {
            ads = MockAdsManager()
        }
        let director = AdDirector(ads: ads, store: store, config: config, save: save, analytics: analytics)
        let audio = AudioManager()
        let haptics = Haptics()

        self.appConfig = appConfig
        self.config = config
        self.save = save
        self.analytics = analytics
        self.economy = economy
        self.store = store
        self.director = director
        self.audio = audio
        self.haptics = haptics
        self.consent = ConsentManager(analytics: analytics, isEnabled: isLive, startAds: { ads.start() })
        self.notifications = Notifications(save: save, config: config, analytics: analytics)
        self.theme = Theme.load()

        ads.onFullScreenChange = { [weak director] isShowing in
            director?.setShowingAd(isShowing)
            if isShowing {
                audio.fadeOutForAd()
            } else {
                audio.fadeInAfterAd()
            }
        }

        store.onCoinPurchase = { kind, transactionID in
            let rules = config.values.economy
            let amount: Int
            switch kind {
            case .coinsSmall: amount = rules.coinPackSmall
            case .coinsMedium: amount = rules.coinPackMedium
            case .coinsLarge: amount = rules.coinPackLarge
            case .passMonthly, .passYearly, .removeAds: return true
            }
            return economy.grantPurchasedCoins(amount, transactionID: transactionID)
        }

        // Stop loading forced ads as soon as the pass or Remove Ads is active, and start again if a pass ends.
        store.$isPass.combineLatest(store.$hasRemoveAds)
            .map { isPass, hasRemoveAds in !isPass && !hasRemoveAds }
            .removeDuplicates()
            .sink { allowed in ads.setForcedAdsAllowed(allowed) }
            .store(in: &watchers)

        // A pass that arrives by itself (a parent said yes, bought on another iPhone) pays its Coins at once too.
        store.$isPass
            .dropFirst()
            .filter { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self = self, self.isStarted else { return }
                self.payPassGiftIfDue()
            }
            .store(in: &watchers)

        save.$data
            .map { $0.settings }
            .removeDuplicates()
            .sink { settings in
                audio.apply(musicOn: settings.musicOn, soundOn: settings.soundOn)
                haptics.isOn = settings.hapticsOn
            }
            .store(in: &watchers)
    }

    /// Call once when the first screen appears.
    func start() async {
        guard !isStarted else { return }
        isStarted = true
        analytics.log(.appOpened(day: DayClock.dayNumber(of: Date(), installedAt: save.data.installedAt)))
        audio.prepare(sounds: gameSounds)
        economy.repairFutureDays()
        notifications.reschedule()
        store.start()
        await config.refresh()
        await consent.refreshOnLaunch()
        await store.refreshEntitlements()
        payPassGiftIfDue()
    }

    /// The pass holder's 50 Coins, once a day, when the app opens or comes back. Economy.unseenPassGift tells Home.
    func payPassGiftIfDue() {
        _ = economy.claimPassGift(isPass: store.isPass)
    }

    /// Midnight with the game open, or the clock was changed.
    func dayChanged() async {
        guard isStarted else { return }
        economy.repairFutureDays()
        await store.refreshEntitlements()
        payPassGiftIfDue()
    }

    func scenePhaseChanged(to phase: ScenePhase) {
        switch phase {
        case .active:
            if !director.isShowingAd {
                audio.resume()
            }
            // First, so no gift can be taken with a date that has just been put right.
            economy.repairFutureDays()
            Task {
                await director.appDidBecomeActive(isAllowed: allowsAppOpenAd())
                director.ads.refreshExpired()
                await store.refreshEntitlements()
                if isStarted { payPassGiftIfDue() }
                await notifications.checkPermission()
            }
        case .background:
            director.appDidEnterBackground()
            notifications.reschedule()
            audio.suspend()
            save.flush()
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    /// The consent questions come once the player has finished `consentAfterLevel`, before the first ad is possible.
    func askConsentIfDue(currentLevel: Int?) async {
        // Daily Gardens count too, or somebody who only plays those is never asked.
        let played = max(director.progressLevel(currentLevel: currentLevel), save.data.dailyDoneKeys.count)
        guard played >= config.values.consentAfterLevel else { return }
        await consent.runFlowIfDue()
    }

    /// Use this for every rewarded button. It asks for consent first if that has not happened yet.
    func watchRewarded(
        _ placement: RewardedPlacement, onEarned: @escaping @MainActor () -> Void = {}
    ) async -> RewardedOutcome {
        let wasStarted = consent.hasStartedAds
        await consent.runFlowIfNeeded()
        if !wasStarted, consent.hasStartedAds {
            // The SDK has only just started (QA C-04: form first, then the ad): give the first ad a moment to load.
            await director.waitForRewarded(seconds: 8)
        } else if consent.hasStartedAds, !director.ads.isReady(.rewarded) {
            // R01 B-020: the last ad was just used or got too old. A new one usually loads within a few seconds.
            await director.waitForRewarded(seconds: 5)
        }
        return await director.watchRewarded(placement, onEarned: onEarned)
    }
}
