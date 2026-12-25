import Combine
import Foundation
import StoreKit

// ProductKind and PurchaseOutcome live in Core/MoneyRules.swift, so the tests can use them.

/// StoreKit 2: products, purchases, entitlements and restore. No server needed.
@MainActor
final class Store: ObservableObject {
    @Published private(set) var products: [ProductKind: Product] = [:]
    @Published private(set) var isLoadingProducts = false
    @Published private(set) var isPass: Bool
    @Published private(set) var hasRemoveAds: Bool
    /// True only if Apple says this account may still have the free trial.
    @Published private(set) var isTrialAvailable = false
    @Published private(set) var isPurchasing = false

    /// Pays out coins for a transaction, once. Must return true only when the coins are saved.
    var onCoinPurchase: ((ProductKind, String) -> Bool)?

    /// Seconds in front, without Apple's window, after which a purchase or a restore stops holding up the screen.
    var answerLimit: Double = 60
    #if DEBUG
    /// Tests: iOS never answers.
    var isSilent = false
    #endif

    private let prefix: String
    private let analytics: AnalyticsLogging
    private var updatesTask: Task<Void, Never>?

    private static let passKey = "cached_is_pass"
    private static let removeAdsKey = "cached_remove_ads"

    init(productPrefix: String, analytics: AnalyticsLogging) {
        prefix = productPrefix
        self.analytics = analytics
        // The last known answer, so a paying player never sees an ad in the first second. Checked again in start().
        isPass = UserDefaults.standard.bool(forKey: Store.passKey)
        hasRemoveAds = UserDefaults.standard.bool(forKey: Store.removeAdsKey)
    }

    var isAdFree: Bool { return isPass || hasRemoveAds }

    var entitlements: Entitlements {
        return Entitlements(isPass: isPass, hasRemoveAds: hasRemoveAds)
    }

    /// Days of the yearly plan's free trial as App Store Connect has it, or nil. Show it only with `isTrialAvailable`.
    var trialDays: Int? {
        guard let offer = products[.passYearly]?.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        let unit: Int
        switch offer.period.unit {
        case .day: unit = 0
        case .week: unit = 1
        case .month: unit = 2
        case .year: unit = 3
        @unknown default: unit = 0
        }
        return MoneyRules.days(value: offer.period.value, unit: unit)
    }

    /// The price as the App Store shows it in the player's country, or nil while the products are not loaded.
    func displayPrice(_ kind: ProductKind) -> String? {
        return products[kind]?.displayPrice
    }

    /// Call once at launch, after `onCoinPurchase` is set.
    func start() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                await self?.handle(result)
            }
        }
        Task { [weak self] in
            await self?.finishOpenTransactions()
            await self?.refreshEntitlements()
            await self?.loadProducts()
        }
    }

    func productID(_ kind: ProductKind) -> String {
        return "\(prefix).\(kind.rawValue)"
    }

    private func matchKind(_ id: String) -> ProductKind? {
        return ProductKind.allCases.first { productID($0) == id }
    }

    // MARK: Products

    func loadProducts() async {
        guard !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        do {
            let ids = ProductKind.allCases.map { productID($0) }
            let loaded = try await Product.products(for: ids)
            var result: [ProductKind: Product] = [:]
            for product in loaded {
                if let kind = matchKind(product.id) {
                    result[kind] = product
                }
            }
            products = result
            await refreshTrial()
        } catch {
            // Offline. The paywall shows a "Try again" button while `products` is empty.
        }
    }

    private func refreshTrial() async {
        guard let subscription = products[.passYearly]?.subscription,
              subscription.introductoryOffer?.paymentMode == .freeTrial else {
            isTrialAvailable = false
            return
        }
        isTrialAvailable = await subscription.isEligibleForIntroOffer
    }

    // MARK: Buying

    func buy(_ kind: ProductKind) async -> PurchaseOutcome {
        guard !isPurchasing, let product = products[kind] else { return .failed }
        isPurchasing = true
        defer { isPurchasing = false }
        analytics.log(.purchaseStarted(product: kind.rawValue))

        // Without an answer the shop would stay locked. The purchase itself goes on: it is delivered whenever it arrives.
        let outcome = await Patience.answer(within: answerLimit) { await self.purchase(product) } ?? .pending
        analytics.log(.purchaseFinished(product: kind.rawValue, result: String(describing: outcome)))
        return outcome
    }

    private func purchase(_ product: Product) async -> PurchaseOutcome {
        #if DEBUG
        if isSilent { await Patience.silence() }
        #endif
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                return await handle(verification) ? .success : .failed
            case .pending:
                return .pending
            case .userCancelled:
                return .cancelled
            @unknown default:
                return .failed
            }
        } catch StoreKitError.userCancelled {
            return .cancelled
        } catch {
            return .failed
        }
    }

    enum RestoreProblem {
        /// The player closed Apple's sign-in window: say nothing.
        case cancelled
        /// The App Store did not answer, so nobody can say what was bought.
        case noAnswer
    }

    /// Why the last restore did not look at Apple's list. Nil when it did.
    private(set) var restoreProblem: RestoreProblem?

    /// For the Restore button. Apple may ask for the password. Returns true if something was found.
    func restore() async -> Bool {
        // Without an answer: still check what this phone knows.
        let problem: RestoreProblem?? = await Patience.answer(within: answerLimit) { await self.sync() }
        restoreProblem = problem ?? RestoreProblem.noAnswer
        await finishOpenTransactions()
        await refreshEntitlements()
        return isAdFree
    }

    private func sync() async -> RestoreProblem? {
        #if DEBUG
        if isSilent { await Patience.silence() }
        #endif
        do {
            try await AppStore.sync()
            return nil
        } catch StoreKitError.userCancelled {
            return .cancelled
        } catch {
            return .noAnswer
        }
    }

    // MARK: Transactions

    /// Returns true if the purchase was genuine and has been delivered.
    @discardableResult
    private func handle(_ result: VerificationResult<StoreKit.Transaction>) async -> Bool {
        guard case .verified(let transaction) = result else { return false }

        guard let kind = matchKind(transaction.productID) else {
            // Not one of ours (for example a product removed in a later version). Leave it alone.
            return false
        }

        if kind.isCoinPack {
            if transaction.revocationDate == nil {
                let isSaved = onCoinPurchase?(kind, String(transaction.id)) ?? false
                // Not finished on purpose: StoreKit sends it again at the next launch.
                guard isSaved else { return false }
            }
            await transaction.finish()
            return true
        }

        await transaction.finish()
        await refreshEntitlements()
        return true
    }

    private func finishOpenTransactions() async {
        for await result in StoreKit.Transaction.unfinished {
            await handle(result)
        }
    }

    /// Call at launch and whenever the app becomes active: a subscription can end while the app sleeps.
    func refreshEntitlements() async {
        var pass = false
        var forever = false
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            switch matchKind(transaction.productID) {
            case .some(.passMonthly), .some(.passYearly):
                pass = true
            case .some(.removeAds):
                forever = true
            case .some(.coinsSmall), .some(.coinsMedium), .some(.coinsLarge), .none:
                break
            }
        }
        if isPass != pass {
            isPass = pass
            // A trial that was used in the meantime must not be offered again.
            if !products.isEmpty { await refreshTrial() }
        }
        if hasRemoveAds != forever { hasRemoveAds = forever }
        UserDefaults.standard.set(pass, forKey: Store.passKey)
        UserDefaults.standard.set(forever, forKey: Store.removeAdsKey)
    }
}

// MARK: Texts for the paywall

extension Product.SubscriptionPeriod {
    /// "7 days", "1 month", "1 year". A week is written in days, which is how the trial is described everywhere.
    var plainText: String {
        switch unit {
        case .day: return value == 1 ? "1 day" : "\(value) days"
        case .week: return "\(value * 7) days"
        case .month: return value == 1 ? "1 month" : "\(value) months"
        case .year: return value == 1 ? "1 year" : "\(value) years"
        @unknown default: return "\(value)"
        }
    }

    /// "month" or "year", for "€3.99 per month".
    var perText: String {
        switch unit {
        case .day: return value == 1 ? "day" : "\(value) days"
        case .week: return value == 1 ? "week" : "\(value) weeks"
        case .month: return value == 1 ? "month" : "\(value) months"
        case .year: return value == 1 ? "year" : "\(value) years"
        @unknown default: return "period"
        }
    }
}
