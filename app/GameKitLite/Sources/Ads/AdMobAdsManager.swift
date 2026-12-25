import GoogleMobileAds
import SwiftUI
import UIKit

/// AdMob behind the AdsManaging protocol. Swift names are those of Google Mobile Ads SDK 13 (renamed in 12.0).
@MainActor
final class AdMobAdsManager: AdsManaging {
    private(set) var isShowingFullScreenAd = false
    var onFullScreenChange: ((Bool) -> Void)?
    var onReadinessChange: (() -> Void)?
    var onLateAd: ((FullScreenAdKind) -> Void)?

    private let config: AppConfig
    private let analytics: AnalyticsLogging
    private var isStarted = false
    private var forcedAdsAllowed = true

    private var interstitials: AdSlot<InterstitialAd>?
    private var rewardeds: AdSlot<RewardedAd>?
    private var appOpens: AdSlot<AppOpenAd>?

    // Kept alive while an ad is on screen: the SDK holds its delegate weakly.
    private var currentAd: AnyObject?
    private var currentRelay: FullScreenRelay?
    private var pending: CheckedContinuation<Bool, Never>?
    private var didAppear = false
    // An ad that came up after the watchdog had given up. Kept alive until the player closes it.
    private var lateAd: AnyObject?
    private var lateRelay: FullScreenRelay?
    private var isLateAdUp = false

    private var bannerView: BannerView?
    private var bannerWidth: CGFloat = 0
    private var bannerFailed = false
    private let bannerRelay = BannerRelay()
    private let bannerPlaces = BannerPlaces()

    init(config: AppConfig, analytics: AnalyticsLogging) {
        self.config = config
        self.analytics = analytics
        bannerRelay.onFail = { [weak self] message in
            self?.bannerFailed = true
            analytics.log(.adLoadFailed(kind: "banner", message: message))
        }
    }

    // MARK: Start and preload

    func start() {
        guard !isStarted else { return }
        isStarted = true
        applyContentRating()
        makeSlots()
        MobileAds.shared.start { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                self?.preload()
            }
        }
    }

    /// Written without the rating's type name, which SDK 12 renamed in Swift.
    private func applyContentRating() {
        let request = MobileAds.shared.requestConfiguration
        switch config.maxAdContentRating.uppercased() {
        case "PG": request.maxAdContentRating = .parentalGuidance
        case "T": request.maxAdContentRating = .teen
        case "MA": request.maxAdContentRating = .matureAudience
        default: request.maxAdContentRating = .general
        }
    }

    private func makeSlots() {
        var hour: TimeInterval = 3_600
        #if DEBUG
        // Tests: ads that run out after this many seconds, to see what happens "an hour later".
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-reviewadlife"), index + 1 < arguments.count {
            hour = Double(arguments[index + 1]) ?? hour
        }
        #endif
        if let id = config.interstitialUnitID {
            interstitials = AdSlot<InterstitialAd>(
                lifetime: hour,
                loader: { try await InterstitialAd.load(with: id, request: Request()) },
                onError: { [weak self] message in self?.logFailure(.interstitial, message) },
                onChange: { [weak self] in self?.onReadinessChange?() }
            )
            interstitials?.setEnabled(forcedAdsAllowed)
        }
        if let id = config.rewardedUnitID {
            rewardeds = AdSlot<RewardedAd>(
                lifetime: hour,
                loader: { try await RewardedAd.load(with: id, request: Request()) },
                onError: { [weak self] message in self?.logFailure(.rewarded, message) },
                onChange: { [weak self] in self?.onReadinessChange?() }
            )
        }
        if let id = config.appOpenUnitID {
            appOpens = AdSlot<AppOpenAd>(
                lifetime: 4 * hour,
                loader: { try await AppOpenAd.load(with: id, request: Request()) },
                onError: { [weak self] message in self?.logFailure(.appOpen, message) },
                onChange: { [weak self] in self?.onReadinessChange?() }
            )
            appOpens?.setEnabled(forcedAdsAllowed)
        }
    }

    private func preload() {
        interstitials?.loadIfNeeded()
        rewardeds?.loadIfNeeded()
        appOpens?.loadIfNeeded()
    }

    func refreshExpired() {
        guard isStarted else { return }
        interstitials?.refreshExpired()
        rewardeds?.refreshExpired()
        appOpens?.refreshExpired()
    }

    func loadRewardedIfNeeded() {
        guard isStarted else { return }
        rewardeds?.loadIfNeeded()
    }

    private func logFailure(_ kind: FullScreenAdKind, _ message: String) {
        analytics.log(.adLoadFailed(kind: kind.rawValue, message: message))
    }

    func setForcedAdsAllowed(_ allowed: Bool) {
        forcedAdsAllowed = allowed
        interstitials?.setEnabled(allowed)
        appOpens?.setEnabled(allowed)
        if !allowed {
            bannerView?.removeFromSuperview()
            bannerView = nil
        }
    }

    // MARK: Full-screen ads

    func isReady(_ kind: FullScreenAdKind) -> Bool {
        switch kind {
        case .interstitial: return interstitials?.isReady ?? false
        case .rewarded: return rewardeds?.isReady ?? false
        case .appOpen: return appOpens?.isReady ?? false
        }
    }

    func lastLoadFailed(_ kind: FullScreenAdKind) -> Bool {
        switch kind {
        case .interstitial: return interstitials?.lastLoadFailed ?? true
        case .rewarded: return rewardeds?.lastLoadFailed ?? true
        case .appOpen: return appOpens?.lastLoadFailed ?? true
        }
    }

    func showInterstitial() async -> Bool {
        guard !isShowingFullScreenAd else { return false }
        guard let ad = interstitials?.take() else {
            interstitials?.loadIfNeeded()
            return false
        }
        ad.paidEventHandler = { [weak self] value in
            self?.logPaid(.interstitial, amount: value.value, currency: value.currencyCode)
        }
        let shown = await present(ad, .interstitial) { relay in
            ad.fullScreenContentDelegate = relay
            ad.present(from: TopViewController.find())
        }
        interstitials?.loadIfNeeded()
        return shown
    }

    func showAppOpen() async -> Bool {
        guard !isShowingFullScreenAd else { return false }
        guard let ad = appOpens?.take() else {
            appOpens?.loadIfNeeded()
            return false
        }
        ad.paidEventHandler = { [weak self] value in
            self?.logPaid(.appOpen, amount: value.value, currency: value.currencyCode)
        }
        let shown = await present(ad, .appOpen) { relay in
            ad.fullScreenContentDelegate = relay
            ad.present(from: TopViewController.find())
        }
        appOpens?.loadIfNeeded()
        return shown
    }

    func showRewarded(onEarned: @escaping @MainActor () -> Void) async -> RewardedOutcome {
        guard !isShowingFullScreenAd else { return .notAvailable }
        guard let ad = rewardeds?.take() else {
            rewardeds?.loadIfNeeded()
            return .notAvailable
        }
        ad.paidEventHandler = { [weak self] value in
            self?.logPaid(.rewarded, amount: value.value, currency: value.currencyCode)
        }
        let flag = RewardFlag()
        let shown = await present(ad, .rewarded) { relay in
            ad.fullScreenContentDelegate = relay
            ad.present(from: TopViewController.find(), userDidEarnRewardHandler: {
                flag.earned = true
                DispatchQueue.main.async { onEarned() }
            })
        }
        rewardeds?.loadIfNeeded()
        if flag.earned { return .earned }
        return shown ? .closedEarly : .notAvailable
    }

    /// Shows an ad and waits until it is closed. Always resumes exactly once, also when the SDK fails or stays silent.
    private func present(_ ad: AnyObject, _ kind: FullScreenAdKind, show: (FullScreenRelay) -> Void) async -> Bool {
        let relay = FullScreenRelay()
        relay.onAppear = { [weak self, weak relay] in
            guard let self = self, let relay = relay else { return }
            if self.currentRelay === relay {
                self.didAppear = true
            } else if self.lateRelay === relay {
                // R01-08: the game went on without it. Stop board and sound while it covers the screen.
                self.isLateAdUp = true
                self.isShowingFullScreenAd = true
                self.onFullScreenChange?(true)
                self.onLateAd?(kind)
            }
        }
        relay.onFinish = { [weak self, weak relay] shown in
            guard let self = self, let relay = relay else { return }
            if self.currentRelay === relay {
                self.finish(shown: shown)
            } else if self.lateRelay === relay {
                self.lateAd = nil
                self.lateRelay = nil
                // It never came up: whatever is on the screen now is not this ad.
                guard self.isLateAdUp else { return }
                self.isLateAdUp = false
                self.isShowingFullScreenAd = false
                self.onFullScreenChange?(false)
            }
        }
        currentAd = ad
        currentRelay = relay
        didAppear = false
        isShowingFullScreenAd = true
        onFullScreenChange?(true)
        // The music fades out (AudioManager.fadeOutForAd) before the ad's own sound starts.
        try? await Task.sleep(nanoseconds: 250_000_000)

        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            pending = continuation
            #if DEBUG
            // Tests: an ad that says it opens, shows nothing and never closes.
            let isLost = ProcessInfo.processInfo.arguments.contains("-adVanishes")
            if isLost { relay.onAppear?() } else { show(relay) }
            #else
            show(relay)
            #endif
            startWatchdog(for: relay)
        }
    }

    /// If the ad has not appeared after 10 seconds the game goes on without it. The same when it said it would open but
    /// nothing covers the game: then it never says that it closed, and the panel under it stayed locked (B-021).
    private func startWatchdog(for relay: FullScreenRelay) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard let self = self, self.currentRelay === relay else { return }
            guard self.didAppear else { return self.goOnWithout(relay, shown: false) }
            var quiet = 0
            while self.currentRelay === relay {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                let isMissing = UIApplication.shared.applicationState == .active && !TopViewController.isGameCovered
                quiet = isMissing ? quiet + 1 : 0
                if quiet >= 3, self.currentRelay === relay {
                    self.analytics.log(.custom(name: "no_answer", params: ["from": "ad"]))
                    return self.goOnWithout(relay, shown: true)
                }
            }
        }
    }

    private func goOnWithout(_ relay: FullScreenRelay, shown: Bool) {
        lateAd = currentAd
        lateRelay = relay
        finish(shown: shown)
    }

    private func finish(shown: Bool) {
        guard let continuation = pending else { return }
        pending = nil
        isShowingFullScreenAd = false
        currentAd = nil
        currentRelay = nil
        onFullScreenChange?(false)
        continuation.resume(returning: shown)
    }

    /// Ad income per view, for your analytics. SDK 13.12 marks this handler as deprecated in favour of a delegate
    /// callback. It still works in 13.x; Xcode shows a warning. Move it when you update to SDK 14.
    private func logPaid(_ kind: FullScreenAdKind, amount: NSDecimalNumber, currency: String) {
        analytics.log(.adPaid(kind: kind.rawValue, value: amount.doubleValue, currency: currency))
    }

    // MARK: Banner

    /// The compact anchored adaptive banner (about 50 to 65 pt on iPhones).
    /// SDK 13 marks this size function as deprecated in favour of `largeAnchoredAdaptiveBanner(width:)`, which may be up to
    /// 150 pt high. That earns more but takes a fifth of the board, so the compact size is the default here.
    /// To switch, change only this function; the layout follows because it reads the height from here.
    private func bannerSize(width: CGFloat) -> AdSize {
        return currentOrientationAnchoredAdaptiveBanner(width: width)
    }

    func bannerHeight(forWidth width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let height = bannerSize(width: width).size.height
        return height > 0 ? height : 60
    }

    func makeBanner(width: CGFloat) -> AnyView {
        guard isStarted, forcedAdsAllowed, width > 0, let unitID = config.bannerUnitID else {
            return AnyView(Color.clear)
        }
        return AnyView(BannerHost(banner: banner(width: width, unitID: unitID), places: bannerPlaces, isAllowed: { [weak self] in
            self?.forcedAdsAllowed ?? false
        }))
    }

    /// One banner is reused on every play screen, so a new level does not mean a new request.
    /// Set the refresh time (60 seconds is a good start) in the AdMob website, not here.
    private func banner(width: CGFloat, unitID: String) -> BannerView {
        if let existing = bannerView, abs(bannerWidth - width) < 1 {
            // No network at the first try: nothing else asks again.
            if bannerFailed {
                bannerFailed = false
                existing.load(Request())
            }
            return existing
        }
        bannerFailed = false
        let view = BannerView(adSize: bannerSize(width: width))
        view.adUnitID = unitID
        view.rootViewController = TopViewController.find()
        view.delegate = bannerRelay
        view.load(Request())
        bannerView = view
        bannerWidth = width
        return view
    }
}

private final class RewardFlag {
    var earned = false
}

/// Passes SDK callbacks on to the main queue. A plain class, so it compiles whether or not the SDK marks
/// its delegate protocols as main-actor.
private final class FullScreenRelay: NSObject, FullScreenContentDelegate {
    var onAppear: (() -> Void)?
    var onFinish: ((Bool) -> Void)?

    func adWillPresentFullScreenContent(_ ad: FullScreenPresentingAd) {
        let action = onAppear
        DispatchQueue.main.async { action?() }
    }

    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        let action = onFinish
        DispatchQueue.main.async { action?(true) }
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        let action = onFinish
        DispatchQueue.main.async { action?(false) }
    }
}

private final class BannerRelay: NSObject, BannerViewDelegate {
    var onFail: ((String) -> Void)?

    func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
        let action = onFail
        let message = error.localizedDescription
        DispatchQueue.main.async { action?(message) }
    }
}

/// Knows every place on screen that wants the shared banner. When the place that shows it goes away, the newest one
/// that is left gets it. Without this a level stayed without a banner when the old play screen left last.
@MainActor
private final class BannerPlaces {
    private struct Place {
        weak var view: UIView?
    }

    private var places: [Place] = []

    func add(_ view: UIView) {
        places.removeAll { $0.view == nil || $0.view === view }
        places.append(Place(view: view))
    }

    /// Takes the place off the list and gives back the one that comes next.
    func remove(_ view: UIView) -> UIView? {
        places.removeAll { $0.view == nil || $0.view === view }
        return places.last?.view
    }
}

/// Hosts the shared banner in SwiftUI. The banner sits in a container, because one UIView can have only one parent
/// and SwiftUI may build the new screen before it removes the old one.
private struct BannerHost: UIViewRepresentable {
    let banner: BannerView
    let places: BannerPlaces
    /// False right after a purchase of the pass or Remove Ads: the banner must not come back.
    let isAllowed: () -> Bool

    /// What `dismantleUIView` needs: it is static and has no access to the values above.
    @MainActor
    final class Coordinator {
        let host: BannerHost

        init(host: BannerHost) {
            self.host = host
        }
    }

    func makeCoordinator() -> Coordinator {
        return Coordinator(host: self)
    }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        places.add(container)
        adopt(into: container)
        return container
    }

    /// Only takes a banner nobody else is showing. Otherwise the old screen could take it back while it fades out.
    func updateUIView(_ container: UIView, context: Context) {
        guard isAllowed() else {
            container.subviews.forEach { $0.removeFromSuperview() }
            return
        }
        if banner.superview == nil {
            adopt(into: container)
        }
    }

    static func dismantleUIView(_ container: UIView, coordinator: Coordinator) {
        let host = coordinator.host
        let next = host.places.remove(container)
        guard host.banner.superview == nil || host.banner.superview === container else { return }
        host.banner.removeFromSuperview()
        if let next = next { host.adopt(into: next) }
    }

    private func adopt(into container: UIView) {
        guard isAllowed() else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        banner.removeFromSuperview()
        banner.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            banner.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }
}
