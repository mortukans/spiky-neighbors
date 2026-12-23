import XCTest

/// One short clip per bug of BUGS.md that a simulator can show. A clip starts a few seconds before the bug.
/// Each test also writes in words what happened (results.txt), so a bug that does not show up is reported as such.
final class ReviewBugs: ReviewCase {

    // MARK: Helpers

    /// Opens the next level from Home and moves in all hedgehogs but `keep`. Returns the spots still to do.
    func almostSolve(_ level: Int, keep: Int = 1, places: inout [CGPoint]) -> [Int] {
        if button("Play").exists { tap("Play", then: 1.5) } else { tap("Continue", then: 1.5) }
        if waitFor("Got it", 2) { tap("Got it") }
        let info = Self.level(level)
        places = spots(info.n)
        let cells = info.q.filter { !info.s.contains($0) }
        guard !places.isEmpty else { return [] }
        place(Array(cells.dropLast(keep)), on: places, every: 0.9)
        return Array(cells.suffix(keep))
    }

    func hearts() -> String {
        return ["0", "1", "2", "3"].first { text("\($0) heart").exists } ?? "?"
    }

    func playLabel() -> String {
        return button("Play").exists ? button("Play").label : (button("Continue").exists ? button("Continue").label : "?")
    }

    /// The app sees this time zone, in which midnight is `seconds` away.
    func launchBeforeMidnight(_ seconds: Int, _ arguments: [String]) {
        let now = Int(Date().timeIntervalSince1970)
        let target = 86_400 - seconds
        var offset = (target - now % 86_400 + 86_400) % 86_400
        if offset > 43_200 { offset -= 86_400 }
        // Whole minutes only: round so that midnight is never nearer than asked.
        let minutes = Int((Double(offset) / 60).rounded(.down))
        app.launchEnvironment["TZ"] = String(format: "GMT%@%02d%02d", minutes < 0 ? "-" : "+", abs(minutes) / 60, abs(minutes) % 60)
        launch(arguments)
        app.launchEnvironment["TZ"] = nil
        _ = waitFor("Quick Game", 40)
        pause(0.5)
    }

    // MARK: P1

    func testB001CoinsTapLosesTheWin() {
        launchHome(at: 12)
        var places: [CGPoint] = []
        let last = almostSolve(12, places: &places)
        guard let cell = last.first else { return }
        let shop = app.buttons.matching(NSPredicate(format: "label ENDSWITH ' Coins'")).firstMatch.frame
        host.record("B-001")
        pause(2)
        host.mark("last hedgehog, then the Coins pill at once")
        let pill = CGPoint(x: shop.midX, y: shop.midY)
        if !DirectTouch.taps([.init(place: places[cell], time: 0), .init(place: places[cell], time: 0.15), .init(place: pill, time: 0.8)]) {
            doubleTouch(places[cell])
            touch(pill)
        }
        pause(2)
        host.note("RESULT B-001 shop open after the winning move: \(button("Back").exists ? "yes" : "no")")
        tap("Back", then: 3)
        let isWon = button("Next").exists
        let filled = read().filter { $0.what.contains("hedgehog") }.count
        host.note("RESULT B-001 win panel: \(isWon ? "yes" : "no"), hedgehogs on the board now: \(filled)")
        if !isWon { tap("Pause"); tap("Home", then: 2) }
        host.note("RESULT B-001 Home says: \(playLabel())")
        pause(1.5)
    }

    func testB002QuitDuringCelebration() {
        launchHome(at: 12)
        var places: [CGPoint] = []
        guard let cell = almostSolve(12, places: &places).first else { return }
        host.record("B-002")
        pause(2)
        host.mark("last hedgehog, app closed one second later")
        doubleTouch(places[cell])
        pause(0.8)
        app.terminate()
        pause(1)
        launch()
        _ = waitFor("Quick Game", 40)
        pause(1.5)
        host.note("RESULT B-002 Home says: \(playLabel()) (level 12 was solved)")
        if button("Play").exists { tap("Play", then: 3) }
        host.note("RESULT B-002 hedgehogs on the board: \(read().filter { $0.what.contains("hedgehog") }.count)")
        pause(1)
    }

    /// Needs an interstitial, so ads must be running: the second win at least a minute after the first.
    func testB003PreferNoAdsRestartsTheLevel() {
        launchHome(at: 21)
        tap("Play", then: 1.5)
        solve(21, every: 0.9)
        guard waitForWin("B-003 first level") else { return }
        if !button("Prefer no ads?").exists {
            pause(45)
            leaveWin()
            solve(22, every: 0.9)
            _ = waitForWin("B-003 second level")
        }
        guard button("Prefer no ads?").exists else { return host.note("RESULT B-003 not shown: no interstitial came") }
        host.record("B-003")
        pause(2)
        tap("Double Coins", then: 0.5)
        throughAd(leaving: "Next", back: ["Next"], adName: "B-003-double")
        pause(2)
        let before = button("Double Coins").exists ? button("Double Coins").isEnabled : false
        tap("Prefer no ads?", then: 2.5)
        tap("Close", then: 3)
        let after = button("Double Coins").exists ? button("Double Coins").isEnabled : false
        host.note("RESULT B-003 Double Coins can be tapped: after the ad \(before ? "yes" : "no"), after closing the pass \(after ? "yes" : "no")")
        host.note("RESULT B-003 win panel after closing the pass: \(button("Next").exists ? "yes" : "no"), board open: \(button("Pause").exists ? "yes" : "no"), hedgehogs on it: \(read().filter { $0.what.contains("hedgehog") }.count)")
        pause(2)
    }

    func testB004DailyAfterMidnight() {
        launchBeforeMidnight(95, ["-reviewstart", "40", "-reviewstreak", "4"])
        let start = Date()
        host.record("B-004")
        tap("Daily Garden", then: 2)
        host.picture("B-004-before")
        host.mark("day streak before: \(text("Day streak").label)")
        tap("Play today", then: 1)
        guard text("Row 1, column 1,").waitForExistence(timeout: 60) else { return }
        pause(1)
        let board = read()
        let n = Int(Double(board.count).squareRoot())
        let cells = answer(board, k: text("2 per row").exists ? 2 : 1)
        let places = spots(n)
        guard let last = cells.last, !places.isEmpty else { return host.note("RESULT B-004 not shown: no answer found") }
        place(Array(cells.dropLast()), on: places, every: 0.8)
        host.mark("one hedgehog left, waiting for midnight")
        while Date().timeIntervalSince(start) < 165 { pause(1) }
        host.mark("after midnight: last hedgehog")
        doubleTouch(places[last])
        _ = waitForWin("B-004")
        leaveWin("Done", to: ["Play today", "Done for today", "No thanks"])
        host.note("RESULT B-004 the new day's button: \(button("Play today").exists ? "Play today" : "Done for today")")
        pause(1.5)
        host.note("RESULT B-004 \(text("Day streak").label) after winning (it was 4 before)")
        host.picture("B-004")
        pause(2)
    }

    func testB005QuickRunLostOnHome() {
        launchHome(at: 40)
        tap("Quick Game")
        host.mark("best run before: \(text("Best run").label)")
        tap("Size 5 x 5")
        tap("Easy")
        tap("Start", then: 1)
        guard solveScreen(every: 0.9), waitForWin("B-005 garden 1") else { return }
        leaveWin()
        guard solveScreen(every: 0.9), waitForWin("B-005 garden 2") else { return }
        host.record("B-005")
        pause(2)
        host.mark("two gardens won, house button")
        leaveWin("Home", to: ["Quick Game"])
        host.note("RESULT B-005 Continue on Home: \(button("Continue: Garden 3").exists ? "yes" : "no")")
        tap("Quick Game", then: 2)
        host.note("RESULT B-005 after a run of 2 gardens: \(text("Best run").label)")
        host.picture("B-005")
        tap("Continue: Garden 3", then: 1)
        guard text("Row 1, column 1,").waitForExistence(timeout: 60) else { return }
        pause(1.5)
        host.note("RESULT B-005 garden 3 opens with \(hearts()) hearts (3 before)")
        let cells = answer(read(), k: 1)
        for _ in 0..<3 { wrong(cells) }
        guard waitThroughAds(["Done"], 30, adName: "B-005 fail") != nil else { return }
        tap("Done", then: 0.3)
        throughAd(leaving: "Done", back: ["New run"], adName: "B-005 run over")
        pause(2)
        host.note("RESULT B-005 run over: new best run shown: \(text("New best run!").exists ? "yes" : "no")")
        host.picture("B-005-run-over")
        pause(1.5)
    }

    func testB006AdInsideTheNextLevel() {
        host.run("reinstall")
        launch(["-reviewstart", "1"])
        _ = waitFor("Quick Game", 40)
        tap("Play", then: 1.5)
        solve(1, every: 0.9)
        guard waitForWin("B-006") else { return }
        host.record("B-006")
        pause(1)
        tap("Double Coins", then: 0.5)
        // Outside the EU only Apple's question comes, inside the EU Google's form first.
        var answers = 0
        for _ in 0..<30 where answers < 2 {
            if answerAlert() { answers += 1 } else { pause(0.2) }
        }
        host.mark("Next again and again, while the ad is awaited")
        var isOnLevel = false
        var covered = false
        for _ in 0..<60 where !covered && !isOnLevel {
            if button("Next").exists, let place = place(of: button("Next")) { touch(place) }
            pause(0.4)
            isOnLevel = button("Pause").exists
            covered = !isOnLevel && !button("Next").exists
        }
        host.note("RESULT B-006 level 2 opened under the ad: \(isOnLevel ? "yes" : "no"), the ad came over the win panel: \(covered ? "yes" : "no")")
        host.picture("B-006")
        let back = waitThroughAds(["Next"], 110, adName: "B-006")
        pause(1.5)
        host.note("RESULT B-006 after the ad: \(back == nil ? "win panel NOT there" : "win panel is there")")
        host.picture("B-006-after")
        leaveWin()
        host.mark("level 2 opens with the next tap")
        pause(1.5)
    }

    // MARK: P2

    func testB008TwoHeartsForOneDoubleTap() {
        launchHome(at: 12)
        tap("Play", then: 2)
        tap("Hedgehog", then: 1)
        host.record("B-008")
        pause(2)
        host.mark("Hedgehog mode, \(hearts()) hearts, one double tap on a wrong spot")
        wrong(Self.level(12).q)
        pause(1)
        host.note("RESULT B-008 hearts after one double tap in Hedgehog mode: \(hearts()) of 3")
        pause(2)
    }

    func testB009PauseEscapesTheLoss() {
        launchHome(at: 40)
        tap("Quick Game")
        tap("Size 5 x 5")
        tap("Easy")
        tap("Start", then: 1)
        guard text("Row 1, column 1,").waitForExistence(timeout: 60) else { return }
        pause(1.5)
        let cells = answer(read(), k: 1)
        let places = spots(5)
        wrong(cells)
        wrong(cells)
        let board = read()
        guard let bad = board.indices.first(where: { board[$0].what == "empty" && !cells.contains($0) }), let pauseButton = Optional(button("Pause").frame) else {
            return host.note("RESULT B-009 not shown: no third wrong spot")
        }
        host.record("B-009")
        pause(1.5)
        host.mark("\(hearts()) heart left, third mistake, then Pause at once")
        let stop = CGPoint(x: pauseButton.midX, y: pauseButton.midY)
        // Pause and Start again before the fail panel comes, 1.5 s after the mistake. The place of "Start again" on
        // a 390 x 844 phone is from the pictures.
        let again = CGPoint(x: 195, y: 452)
        _ = DirectTouch.taps([
            .init(place: places[bad], time: 0), .init(place: places[bad], time: 0.15),
            .init(place: stop, time: 0.5), .init(place: again, time: 1.15)
        ])
        host.mark("taps: wrong spot twice, Pause 0.35 s later, where Start again was 0.65 s after that, then Pause")
        for _ in 0..<4 { touch(stop); pause(0.2) }
        let isPaused = button("Keep playing").exists
        pause(3)
        host.note("RESULT B-009 pause panel over the lost board: \(isPaused ? "yes" : "no"), fail panel: \(button("Done").exists ? "yes" : "no")")
        pause(2)
    }

    func testB010NeighborTap() {
        launchHome(at: 12)
        tap("Play", then: 2)
        let info = Self.level(12)
        let places = spots(info.n)
        guard places.count > 8 else { return }
        // A free spot that is not part of the answer, with a free spot to its right.
        let board = read()
        guard let cell = board.indices.first(where: {
            $0 % info.n < info.n - 1 && board[$0].what == "empty" && board[$0 + 1].what == "empty" && !info.q.contains($0)
        }) else { return }
        host.record("B-010")
        pause(2)
        let step = places[cell + 1].x - places[cell].x
        host.mark("20 times two quick taps: one in the middle of a spot, one on the left side of the next spot")
        // The first spot answers up to 0.62 of a cell from its middle, so 0.75 is clearly the next one.
        let beside = CGPoint(x: places[cell].x + step * 0.75, y: places[cell].y)
        var right = 0
        for _ in 0..<20 {
            if !DirectTouch.taps([.init(place: places[cell], time: 0), .init(place: beside, time: 0.18)]) {
                host.mark("exact times are not possible here")
                break
            }
            pause(0.6)
            let after = read()
            if after.count > cell + 1, after[cell].what == "pebble", after[cell + 1].what == "pebble" { right += 1 }
            // Take the pebbles away again, slowly.
            for spot in [cell, cell + 1] where after.count > spot && after[spot].what == "pebble" {
                touch(places[spot])
                pause(0.5)
            }
        }
        host.note("RESULT B-010 two pebbles after two quick taps on neighbouring spots: \(right) of 20, hearts \(hearts())")
        pause(1.5)
    }

    func testB011OtherBoardDeletesTheOpenOne() {
        launchHome(at: 45)
        tap("Play", then: 2)
        let info = Self.level(45)
        let places = spots(info.n)
        guard !places.isEmpty else { return }
        place(Array(info.q.filter { !info.s.contains($0) }.prefix(3)), on: places, every: 0.9)
        let before = read().filter { $0.what == "hedgehog" }.count
        host.record("B-011")
        pause(1.5)
        host.mark("level 45 with \(before) hedgehogs placed, Pause, Home")
        tap("Pause")
        tap("Home", then: 1.5)
        host.mark("Home offers: \(playLabel())")
        tap("Daily Garden", then: 1.5)
        tap("Play today", then: 3)
        tap("Pause")
        tap("Home", then: 1.5)
        host.mark("only looked into the daily garden. Home now says: \(playLabel())")
        tap("Continue", then: 3)
        host.note("RESULT B-011 hedgehogs on level 45 after looking into the Daily Garden: \(read().filter { $0.what == "hedgehog" }.count) (\(before) before)")
        pause(1.5)
    }

    func testB012ShopLosesTheHint() {
        launchHome(at: 45)
        tap("Play", then: 2)
        host.record("B-012")
        pause(1.5)
        let before = button("Hint").label
        tap("Hint", then: 2)
        host.mark("hint card open. Hint button before: \(before)")
        let shop = app.buttons.matching(NSPredicate(format: "label ENDSWITH ' Coins'")).firstMatch.frame
        touch(CGPoint(x: shop.midX, y: shop.midY))
        pause(2)
        tap("Back", then: 3)
        let card = text("Bramble's hint").exists
        host.note("RESULT B-012 hint card after the shop: \(card ? "open" : "gone")")
        host.mark("app closed with the hint open, opened again")
        app.terminate()
        pause(1)
        launch()
        _ = waitFor("Quick Game", 40)
        pause(1)
        tap("Continue", then: 3)
        host.note("RESULT B-012 hint card after closing the app: \(text("Bramble's hint").exists ? "open" : "gone")")
        for name in ["Put pebbles", "Move in", "Take it away"] where button(name).exists { tap(name, then: 2) }
        host.note("RESULT B-012 Hint button before: \(before), now: \(button("Hint").exists ? button("Hint").label : "?")")
        pause(1.5)
    }

    func testB013KeepGoingTwice() {
        launchHome(at: 40)
        tap("Quick Game")
        tap("Size 5 x 5")
        tap("Easy")
        tap("Start", then: 1)
        guard text("Row 1, column 1,").waitForExistence(timeout: 60) else { return }
        pause(1.5)
        var cells = answer(read(), k: 1)
        for _ in 0..<3 { wrong(cells) }
        guard waitFor("1 heart for 120", 20) else { return host.note("RESULT B-013 not shown: no fail panel") }
        tap("1 heart for 120", then: 3)
        guard solveScreen(every: 0.9), waitForWin("B-013 garden 1") else { return }
        leaveWin()
        _ = text("Row 1, column 1,").waitForExistence(timeout: 60)
        host.record("B-013")
        pause(2)
        host.mark("garden 2, the one extra heart of this run is used. Pause, Home, Continue")
        tap("Pause")
        tap("Home", then: 1.5)
        tap("Continue: Garden 2", then: 3)
        cells = answer(read(), k: 1)
        for _ in 0..<3 where !button("Done").exists { wrong(cells) }
        _ = waitFor("Done", 15)
        pause(1)
        host.note("RESULT B-013 extra heart offered a second time in the run: \(button("1 heart for 120").exists ? "yes" : "no")")
        host.picture("B-013")
        pause(2)
    }

    func testB014DoneForTodayTomorrow() {
        launchBeforeMidnight(100, ["-reviewstart", "40", "-reviewstreak", "2"])
        let start = Date()
        tap("Daily Garden", then: 1.5)
        tap("Play today", then: 1)
        guard solveScreen(every: 0.8), waitForWin("B-014") else { return }
        leaveWin("Done", to: ["Play today", "Done for today", "No thanks"])
        if waitFor("No thanks", 2) { tap("No thanks") }
        host.record("B-014")
        host.mark("daily garden done, app to the background until after midnight")
        XCUIDevice.shared.press(.home)
        while Date().timeIntervalSince(start) < 172 { pause(1) }
        app.activate()
        pause(3)
        host.note("RESULT B-014 on the next day the button says: \(button("Done for today").exists ? "Done for today" : (button("Play today").exists ? "Play today" : "?"))")
        host.picture("B-014")
        tap("Back", then: 1.5)
        tap("Daily Garden", then: 1.5)
        host.mark("opened again: \(button("Play today").exists ? "Play today" : "Done for today")")
        pause(1.5)
    }

    func testB015MessageOutOfSight() {
        launchHome(at: 12, coins: 100)
        tap("Shop", then: 2)
        swipeUp()
        swipeUp()
        host.record("B-015")
        pause(1.5)
        host.mark("100 Coins, tap 5 hints for 250")
        tap("5 hints", then: 1.5)
        let note = text("Not enough Coins")
        host.note("RESULT B-015 message exists: \(note.exists), its place: \(note.exists ? "\(note.frame)" : "-"), screen height \(app.frame.height)")
        pause(1.5)
        host.mark("scroll up: the message was at the top")
        swipeUp(from: 0.3, to: 0.8)
        swipeUp(from: 0.3, to: 0.8)
        pause(1.5)
    }

    // MARK: Checks without a clip of their own

    func testZ1DoublePayment() {
        launchHome(at: 27, coins: 500)
        tap("Play", then: 2)
        for _ in 0..<3 { wrong(Self.level(27).q) }
        guard waitFor("1 heart for 120", 20) else { return }
        host.record("check-double-payment")
        pause(1)
        let frame = button("1 heart for 120").frame
        host.mark("double tap on the 120 Coins button")
        doubleTouch(CGPoint(x: frame.midX, y: frame.midY))
        pause(2.5)
        let coins = app.buttons.matching(NSPredicate(format: "label ENDSWITH ' Coins'")).firstMatch.label
        host.note("RESULT double tap on \"1 heart for 120\" with 500 Coins: now \(coins), hearts \(hearts())")
    }

    /// A player in the EU who says no: are there still ads, and does the game go on?
    func testZ3RefuseConsent() {
        host.run("reinstall")
        refusesConsent = true
        launchHome(at: 20)
        host.record("check-consent-refused")
        for level in 20...22 {
            if level == 20 { tap("Play", then: 2) } else { leaveWin() }
            solve(level, every: 0.9)
            guard waitForWin("consent refused, level \(level)") else { return }
            pause(level == 20 ? 30 : 20)
        }
        tap("Double Coins", then: 0.5)
        let isAd = throughAd(leaving: "Next", back: ["Next"], adName: "consent-refused")
        host.note("RESULT consent refused: three levels won, reward ad after tapping Double Coins: \(isAd ? "yes" : "no"), message: \(text("No ad is available").exists ? "No ad is available right now." : "-")")
        pause(1.5)
    }

    func testZ2LessMotion() {
        launchHome(at: 12)
        host.record("check-hearts-and-twist-card")
        tap("Play", then: 2)
        for _ in 0..<2 { wrong(Self.level(12).q) }
        host.mark("second lost heart: does it crack like the first?")
        pause(2)
        app.terminate()
        launch(["-reviewstart", "151"])
        _ = waitFor("Quick Game", 40)
        tap("Play", then: 1)
        _ = waitFor("Got it", 10)
        host.mark("hose card: do pebbles appear in the small garden?")
        pause(6)
    }
}
