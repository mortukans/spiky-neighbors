import SwiftUI

enum FullScreenAdKind: String, CaseIterable {
    case interstitial
    case rewarded
    case appOpen = "app_open"
}

// RewardedPlacement and RewardedOutcome live in Core/MoneyRules.swift, so the tests can use them.

/// What the game needs from an ad SDK. AdMobAdsManager is the real one, MockAdsManager is for previews and tests.
/// These methods only show ads. Whether an ad is allowed is decided by AdPacer, through AdDirector.
@MainActor
protocol AdsManaging: AnyObject {
    var isShowingFullScreenAd: Bool { get }
    /// True just before a full-screen ad appears, false after it is gone. Pause the scene and the audio here.
    var onFullScreenChange: ((Bool) -> Void)? { get set }
    var onReadinessChange: (() -> Void)? { get set }
    /// An ad came up after the game had already gone on without it. It counts for the pauses between ads.
    var onLateAd: ((FullScreenAdKind) -> Void)? { get set }

    /// Starts the SDK and loads the first ads. Only call it through ConsentManager.
    func start()
    /// False after a purchase of the pass or Remove Ads: forced ads are dropped and no longer loaded.
    func setForcedAdsAllowed(_ allowed: Bool)
    /// Drops ads that got too old while the app was away and loads new ones.
    func refreshExpired()
    /// Starts a new try now when no reward ad is ready and none is loading.
    func loadRewardedIfNeeded()

    func isReady(_ kind: FullScreenAdKind) -> Bool
    /// True when the last try to load this kind failed (no network, no fill). Nobody waits for it then.
    func lastLoadFailed(_ kind: FullScreenAdKind) -> Bool
    /// Returns after the ad is closed. False means nothing was shown.
    func showInterstitial() async -> Bool
    func showAppOpen() async -> Bool
    /// `onEarned` comes at once when the reward is earned, while the ad is still open: closing the app on the ad's last
    /// page must not lose it.
    func showRewarded(onEarned: @escaping @MainActor () -> Void) async -> RewardedOutcome

    /// Known before the ad loads, so the layout can keep the space free.
    func bannerHeight(forWidth width: CGFloat) -> CGFloat
    func makeBanner(width: CGFloat) -> AnyView
}

extension AdsManaging {
    func refreshExpired() {}
    func loadRewardedIfNeeded() {}
}
