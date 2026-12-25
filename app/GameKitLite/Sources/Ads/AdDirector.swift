import Combine
import Foundation

/// The one door between the game and ads. It collects the facts, asks AdPacer, shows the ad and remembers it.
/// Game code calls these methods and never talks to AdsManaging itself.
@MainActor
final class AdDirector: ObservableObject {
    @Published private(set) var isShowingAd = false
    @Published private(set) var isRewardedReady = false

    let ads: AdsManaging
    private let store: Store
    private let config: RemoteConfig
    private let save: SaveStore
    private let analytics: AnalyticsLogging

    /// Kept on disk, so the gaps between full-screen ads also hold after the app was closed and opened again.
    private var history: AdHistory {
        didSet { AdDirector.storeHistory(history, defaults: defaults) }
    }
    private var backgroundedAt: Date?
    #if DEBUG
    /// Tests: this much is added to every absence, so the ad after two hours can be seen without waiting for it.
    var reviewExtraAway: TimeInterval = 0
    #endif
    private let defaults: UserDefaults
    private let clock: @MainActor () -> Date
    private var watchers: Set<AnyCancellable> = []
    private static let historyKey = "ad_history"

    init(
        ads: AdsManaging,
        store: Store,
        config: RemoteConfig,
        save: SaveStore,
        analytics: AnalyticsLogging,
        defaults: UserDefaults = .standard,
        clock: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.ads = ads
        self.store = store
        self.config = config
        self.save = save
        self.analytics = analytics
        self.defaults = defaults
        self.clock = clock
        history = AdDirector.loadHistory(defaults: defaults, now: clock())
        ads.onReadinessChange = { [weak self] in self?.updateReadiness() }
        ads.onLateAd = { [weak self] kind in self?.noteLateAd(kind) }
        // A purchase changes what BannerSlot shows: the banner goes at once, the space stays until the level ends.
        store.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &watchers)
    }

    private func noteLateAd(_ kind: FullScreenAdKind) {
        let time = Date().timeIntervalSince1970
        switch kind {
        case .interstitial: history.recordInterstitial(at: time)
        case .rewarded: history.recordRewarded(at: time)
        case .appOpen: history.recordAppOpen(at: time)
        }
    }

    private func updateReadiness() {
        isRewardedReady = ads.isReady(.rewarded)
    }

    private static func loadHistory(defaults: UserDefaults, now: Date) -> AdHistory {
        guard let data = defaults.data(forKey: historyKey),
              var stored = try? JSONDecoder().decode(AdHistory.self, from: data) else { return AdHistory() }
        // A new launch is not play: the "no two in a row" rule is reset by the first move, as before.
        stored.clampFutureTimes(now: now.timeIntervalSince1970)
        return stored
    }

    private static func storeHistory(_ history: AdHistory, defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: historyKey)
        }
    }

    /// What the player owns right now.
    var entitlements: Entitlements {
        return Entitlements(isPass: store.isPass, hasRemoveAds: store.hasRemoveAds)
    }

    /// Right after the consent questions the SDK has only just started and no reward ad is loaded yet.
    /// Waits for one, at most `seconds`. Returns at once when one is ready (or ads are switched off remotely).
    func waitForRewarded(seconds: Double) async {
        let deadline = Date().addingTimeInterval(seconds)
        ads.loadRewardedIfNeeded()
        // Give the SDK a moment to make its first request before a failure counts.
        try? await Task.sleep(nanoseconds: 300_000_000)
        while !ads.isReady(.rewarded), !ads.lastLoadFailed(.rewarded), config.values.ads.rewardedEnabled,
              Date() < deadline {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    /// GameServices passes the ad's start and end on to this.
    func setShowingAd(_ showing: Bool) {
        isShowingAd = showing
    }

    // MARK: Facts

    /// The higher of the level being played and what is already finished.
    func progressLevel(currentLevel: Int?) -> Int {
        return AdPacer.progressLevel(
            currentLevel: currentLevel,
            highestLevelFinished: save.data.highestLevelFinished,
            endlessRunsFinished: save.data.endlessRunsFinished,
            rules: config.values.ads
        )
    }

    private func makeContext(currentLevel: Int?) -> AdContext {
        return AdContext(
            progressLevel: progressLevel(currentLevel: currentLevel),
            now: clock().timeIntervalSince1970,
            isPass: store.isPass,
            hasRemoveAds: store.hasRemoveAds,
            levelsSinceAd: history.levelsWon ?? 0
        )
    }

    /// Call for every board won. `levelEnded(.levelWon)` does it itself; a Quick Game garden has no ad and calls this.
    func noteLevelWon() {
        history.recordLevelWon()
    }

    #if DEBUG
    /// Tests: as if this many boards were won since the last interstitial.
    func setLevelsWon(_ count: Int) {
        history.levelsWon = count
    }
    #endif

    /// Call when a level starts and on every move.
    func notePlay() {
        // Called on every move: write to disk only when something changes.
        guard !history.playedSinceLastFullScreenAd else { return }
        history.recordPlay()
    }

    // MARK: Interstitial

    /// Call at the end of a level and wait for it, then make the result buttons tappable.
    /// For an endless game over, save the run first (Economy.recordEndlessRun).
    /// Returns true if an ad was really shown.
    @discardableResult
    func levelEnded(_ trigger: AdTrigger, level: Int?) async -> Bool {
        if trigger == .levelWon { noteLevelWon() }
        let context = makeContext(currentLevel: level)
        history.clampFutureTimes(now: context.now)
        let decision = AdPacer.interstitial(
            trigger: trigger, context: context, history: history, rules: config.values.ads)
        switch decision {
        case .skip(let reason):
            analytics.log(.adSkipped(kind: FullScreenAdKind.interstitial.rawValue, reason: reason.rawValue))
            return false
        case .show:
            let shown = await ads.showInterstitial()
            if shown {
                history.recordInterstitial(at: clock().timeIntervalSince1970)
                analytics.log(.adShown(kind: FullScreenAdKind.interstitial.rawValue, placement: trigger.rawValue))
            } else {
                analytics.log(.adNotReady(kind: FullScreenAdKind.interstitial.rawValue))
            }
            return shown
        }
    }

    // MARK: Rewarded

    /// Give the reward only for `.earned`. Start it only from a button that names the reward.
    /// `onEarned` comes earlier, while the ad is still open.
    func watchRewarded(
        _ placement: RewardedPlacement, onEarned: @escaping @MainActor () -> Void = {}
    ) async -> RewardedOutcome {
        guard AdPacer.rewarded(rules: config.values.ads).shouldShow else { return .notAvailable }
        let outcome = await ads.showRewarded(onEarned: onEarned)
        switch outcome {
        case .earned, .closedEarly:
            history.recordRewarded(at: Date().timeIntervalSince1970)
            analytics.log(.adShown(kind: FullScreenAdKind.rewarded.rawValue, placement: placement.rawValue))
            analytics.log(.rewardedFinished(placement: placement.rawValue, earned: outcome == .earned))
        case .notAvailable:
            analytics.log(.adNotReady(kind: FullScreenAdKind.rewarded.rawValue))
        }
        return outcome
    }

    func canOfferEndlessContinue(usedThisRun: Int) -> Bool {
        return AdPacer.endlessContinue(usedThisRun: usedThisRun, rules: config.values.ads).shouldShow
    }

    // MARK: App open

    func appDidEnterBackground() {
        backgroundedAt = Date()
    }

    /// Call when the scene becomes active. Does nothing on a cold launch, because `backgroundedAt` is then empty.
    /// - Parameter isAllowed: false while a screen is open that no ad may cover (the pass, Settings).
    func appDidBecomeActive(isAllowed: Bool = true) async {
        guard let leftAt = backgroundedAt else { return }
        backgroundedAt = nil
        guard isAllowed, !ads.isShowingFullScreenAd else { return }
        let now = Date()
        var away = now.timeIntervalSince(leftAt)
        #if DEBUG
        away += reviewExtraAway
        #endif
        let context = makeContext(currentLevel: nil)
        history.clampFutureTimes(now: context.now)
        let decision = AdPacer.appOpen(
            awaySeconds: away,
            dayNumber: DayClock.dayNumber(of: now, installedAt: save.data.installedAt),
            context: context,
            history: history,
            rules: config.values.ads
        )
        guard decision.shouldShow else { return }
        let shown = await ads.showAppOpen()
        if shown {
            history.recordAppOpen(at: Date().timeIntervalSince1970)
            analytics.log(.adShown(kind: FullScreenAdKind.appOpen.rawValue, placement: "return"))
        } else {
            analytics.log(.adNotReady(kind: FullScreenAdKind.appOpen.rawValue))
        }
    }

    // MARK: Banner

    func showsBanner(currentLevel: Int?) -> Bool {
        return AdPacer.banner(context: makeContext(currentLevel: currentLevel), rules: config.values.ads).shouldShow
    }

    /// Space to keep free under the board. Read it once when the play screen opens and keep it for that level.
    func reservedBannerHeight(width: CGFloat) -> CGFloat {
        guard AdPacer.reservesBannerSpace(isPass: store.isPass, hasRemoveAds: store.hasRemoveAds) else { return 0 }
        return ads.bannerHeight(forWidth: width)
    }
}
