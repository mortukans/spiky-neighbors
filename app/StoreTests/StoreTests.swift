import StoreKit
import StoreKitTest
import XCTest
@testable import SpikyNeighbors

/// Buying, stopping, restoring and the end of the pass with Apple's local test shop (Products.storekit). No account, no money.
@MainActor
final class StoreTests: XCTestCase {
    private var shop: SKTestSession!
    private var app: AppModel!
    private var store: Store { return app.services.store }
    private var economy: Economy { return app.services.economy }

    override func setUp() async throws {
        continueAfterFailure = true
        shop = try SKTestSession(configurationFileNamed: "Products")
        shop.resetToDefaultState()
        shop.clearTransactions()
        shop.disableDialogs = true
        // Clearing takes effect a moment later. Without this wait it can also remove the purchase of the test itself.
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        // .preview: throw-away save and stand-in ads, but the real Store.
        app = AppModel(services: GameServices(mode: .preview), levels: LevelStore<LevelRecord>(levels: []), start: .home)
        await store.refreshEntitlements()
        await app.services.start()
        await until { !self.store.products.isEmpty }
    }

    override func tearDown() async throws {
        shop.clearTransactions()
        try? await Task.sleep(nanoseconds: 500_000_000)
        await store.refreshEntitlements()
    }

    private func until(_ seconds: Double = 10, _ isTrue: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !isTrue() { try? await Task.sleep(nanoseconds: 200_000_000) }
    }

    /// mac-tests.sh runs this one alone first.
    func testWarmUp() async {
        _ = await app.buy(.coinsSmall)
    }

    /// B-017, B-018, B-019, the trial, and the 50 Coins of the pass.
    func testPassFromTrialToEnd() async throws {
        XCTAssertEqual(store.products.count, 6)
        XCTAssertEqual(store.trialDays, 7)
        XCTAssertTrue(store.isTrialAvailable)
        app.updateProgress { $0.favourite = .cupcake }
        XCTAssertEqual(app.frontNeighbor, .bramble, "a pass skin does not stand there without the pass")
        let before = economy.coins

        let line = await app.buy(.passYearly)
        XCTAssertNil(line)
        XCTAssertTrue(store.isPass)
        XCTAssertFalse(store.hasRemoveAds, "B-018: the shop still offers Remove Ads forever")
        XCTAssertEqual(app.frontNeighbor, .cupcake)
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(economy.coins, before + 50, "50 Coins, once")
        XCTAssertTrue(economy.isPassGiftPaid(), "B-019: the gift says they were already added")
        XCTAssertFalse(app.services.director.showsBanner(currentLevel: 30))
        XCTAssertEqual(app.services.director.reservedBannerHeight(width: 390), 0)

        try shop.expireSubscription(productIdentifier: store.productID(.passYearly))
        for _ in 0..<20 where store.isPass {
            await store.refreshEntitlements()
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        XCTAssertFalse(store.isPass)
        XCTAssertEqual(app.frontNeighbor, .bramble, "B-017: Bramble is back")
        XCTAssertEqual(app.progress.favourite, .cupcake, "and the choice is kept for a new pass")
        XCTAssertTrue(app.services.director.showsBanner(currentLevel: 30))
        XCTAssertFalse(store.isTrialAvailable, "R03: a used trial is not offered again, without a restart")
    }

    /// A pass that was not bought on this screen (parent's approval) pays its Coins by itself.
    func testPassThatArrivesLater() async throws {
        shop.askToBuyEnabled = true
        let before = economy.coins
        let line = await app.buy(.passMonthly)
        XCTAssertEqual(line, app.text("money.buy.pending"))
        XCTAssertFalse(store.isPass)
        let waiting = try XCTUnwrap(shop.allTransactions().first { $0.pendingAskToBuyConfirmation })
        try shop.approveAskToBuyTransaction(identifier: waiting.identifier)
        await until { self.economy.coins > before }
        XCTAssertTrue(store.isPass)
        XCTAssertEqual(economy.coins, before + 50)
    }

    func testCoinPackPaysOnce() async throws {
        let before = economy.coins
        let line = await app.buy(.coinsSmall)
        XCTAssertNil(line)
        XCTAssertEqual(economy.coins, before + 600)
        await store.refreshEntitlements()
        _ = await app.restorePurchases()
        XCTAssertEqual(economy.coins, before + 600)
    }

    /// B-043: stopping the purchase says nothing and changes nothing. A failed one says so.
    func testStoppedAndFailedPurchases() async throws {
        _ = await app.buy(.removeAds)
        XCTAssertTrue(store.hasRemoveAds)
        try await shop.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
        let stopped = await app.buy(.passYearly)
        XCTAssertNil(stopped)
        XCTAssertFalse(store.isPass, "the pass screen closes only when the pass is there")
        try await shop.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .purchase)
        let coins = economy.coins
        let failed = await app.buy(.coinsSmall)
        XCTAssertEqual(failed, app.text("money.buy.failed"))
        XCTAssertEqual(economy.coins, coins)
        try await shop.setSimulatedError(nil, forAPI: .purchase)
    }

    /// B-039: Remove Ads bought in the shop in the middle of level 8. The board keeps its banner space until it is over.
    func testBoardKeepsItsSizeAfterRemoveAds() async {
        let board = PlayTarget.journey(level: 8)
        app.go(.play(board))
        let space = app.services.director.reservedBannerHeight(width: 390)
        XCTAssertGreaterThan(space, 0)
        app.keepBannerSpace(space, for: board)
        app.go(.shop)
        _ = await app.buy(.removeAds)
        XCTAssertTrue(store.hasRemoveAds)
        app.back()
        XCTAssertEqual(app.keptBannerSpace(for: board), space)
        XCTAssertEqual(app.services.director.reservedBannerHeight(width: 390), 0)
        XCTAssertNil(app.keptBannerSpace(for: .journey(level: 9)))
        app.goHome()
        XCTAssertNil(app.keptBannerSpace(for: board))
    }

    /// Restore on a new iPhone, with nothing to restore, and R01-19: without internet.
    func testRestore() async throws {
        let nothing = await app.restorePurchases()
        XCTAssertEqual(nothing, app.text("money.restore.none"))
        try await shop.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .appStoreSync)
        let offline = await app.restorePurchases()
        XCTAssertEqual(offline, app.text("money.offline"))
        try await shop.setSimulatedError(nil, forAPI: .appStoreSync)

        _ = await app.buy(.removeAds)
        UserDefaults.standard.removeObject(forKey: "cached_remove_ads")
        let fresh = AppModel(services: GameServices(mode: .preview), levels: LevelStore<LevelRecord>(levels: []), start: .home)
        XCTAssertFalse(fresh.services.store.hasRemoveAds)
        let found = await fresh.restorePurchases()
        XCTAssertEqual(found, fresh.text("money.restore.done"))
        XCTAssertTrue(fresh.services.store.hasRemoveAds)
    }

    /// The ad's reward is on disk while the ad is still open: the player may close the app on its last page.
    func testRewardIsSavedBeforeTheAdCloses() async throws {
        let ads = try XCTUnwrap(app.services.director.ads as? MockAdsManager)
        let before = economy.coins
        let once = await app.watchReward(.doubleCoins(60))
        XCTAssertTrue(once.isEarned)
        XCTAssertEqual(economy.coins, before + 60, "paid once")
        ads.staysOpen = true
        Task { _ = await app.watchReward(.doubleCoins(60)) }
        await until(5) { self.economy.coins == before + 120 }
        XCTAssertEqual(economy.coins, before + 120)
    }

    /// iOS never answers: the shop is free again, and the next purchase works.
    func testPurchaseWithoutAnswer() async throws {
        store.answerLimit = 2
        store.isSilent = true
        let line = await app.buy(.coinsSmall)
        XCTAssertEqual(line, app.text("money.buy.pending"))
        XCTAssertFalse(store.isPurchasing)
        let restored = await app.restorePurchases()
        XCTAssertEqual(restored, app.text("money.offline"))
        store.isSilent = false
        store.answerLimit = 60
        let before = economy.coins
        let next = await app.buy(.coinsSmall)
        XCTAssertNil(next)
        XCTAssertEqual(economy.coins, before + 600)
    }

    /// A refund takes the purchase back and the ads return.
    func testRefund() async throws {
        _ = await app.buy(.removeAds)
        XCTAssertTrue(store.hasRemoveAds)
        let bought = try XCTUnwrap(shop.allTransactions().first)
        try shop.refundTransaction(identifier: bought.identifier)
        await until { !self.store.hasRemoveAds }
        XCTAssertFalse(store.hasRemoveAds)
        XCTAssertTrue(app.services.director.showsBanner(currentLevel: 30))
    }
}
