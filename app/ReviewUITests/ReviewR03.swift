import XCTest

/// Round R03 (25 December 2026): the points R02 left "not tested" that do not need a real iPhone, and the new fixes.
final class ReviewR03: ReviewCase {

    private var coinsPill: XCUIElement {
        // A button on Home and on the board, only a number in the Shop.
        return app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "[0-9][^A-Za-z]* Coins")).firstMatch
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
        _ = label.hasPrefix("Row ") ? waitForText(label, limit) : waitFor(label, limit)
        return Date().timeIntervalSince(start)
    }

    // MARK: The freeze (B-021)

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

    /// B-021 with its cause made by hand: no picture for the board while the win panel is open.
    func testS1NoPicturesUnderTheWinPanel() {
        for name in ["Double Coins", "Done"] {
            host.run("reinstall")
            home(["-reviewstart", "1", "-reviewnodrawables"])
            guard let last = dailyButOne() else { return host.note("PROBLEM no daily garden") }
            doubleTouch(last)
            guard waitFor("Done", 60) else { return check("B-021", false, "no win panel") }
            pause(12)
            let start = Date()
            tap(name, then: 0)
            _ = name == "Done" ? waitFor("Done for today", 60) : has("One moment", 60)
            let seconds = Date().timeIntervalSince(start)
            host.run("pull", "b021-no-pictures-\(name.prefix(4)).csv")
            // On the way out UIKit lays the old screen out once more, and SKView draws one picture then: 5.1 s here.
            check("B-021", seconds < (name == "Done" ? 8 : 3),
                  "\(name) on the win panel answers after \(String(format: "%.1f", seconds)) s while the board gets no pictures")
        }
    }

    /// Windows that never open and never call back: Google's form, Apple's question, an ad.
    func testS2WindowsThatNeverAnswer() {
        for mode in ["-consentFormLost", "-trackingSilent"] {
            host.run("reinstall")
            home(["-reviewstart", "3", mode])
            tap("Play", then: 1.5)
            solve(3, every: 0.9)
            guard waitForWin(mode) else { return check("B-021", false, "\(mode): no win panel") }
            check("B-021", leaveWin("Next", 45), "\(mode): level 4 opens after Next")
        }
        host.run("reinstall")
        home(["-reviewstart", "3", "-adVanishes"])
        tap("Play", then: 1.5)
        solve(3, every: 0.9)
        guard waitForWin("-adVanishes") else { return }
        tap("Double Coins", then: 0.3)
        let end = Date().addingTimeInterval(60)
        while Date() < end, !has("closed early", 0.5) { _ = answerAlert() }
        check("B-021", has("closed early", 1), "-adVanishes: the win panel is back and says so")
        check("B-021", leaveWin("Next", 30), "-adVanishes: and Next works")
    }

    /// The board stands still under a panel and is drawn again after it, also when the app was left in between.
    func testS3BoardIsDrawnAfterPause() {
        launchHome(at: 12)
        tap("Play", then: 2)
        let info = Self.level(12)
        let places = spots(info.n)
        guard !places.isEmpty else { return check("B-021", false, "no board") }
        let cells = info.q.filter { !info.s.contains($0) }
        for (round, cell) in cells.prefix(3).enumerated() {
            if round < 2 { tap("Pause", then: 3) }
            if round > 0 {
                XCUIDevice.shared.press(.home)
                pause(3)
                app.activate()
                pause(3)
                host.picture("S3-back-\(round)")
            }
            tap("Keep playing", then: 1.5)
            let before = XCUIScreen.main.screenshot().image
            doubleTouch(places[cell])
            pause(2)
            let change = difference(before, XCUIScreen.main.screenshot().image, at: places[cell])
            host.picture("S3-hedgehog-\(round)")
            check("B-021", change > 12, "round \(round): the new hedgehog can be seen, difference \(Int(change))")
        }
    }

    /// Mean difference of the colours in a square of 24 points, 0 to 255.
    private func difference(_ one: UIImage, _ two: UIImage, at place: CGPoint) -> Double {
        func colors(_ image: UIImage) -> [UInt8] {
            var data = [UInt8](repeating: 0, count: 12 * 12 * 4)
            let scale = CGFloat(image.cgImage?.width ?? 0) / max(1, image.size.width)
            let square = CGRect(x: (place.x - 12) * scale, y: (place.y - 12) * scale, width: 24 * scale, height: 24 * scale)
            guard let part = image.cgImage?.cropping(to: square), let context = CGContext(
                data: &data, width: 12, height: 12, bitsPerComponent: 8, bytesPerRow: 48,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return data }
            context.draw(part, in: CGRect(x: 0, y: 0, width: 12, height: 12))
            return data
        }
        let all = zip(colors(one), colors(two)).map { abs(Double($0) - Double($1)) }
        return all.reduce(0, +) / Double(max(1, all.count))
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
            let first = seconds(until: "Row 1, column 1,", limit: 60)
            check("R03-02", first < 12, "\(mode): level 4 opens \(Int(first)) s after Next")
            pause(1)
            solve(4, every: 0.9)
            guard waitForWin(mode) else { return }
            tap("Next", then: 0)
            let second = seconds(until: "Row 1, column 1,", limit: 60)
            check("R03-02", second < 5, "\(mode): the next time without waiting, \(Int(second)) s")
        }
    }

    // MARK: Ads

    /// B-007, R01-21: back after two hours on day 2.
    func testA1AdWhenComingBack() {
        host.run("reinstall")
        home(["-reviewstart", "4", "-reviewday", "2", "-reviewaway", "7300"])
        tap("Play", then: 1.5)
        solve(4, every: 0.9)
        guard waitForWin("A1") else { return }
        leaveWin()
        pause(20)
        func toHome() {
            if button("Pause").exists { touch(spots(Self.level(5).n)[0]); pause(0.5); tap("Pause") }
            tap("Home", then: 1.5)
        }
        // This kind of ad lets Home shine through, so XCTest still finds the buttons under it.
        func isAdUp() -> Bool { return has("Continue to app", 1) }
        func closeAd() {
            press("Continue to app")
            pause(3)
            if isAdUp() { host.note("PROBLEM the ad did not close") }
        }
        func press(_ label: String) {
            let element = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
            if let spot = place(of: element) { touch(spot) }
        }
        func leaveAndReturn() {
            XCUIDevice.shared.press(.home)
            pause(3)
            app.activate()
            pause(4)
        }
        toHome()
        leaveAndReturn()
        let first = isAdUp()
        host.picture("B-007-back-after-two-hours")
        check("B-007", first, "an ad comes when the player is back after 2 hours on day 2")
        if first { closeAd() }
        // Something is played and a minute passes, so the next ad would be allowed again.
        tap(button("Continue").exists ? "Continue" : "Play", then: 2)
        toHome()
        pause(65)
        tap("Settings", then: 1.5)
        leaveAndReturn()
        check("R01-21", !isAdUp() && button("Back").exists, "no ad over Settings")
        tap("Back", then: 1)
        tap("No ads", then: 2)
        leaveAndReturn()
        check("R01-21", !isAdUp() && button("Restore").exists, "no ad over the pass")
        tap("Close", then: 1)
        leaveAndReturn()
        let again = isAdUp()
        check("R01-21", again, "and on Home it comes again, so it was allowed all the time")
        host.picture("R01-21-home-again")
        if again { closeAd() }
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
}
