import Foundation
import StoreKit

/// The money calls the screens use: reward ads, purchases, restore and what the player owns.
/// Every screen already has `app` (`@EnvironmentObject private var app: AppModel`). See Game/Money/README.md.
/// Ads still go only through AdDirector (via GameServices.watchRewarded); this file adds the paying and the texts.
extension AppModel {

    // MARK: What the player owns

    var entitlements: Entitlements {
        return services.store.entitlements
    }

    // MARK: Reward ads (MONETIZATION.md section 3)

    /// Plays a reward ad and pays it. Only `.earned` (the SDK's reward callback) pays; closed early or no ad pays
    /// nothing and `message` holds the friendly line to show next to the button, which stays.
    /// Coins, hints and sniffs are paid here. For `.extraHeart`, `.keepGoing` and `.skinTryOut` the caller applies
    /// the reward itself when `isEarned` is true (`session.revive()`, continue the run, set the try-out skin).
    /// The consent questions come first if they have not been asked yet (QA C-04).
    func watchReward(_ offer: RewardOffer) async -> RewardResult {
        isFetchingAd = !services.director.ads.isReady(.rewarded)
        let booking = Booking()
        // Paid and saved in the moment it is earned, while the ad is still open.
        let outcome = await services.watchRewarded(offer.placement) { [weak self] in
            guard let self = self, booking.grant == nil else { return }
            booking.grant = self.book(offer)
        }
        isFetchingAd = false
        let grant = booking.grant
        let message = MoneyRules.messageKey(for: outcome).map { text($0) }
        return RewardResult(outcome: outcome, grant: grant, message: message)
    }

    /// "1 more heart" on the fail panel: once per board.
    var canOfferExtraHeart: Bool {
        return (session?.revives ?? 0) == 0
    }

    /// "Keep going" in a Quick Game run: once per run (ads.endlessContinuesPerRun).
    func canOfferKeepGoing(_ run: QuickRun) -> Bool {
        return services.director.canOfferEndlessContinue(usedThisRun: run.keepGoingUsed)
    }

    /// "Take it twice" on the daily gift: once a day.
    var canOfferDailyGiftDouble: Bool {
        let used = moneyProgress.giftDoubleKey
        let tomorrow = DayClock.calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        // A day far ahead comes from a clock that was once wrong, as in Economy.repairFutureDays.
        return DayClock.key(for: Date()) > used || used > DayClock.key(for: tomorrow)
    }

    /// The "Prefer no ads?" button under the win panel: only right after an interstitial, and never for someone who
    /// already has no forced ads. It opens `.noAdsPass(from: "after_ad")`.
    func showsPreferNoAds(after result: WinResult) -> Bool {
        return result.sawAd && !entitlements.hasNoForcedAds
    }

    // MARK: Purchases (MONETIZATION.md section 4)

    /// The No-Ads Pass screen. It never opens by itself: only from the home sign, the shop card, a locked pass skin
    /// and "Prefer no ads?".
    func openNoAdsPass(from place: String) {
        go(.noAdsPass(from: place))
    }

    /// Pocketful, Basketful, Barrowful with their Coins and the App Store price. `price` is nil while the store
    /// has not answered (flight mode): show the Coins and a disabled button, or `text("money.offline")`.
    var coinPackOffers: [CoinPackOffer] {
        let economy = services.config.values.economy
        return ProductKind.coinPacks.map { kind in
            CoinPackOffer(
                kind: kind,
                name: text(kind.nameKey),
                coins: economy.coins(for: kind),
                price: services.store.displayPrice(kind)
            )
        }
    }

    /// Buys any product. Coins of a pack are paid by the store's transaction handler (once per transaction, also
    /// after a crash). Returns the line to show, or nil for success and for a cancel (a cancel shows nothing).
    func buy(_ kind: ProductKind) async -> String? {
        if services.store.products.isEmpty {
            await services.store.loadProducts()
        }
        guard services.store.products[kind] != nil else { return text("money.offline") }
        let outcome = await services.store.buy(kind)
        if outcome == .success, kind.isPass {
            services.payPassGiftIfDue()
        }
        return MoneyRules.messageKey(for: outcome).map { text($0) }
    }

    /// For every Restore button. Returns the line to show, or nil when the player closed Apple's sign-in window.
    func restorePurchases() async -> String? {
        let found = await services.store.restore()
        services.analytics.log(.custom(name: "restore", params: ["found": found ? "1" : "0"]))
        if found {
            services.payPassGiftIfDue()
            return text(MoneyRules.restoreMessageKey(found: true))
        }
        switch services.store.restoreProblem {
        case .some(.cancelled): return nil
        case .some(.noAnswer): return text("money.offline")
        case .none: return text(MoneyRules.restoreMessageKey(found: false))
        }
    }

    // MARK: Privacy

    /// Settings shows the "Privacy choices" row only when this is true (EEA and similar).
    var showsPrivacyChoicesRow: Bool {
        return services.consent.needsPrivacyRow
    }

    func showPrivacyChoices() async {
        await services.consent.showPrivacyOptions()
    }

    // MARK: Paying

    private final class Booking {
        var grant: RewardGrant?
    }

    private func book(_ offer: RewardOffer) -> RewardGrant? {
        guard let grant = MoneyRules.grant(for: offer, outcome: .earned, rules: rules) else { return nil }
        pay(grant, source: "reward_\(offer.placement.rawValue)")
        if offer == .dailyGiftDouble {
            updateMoneyProgress { $0.giftDoubleKey = DayClock.key(for: Date()) }
        }
        services.save.flush()
        return grant
    }

    private func pay(_ grant: RewardGrant, source: String) {
        if grant.coins > 0 {
            services.economy.addCoins(grant.coins, source: source)
        }
        if grant.hints > 0 {
            services.economy.addBooster(Economy.hintKey, count: grant.hints)
        }
        if grant.sniffs > 0 {
            updateProgress { $0.sniffs += grant.sniffs }
        }
    }

    private var moneyProgress: MoneyProgress {
        return services.save.value(MoneyProgress.self, key: MoneyProgress.key) ?? MoneyProgress()
    }

    private func updateMoneyProgress(_ change: (inout MoneyProgress) -> Void) {
        var copy = moneyProgress
        change(&copy)
        services.save.setValue(copy, key: MoneyProgress.key)
    }
}

/// What a reward ad brought.
struct RewardResult {
    let outcome: RewardedOutcome
    /// What was paid; nil when nothing was earned.
    let grant: RewardGrant?
    /// The friendly line when nothing was earned: "No ad is available right now." or "The ad closed early, ...".
    let message: String?

    var isEarned: Bool { return outcome == .earned }
}

struct CoinPackOffer: Identifiable, Equatable {
    let kind: ProductKind
    /// Pocketful, Basketful, Barrowful.
    let name: String
    let coins: Int
    /// From StoreKit only. nil while the App Store has not answered.
    let price: String?

    var id: String { return kind.rawValue }
}

/// The money part of the save file (SaveStore blob "money").
struct MoneyProgress: Codable, Equatable {
    static let key = "money"
    /// DayClock key of the day "Take it twice" was used.
    var giftDoubleKey: String = ""
}
