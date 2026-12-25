import StoreKitTest
import XCTest

/// Round R03 (25 December 2026): the points R02 left "not tested" that do not need a real iPhone, and the new fixes.
final class ReviewR03: ReviewCase {

    private var coinsPill: XCUIElement {
        return app.buttons.matching(NSPredicate(format: "label ENDSWITH ' Coins'")).firstMatch
    }

    private func coins() -> Int {
        return Int(coinsPill.label.filter { $0.isNumber }) ?? -1
    }

    private func has(_ part: String, _ seconds: Double = 4) -> Bool {
        return app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
            .waitForExistence(timeout: seconds)
    }

    private func check(_ id: String, _ isGood: Bool, _ what: String) {
        host.note("RESULT \(isGood ? "PASS" : "FAIL") \(id) \(what)")
        XCTAssertTrue(isGood, "\(id) \(what)")
    }

    private func home(_ arguments: [String]) {
        launch(arguments)
        _ = waitFor("Quick Game", 40)
        for _ in 0..<2 where answerAlert() { pause(0.5) }
        pause(1)
    }

    /// Opens today's garden and moves in everybody but the last one. Nil when there is no board.
    private func dailyButOne() -> CGPoint? {
        tap("Daily Garden", then: 1.5)
        tap("Play today", then: 1)
        guard text("Row 1, column 1,").waitForExistence(timeout: 60) else { return nil }
        pause(1.5)
        let board = read()
        let places = spots(Int(Double(board.count).squareRoot()))
        let cells = answer(board, k: text("2 per row").exists ? 2 : 1)
        guard let last = cells.last, !places.isEmpty else { return nil }
        place(Array(cells.dropLast()), on: places, every: 0.8)
        let missing = Array(cells.dropLast()).filter { !read()[$0].what.contains("hedgehog") }
        place(missing, on: places, every: 0.9)
        return places[last]
    }

    /// Seconds until the button is there, at most `limit`.
    private func seconds(until label: String, limit: Double) -> Double {
        let start = Date()
        _ = waitFor(label, limit)
        return Date().timeIntervalSince(start)
    }

    // MARK: The freeze (B-021 and the notification service)

    /// "old" is the app of round R01, where the freeze was seen.
    private func withBothBuilds(_ work: (String) -> Double) {
        for build in ["old", "new"] {
            host.run(build == "old" ? "old" : "reinstall")
            var waited = 0.0
            if build == "old" {
                let options = XCTExpectedFailure.Options()
                options.isStrict = false
                XCTExpectFailure("the old build stands still", options: options) { waited = work(build) }
            } else {
                waited = work(build)
            }
            host.run("thaw")
            host.note("RESULT \(build) build: \(String(format: "%.1f", waited)) s")
            if build == "new" { check("R03-01", waited < 12, "the game goes on while iOS's notification service stands still") }
            app.terminate()
        }
    }

    func testH1StartWhileNotificationsStandStill() {
        withBothBuilds { build in
            host.run("freeze")
            let start = Date()
            launch()
            host.run("sample", "start-\(build)")
            _ = waitFor("Skip", 100)
            return Date().timeIntervalSince(start)
        }
    }

    func testH2DailyWinWhileNotificationsStandStill() {
        withBothBuilds { build in
            home(["-reviewstart", "1"])
            guard let last = dailyButOne() else { host.note("PROBLEM no daily garden"); return 99 }
            host.run("freeze")
            doubleTouch(last)
            host.run("sample", "daily-\(build)")
            return seconds(until: "Done", limit: 100)
        }
    }

    /// B-021 as it was: new install, first Daily Garden, Double Coins, Apple's question, first ads. The main thread is
    /// looked at every few seconds.
    func testH3FirstAdsAfterTheDailyGarden() {
        for round in 1...3 {
            host.run("reinstall")
            home(["-reviewstart", "1"])
            guard let last = dailyButOne() else { return host.note("PROBLEM no daily garden") }
            doubleTouch(last)
            guard waitFor("Done", 30) else { return check("B-021", false, "round \(round): no win panel") }
            pause(2.5)
            tap("Double Coins", then: 0.3)
            for shot in 1...4 {
                host.run("sample", "ads-\(round)-\(shot)")
                _ = answerAlert()
                pause(0.5)
            }
            let back = waitThroughAds(["Done"], 90, adName: "B-021-\(round)")
            host.run("pull", "b021-\(round).csv")
            check("B-021", back != nil, "round \(round): first ads after the first Daily Garden, the win panel answers")
            leaveWin("Done", to: ["Done for today"])
        }
    }

    // MARK: Consent on a bad connection

    func testC1ConsentFormNeverArrives() {
        for mode in ["-consentFormStalls", "-consentSilent"] {
            host.run("reinstall")
            home(["-reviewstart", "3", mode])
            tap("Play", then: 1.5)
            solve(3, every: 0.9)
            guard waitForWin(mode) else { return check("R03-02", false, "\(mode): no win panel") }
            tap("Next", then: 0)
            let first = seconds(until: "Pause", limit: 60)
            check("R03-02", first < 12, "\(mode): level 4 opens \(Int(first)) s after Next")
            pause(1)
            solve(4, every: 0.9)
            guard waitForWin(mode) else { return }
            tap("Next", then: 0)
            let second = seconds(until: "Pause", limit: 60)
            check("R03-02", second < 5, "\(mode): the next time without waiting, \(Int(second)) s")
        }
    }

    // MARK: Ads

    /// B-007, R01-21: back after two hours on day 2.
    func testA1AdWhenComingBack() {
        host.run("reinstall")
        home(["-reviewstart", "12", "-reviewday", "2", "-reviewaway", "7300"])
        tap("Play", then: 1.5)
        solve(12, every: 0.9)
        guard waitForWin("A1") else { return }
        leaveWin()
        pause(20)
        func toHome() {
            if button("Pause").exists { touch(spots(Self.level(13).n)[0]); pause(0.5); tap("Pause") }
            tap("Home", then: 1.5)
        }
        func leaveAndReturn() {
            XCUIDevice.shared.press(.home)
            pause(3)
            app.activate()
            pause(4)
        }
        toHome()
        leaveAndReturn()
        let first = !button("Quick Game").exists
        host.picture("B-007-back-after-two-hours")
        check("B-007", first, "an ad comes when the player is back after 2 hours on day 2")
        if first { _ = waitThroughAds(["Quick Game"], 60, adName: "B-007") }
        // Something is played and a minute passes, so the next ad would be allowed again.
        tap(button("Continue").exists ? "Continue" : "Play", then: 2)
        toHome()
        pause(65)
        tap("Settings", then: 1.5)
        leaveAndReturn()
        check("R01-21", text("Vibration").exists && button("Back").exists, "no ad over Settings")
        tap("Back", then: 1)
        tap("No ads", then: 2)
        leaveAndReturn()
        check("R01-21", button("Close").exists && button("Restore").exists, "no ad over the pass")
        tap("Close", then: 1)
        leaveAndReturn()
        let again = !button("Quick Game").exists
        check("R01-21", again, "and on Home it comes again, so it was allowed all the time")
        if again { _ = waitThroughAds(["Quick Game"], 60, adName: "B-007-again") }
    }

    /// R01-04: day 2, level 8, three stars, no ad: Apple's rating window. `review_asked` is in the console log too.
    func testA2Rating() {
        host.run("reinstall")
        home(["-reviewstart", "8", "-reviewday", "2"])
        tap("Play", then: 1.5)
        solve(8, every: 0.9)
        guard waitForWin("A2") else { return }
        pause(3)
        host.picture("R01-04-rating")
        host.note("RESULT R01-04 level 8 on day 2 without an ad: see picture and review_asked in the console")
    }

    /// B-020: ads that ran out after a while are replaced, and two videos one after the other both come.
    func testA3AdsThatRanOut() {
        host.run("reinstall")
        home(["-reviewstart", "20", "-reviewadlife", "120"])
        tap("Shop", then: 2)
        func free(_ name: String) -> Bool {
            let before = coins()
            guard tap("Watch an ad", then: 0.5) else { return false }
            let end = Date().addingTimeInterval(110)
            while Date() < end, coins() != before + 40, !has("No ad is available", 0.2), !has("closed early", 0.2) {
                if coinsPill.exists, !answerAlert() { pause(0.5) }
                if !coinsPill.exists { _ = waitThroughAds(["Back"], 90, adName: name) }
            }
            host.mark("\(name): \(before) to \(coins()) Coins")
            return coins() == before + 40
        }
        check("B-020", free("first video"), "first video pays 40")
        pause(2)
        check("B-020", free("second video"), "second video straight after it pays 40")
        host.mark("ads last 120 s here, waiting 200 s")
        pause(200)
        check("B-020", free("after a long time"), "a video comes after the loaded one ran out")
    }

    // MARK: The board

    /// R03-03 (B-025): under the pause panel the nose stands still. Keep playing: it runs on. Home: the sniff is kept.
    func testB1SniffUnderPause() {
        func hogs() -> Int { return read().filter { $0.what.contains("hedgehog") }.count }
        launchHome(at: 45)
        tap("Play", then: 2)
        guard let sniff = place(of: button("Sniff")), let stop = place(of: button("Pause")) else { return }
        let before = button("Sniff").label
        host.record("R03-03")
        _ = DirectTouch.taps([.init(place: sniff, time: 0), .init(place: stop, time: 0.35)])
        pause(4)
        tap("Home", wait: 4, then: 1.5)
        tap(button("Continue").exists ? "Continue" : "Play", then: 2.5)
        check("B-025", button("Sniff").label == before && hogs() == 0, "left during the sniff: \(before) before, \(button("Sniff").label) now, \(hogs()) hedgehogs")
        _ = DirectTouch.taps([.init(place: sniff, time: 0), .init(place: stop, time: 0.35)])
        pause(4)
        tap("Keep playing", then: 3)
        check("R03-03", button("Sniff").label != before && hogs() == 1, "kept playing: \(button("Sniff").label), \(hogs()) hedgehog")
        tap("Pause", then: 2)
        check("B-034", read().isEmpty, "no spot can be reached with VoiceOver under the pause panel")
        tap("Keep playing", then: 1)
        check("B-034", !read().isEmpty, "and they are back after it")
        let answer = Self.level(45).q
        wrong(answer)
        check("R03-03", hearts() == "2", "the board still plays after two pauses, hearts \(hearts())")
    }

    private func hearts() -> String {
        return ["0", "1", "2", "3"].first { text("\($0) heart").exists } ?? "?"
    }

    /// B-030, B-031: level 119, Auto pebbles off. The bed of spot 23 is partly in fog; spot 3 lifts the fog from 2, 9, 10.
    func testB2Fog() {
        home(["-reviewstart", "119", "-reviewnopebbles"])
        tap("Play", then: 2)
        let places = spots(7)
        guard places.count == 49 else { return }
        doubleTouch(places[23])
        pause(2)
        host.picture("B-030-1-bed-done-partly-in-fog")
        touch(places[2])
        pause(1)
        host.picture("B-031-1-pebble-in-fog")
        doubleTouch(places[3])
        pause(2.5)
        host.picture("B-030-2-fog-lifted")
        touch(places[2])
        pause(1.5)
        host.picture("B-031-2-pebble-taken-away")
        host.note("RESULT B-031 spot 2 is now: \(read()[2].bed), \(read()[2].what)")
    }

    /// B-027: the second heart goes, and 0.7 s later everybody is home.
    func testB3LastHeartThenWin() {
        launchHome(at: 12)
        tap("Play", then: 1.5)
        let info = Self.level(12)
        let places = spots(info.n)
        guard !places.isEmpty else { return }
        wrong(info.q)
        place(Array(info.q.dropLast()), on: places, every: 0.9)
        let board = read()
        // With everybody else home, the free spots are gone: the wrong one is any that is still empty.
        guard let last = info.q.last, let bad = board.indices.first(where: { board[$0].what == "empty" && $0 != last }) else {
            return host.note("RESULT B-027 not possible here: no empty wrong spot left")
        }
        host.record("B-027")
        _ = DirectTouch.taps([
            .init(place: places[bad], time: 0), .init(place: places[bad], time: 0.15),
            .init(place: places[last], time: 0.85), .init(place: places[last], time: 1.0)
        ])
        for shot in 1...5 { host.picture("B-027-\(shot)") }
        _ = waitForWin("B-027")
    }

    /// B-046: a run with exactly one garden, and the gift with one hint.
    func testB4OneGarden() {
        launchHome(at: 40)
        tap("Gift", then: 1.5)
        tap("Take it", then: 1.5)
        check("B-046", has("You got 30 Coins and 1 hint"), "gift with one hint")
        tap("Continue", then: 1)
        tap("Quick Game")
        tap("Size 5 x 5")
        tap("Easy")
        tap("Start", then: 1)
        guard solveScreen(every: 0.9), waitForWin("garden 1") else { return }
        leaveWin()
        _ = text("Row 1, column 1,").waitForExistence(timeout: 60)
        pause(1.5)
        let cells = answer(read(), k: 1)
        for _ in 0..<3 { wrong(cells) }
        guard waitFor("Done", 20) else { return }
        pause(1)
        tap("Done", then: 0.3)
        _ = waitThroughAds(["New run"], 60, adName: "one garden")
        check("B-046", has("You finished 1 garden."), "run over after one garden")
        host.picture("B-046-one-garden")
    }

    // MARK: Purchases, with Apple's local test shop. No account, no money.

    private func openTestShop() throws -> SKTestSession {
        let shop = try SKTestSession(configurationFileNamed: "Products")
        shop.resetToDefaultState()
        shop.disableDialogs = true
        shop.clearTransactions()
        return shop
    }

    /// The test shop's switches are async; the rest of these tests is not.
    private func wait(_ work: @escaping () async throws -> Void) {
        let done = expectation(description: "test shop")
        Task.detached {
            do { try await work() } catch { print("REVIEW-RESULT PROBLEM test shop: \(error)") }
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
    }

    private func priceButton(_ part: String) -> XCUIElement {
        return app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func press(_ element: XCUIElement, then after: Double) {
        guard element.waitForExistence(timeout: 10), let spot = place(of: element) else { return host.mark("NOT FOUND: \(element)") }
        touch(spot)
        pause(after)
    }

    func testS1Pass() throws {
        let shop = try openTestShop()
        host.run("reinstall")
        launchHome(at: 45, coins: 100)
        tap("No ads", then: 3)
        host.picture("shop-pass-prices")
        check("PASS", button("Start 7 free days").exists, "the trial is offered")
        tap("Start 7 free days", then: 6)
        check("PASS", waitFor("Quick Game", 20) && coins() == 150, "bought: back on Home with 50 Coins more, now \(coins())")
        check("PASS", !button("No ads").exists, "the No ads sign is gone")
        host.picture("shop-home-with-pass")
        tap("Gift", then: 1.5)
        check("B-019", has("Your pass added 50 Coins today"), "the gift says what the pass already paid")
        host.picture("B-019-gift")
        tap("Take it", then: 1.5)
        tap("Continue", then: 1)
        check("B-019", coins() == 180, "30 more from the gift, now \(coins())")
        tap("Shop", then: 2)
        swipeUp()
        swipeUp()
        host.picture("B-018-shop-with-pass")
        check("B-018", priceButton("7.99").exists && !has("Yours", 1), "Remove Ads forever still has its price")
        app.terminate()
        home(["-reviewfavourite", "cupcake"])
        check("B-017", button("Sprinkles").exists, "with the pass Sprinkles stands on Home")
        host.picture("B-017-with-pass")
        try shop.expireSubscription(productIdentifier: "lv.spikyneighbors.app.pass.yearly")
        app.terminate()
        pause(2)
        home([])
        pause(4)
        check("B-017", button("Bramble").exists && !button("Sprinkles").exists, "the pass is over: Bramble stands there")
        host.picture("B-017-after-the-pass")
        tap("No ads", then: 3)
        check("R03-05", button("Subscribe").exists && !button("Start 7 free days").exists, "a used trial is not offered again")
        host.picture("R03-05-no-second-trial")
        shop.clearTransactions()
    }

    func testS2RemoveAds() throws {
        let shop = try openTestShop()
        host.run("reinstall")
        launchHome(at: 8)
        tap("Play", then: 2.5)
        let before = text("Row 1, column 1,").frame
        let last = text("Row 8, column 8,").exists ? text("Row 8, column 8,").frame : text("Row 7, column 7,").frame
        press(coinsPill, then: 2)
        swipeUp()
        swipeUp()
        press(priceButton("7.99"), then: 4)
        check("B-018", has("Thank you!", 2) || has("Yours", 2), "Remove Ads forever is bought")
        host.picture("shop-remove-ads-bought")
        tap("Back", then: 3)
        let after = text("Row 1, column 1,").frame
        let lastAfter = text("Row 8, column 8,").exists ? text("Row 8, column 8,").frame : text("Row 7, column 7,").frame
        check("B-039", before == after && last == lastAfter && before.width > 0, "the board has the same size and place: \(before) and \(after)")
        tap("Pause")
        tap("Home", then: 1.5)
        check("PASS", !button("No ads").exists, "no No ads sign with Remove Ads")
        tap("Shop", then: 2)
        tap("Take a look", then: 3)
        wait { try await shop.setSimulatedError(.generic(.userCancelled), forAPI: .purchase) }
        tap("Start 7 free days", then: 4)
        check("B-043", button("Start 7 free days").exists && button("Close").exists && !button("Got it").exists, "purchase stopped: the pass stays open and says nothing")
        host.picture("B-043")
        wait { try await shop.setSimulatedError(nil, forAPI: .purchase) }
        // A new iPhone: the purchase is found at the start, and Restore says so.
        host.run("reinstall")
        launchHome(at: 8)
        pause(4)
        check("RESTORE", !button("No ads").exists, "after a new install the purchase is there")
        tap("Settings", then: 1.5)
        swipeUp()
        swipeUp()
        let restore = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Restore'")).firstMatch
        press(restore, then: 3)
        check("RESTORE", has("Your purchases are back."), "Restore says so")
        host.picture("shop-restore")
        shop.clearTransactions()
    }

    func testS3ShopErrors() throws {
        let shop = try openTestShop()
        let offline = StoreKitError.networkError(URLError(.notConnectedToInternet))
        host.run("reinstall")
        wait { try await shop.setSimulatedError(.generic(offline), forAPI: .loadProducts) }
        wait { try await shop.setSimulatedError(.generic(offline), forAPI: .appStoreSync) }
        launchHome(at: 12, coins: 100)
        tap("Shop", then: 3)
        check("R01-19", has("Prices could not be loaded"), "shop without prices says why")
        host.picture("R01-19-shop-offline")
        swipeUp()
        swipeUp()
        let restore = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Restore'")).firstMatch
        press(restore, then: 2)
        check("R01-19", has("The App Store did not answer"), "Restore without internet")
        host.picture("R01-19-restore-offline")
        wait { try await shop.setSimulatedError(nil, forAPI: .appStoreSync) }
        pause(4)
        press(restore, then: 2)
        check("RESTORE", has("No earlier purchase was found."), "Restore with nothing to restore")
        wait { try await shop.setSimulatedError(nil, forAPI: .loadProducts) }
        app.terminate()
        launchHome(at: 12, coins: 100)
        tap("Shop", then: 3)
        press(priceButton("600"), then: 4)
        check("COINS", coins() == 700, "600 Coins bought once, now \(coins())")
        host.picture("shop-600-coins")
        wait { try await shop.setSimulatedError(.generic(offline), forAPI: .purchase) }
        press(priceButton("600"), then: 3)
        check("COINS", coins() == 700 && has("did not go through"), "a failed purchase pays nothing and says so")
        wait { try await shop.setSimulatedError(nil, forAPI: .purchase) }
        pause(4)
        shop.askToBuyEnabled = true
        press(priceButton("600"), then: 3)
        check("COINS", coins() == 700 && has("waiting for approval"), "a parent has to say yes first")
        if let waiting = shop.allTransactions().last(where: { $0.pendingAskToBuyConfirmation }) {
            try shop.approveAskToBuyTransaction(identifier: waiting.identifier)
            pause(4)
            check("COINS", coins() == 1_300, "the parent said yes: the Coins arrive by themselves, now \(coins())")
        }
        shop.askToBuyEnabled = false
        app.terminate()
        home([])
        check("COINS", coins() == 1_300, "still the same after a restart, now \(coins())")
        shop.clearTransactions()
    }
}
