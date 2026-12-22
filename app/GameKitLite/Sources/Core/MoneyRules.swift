import Foundation

// The pure part of the money code: product names, purchase and reward outcomes, what a reward pays and which
// friendly line the player sees. No StoreKit, no ad SDK, no clock, so SpikyNeighborsTests can test all of it.
// MONETIZATION.md sections 3 and 4.

// MARK: Products

/// The products of every game. The full ID is "<ProductPrefix>.<rawValue>", for example
/// "lv.spikyneighbors.app.pass.yearly". Use the same IDs in App Store Connect and in Products.storekit.
enum ProductKind: String, CaseIterable {
    case passMonthly = "pass.monthly"
    case passYearly = "pass.yearly"
    case removeAds = "removeads.forever"
    case coinsSmall = "coins.small"
    case coinsMedium = "coins.medium"
    case coinsLarge = "coins.large"

    var isCoinPack: Bool {
        switch self {
        case .coinsSmall, .coinsMedium, .coinsLarge: return true
        case .passMonthly, .passYearly, .removeAds: return false
        }
    }

    var isPass: Bool {
        return self == .passMonthly || self == .passYearly
    }

    static let coinPacks: [ProductKind] = [.coinsSmall, .coinsMedium, .coinsLarge]

    /// strings.en.json key of the pack's name: Pocketful, Basketful, Barrowful.
    var nameKey: String {
        switch self {
        case .coinsSmall: return "shop.pack.1"
        case .coinsMedium: return "shop.pack.2"
        case .coinsLarge: return "shop.pack.3"
        case .passMonthly: return "pay.month"
        case .passYearly: return "pay.year"
        case .removeAds: return "shop.remove"
        }
    }
}

enum PurchaseOutcome: Equatable {
    case success
    /// Waiting for a parent's approval or a bank check. It arrives later through Transaction.updates.
    case pending
    case cancelled
    case failed
}

extension EconomyRules {
    /// Coins paid for one coin pack (600 / 1,800 / 4,500 in remote_config.json). 0 for the other products.
    func coins(for kind: ProductKind) -> Int {
        switch kind {
        case .coinsSmall: return coinPackSmall
        case .coinsMedium: return coinPackMedium
        case .coinsLarge: return coinPackLarge
        case .passMonthly, .passYearly, .removeAds: return 0
        }
    }
}

/// What the player owns. The pass contains everything Remove Ads has, plus the daily extras.
struct Entitlements: Equatable {
    var isPass = false
    var hasRemoveAds = false

    /// No interstitials, no app-open ads, no banner. Reward ads stay: they are the player's choice.
    var hasNoForcedAds: Bool { return isPass || hasRemoveAds }
    /// 3 free hints a day and 50 Coins a day: the pass only, never Remove Ads forever.
    var hasDailyExtras: Bool { return isPass }
    /// Sprinkles and Sir Quillam. Locked again when the pass ends.
    var hasPassSkins: Bool { return isPass }
}

// MARK: Rewarded ads

/// Every place a rewarded ad may be offered. The button must always say what the player gets.
enum RewardedPlacement: String {
    case revive
    case endlessContinue = "endless_continue"
    case hint
    case sniff
    case booster
    case doubleCoins = "double_coins"
    case dailyGiftDouble = "daily_gift_x2"
    case shopCoins = "shop_coins"
    case skinTryOut = "skin_try_out"
}

enum RewardedOutcome: Equatable {
    case earned
    /// Closed before the reward was due: give nothing.
    case closedEarly
    /// No ad could be shown: say "No ad is available right now" and give nothing.
    case notAvailable
}

/// The reward ads of MONETIZATION.md section 3, as the game asks for them.
enum RewardOffer: Equatable {
    /// Fail panel, "1 more heart". The caller revives the board (`session.revive()`). Once per board.
    case extraHeart
    /// Out of hints, "Get 1 free".
    case hint
    /// Out of sniffs, "Get 1 free".
    case sniff
    /// Win panel, "Double Coins": the Coins of this win once more. Once per win.
    case doubleCoins(Int)
    /// Daily gift, "Take it twice": the gift's Coins and hints once more. Once a day.
    case dailyGiftDouble
    /// Shop, "Free Coins": 40 Coins.
    case shopCoins
    /// My Garden, a pass skin joins the next level. The caller sets SpikyProgress.tryOut.
    case skinTryOut
    /// Quick Game, "Keep going". The caller continues the run. Once per run.
    case keepGoing

    var placement: RewardedPlacement {
        switch self {
        case .extraHeart: return .revive
        case .hint: return .hint
        case .sniff: return .sniff
        case .doubleCoins: return .doubleCoins
        case .dailyGiftDouble: return .dailyGiftDouble
        case .shopCoins: return .shopCoins
        case .skinTryOut: return .skinTryOut
        case .keepGoing: return .endlessContinue
        }
    }
}

/// What one earned reward pays. Coins, hints and sniffs are paid by the money code; `callerApplies` means the screen
/// does the rest itself (a heart back, a skin for one level, the run goes on).
struct RewardGrant: Equatable {
    var coins = 0
    var hints = 0
    var sniffs = 0
    var callerApplies = false
}

enum MoneyRules {
    /// Pays only for `.earned`, the SDK's reward callback. Closed early or no ad: nil, nothing at all.
    static func grant(for offer: RewardOffer, outcome: RewardedOutcome, rules: SpikyRules) -> RewardGrant? {
        guard outcome == .earned else { return nil }
        switch offer {
        case .extraHeart, .skinTryOut, .keepGoing:
            return RewardGrant(callerApplies: true)
        case .hint:
            return RewardGrant(hints: 1)
        case .sniff:
            return RewardGrant(sniffs: 1)
        case .doubleCoins(let coins):
            return RewardGrant(coins: max(0, coins))
        case .dailyGiftDouble:
            return RewardGrant(coins: rules.giftCoins, hints: rules.giftHints)
        case .shopCoins:
            return RewardGrant(coins: rules.rewardedCoins)
        }
    }

    // MARK: Friendly lines (keys of strings.en.json)

    /// nil for `.earned`.
    static func messageKey(for outcome: RewardedOutcome) -> String? {
        switch outcome {
        case .earned: return nil
        case .closedEarly: return "money.ad.closed"
        case .notAvailable: return "money.ad.none"
        }
    }

    /// nil for success and for a cancel: a cancel shows nothing at all (QA P-12).
    static func messageKey(for outcome: PurchaseOutcome) -> String? {
        switch outcome {
        case .success, .cancelled: return nil
        case .pending: return "money.buy.pending"
        case .failed: return "money.buy.failed"
        }
    }

    static func restoreMessageKey(found: Bool) -> String {
        return found ? "money.restore.done" : "money.restore.none"
    }

    // MARK: Paywall

    /// The trial is mentioned only when the product has a free trial and Apple says this account may still take it.
    static func showsTrial(trialDays: Int?, isEligible: Bool) -> Bool {
        guard let days = trialDays, days > 0 else { return false }
        return isEligible
    }

    /// The yearly price per month, rounded down to cents, for "That is €1.66 a month".
    static func monthlyShare(ofYearly price: Decimal) -> Decimal {
        var share = price / 12
        var rounded = Decimal()
        NSDecimalRound(&rounded, &share, 2, .down)
        return rounded
    }

    /// Days of a StoreKit period, for "7 days free". unit: 0 day, 1 week, 2 month, 3 year.
    static func days(value: Int, unit: Int) -> Int {
        switch unit {
        case 0: return value
        case 1: return value * 7
        case 2: return value * 30
        default: return value * 365
        }
    }
}
