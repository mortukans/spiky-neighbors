import XCTest

/// Round R02: the lines of RETEST.md part A that need more than the clips of ReviewBugs.
extension ReviewBugs {

    private var coinsPill: XCUIElement {
        return app.buttons.matching(NSPredicate(format: "label ENDSWITH ' Coins'")).firstMatch
    }

    private func hedgehogs() -> Int {
        return read().filter { $0.what.contains("hedgehog") }.count
    }

    /// The last hedgehog, and 0.65 s later a tap on Coins or Pause. The first two rounds are filmed.
    private func lastHedgehogThen(_ name: String, rounds: Int) {
        var wins = 0
        var opened = 0
        for round in 1...rounds {
            launchHome(at: 12)
            var places: [CGPoint] = []
            guard let cell = almostSolve(12, places: &places).first else { continue }
            let target = name == "Coins" ? coinsPill : button("Pause")
            guard let spot = place(of: target) else { continue }
            if round == 1 { host.record("B-001-\(name)") }
            _ = DirectTouch.taps([.init(place: places[cell], time: 0), .init(place: places[cell], time: 0.15), .init(place: spot, time: 0.8)])
            pause(1)
            if button("Back").exists || button("Keep playing").exists { opened += 1 }
            if waitForWin("B-001 \(name) \(round)") { wins += 1 }
            if round == 2 { host.stop() }
        }
        host.note("RESULT B-001 last hedgehog, then \(name) at once: \(wins) of \(rounds) times the win panel, \(opened) times something else opened")
    }

    func testR01CoinsTenTimes() { lastHedgehogThen("Coins", rounds: 10) }

    func testR02PauseTenTimes() { lastHedgehogThen("Pause", rounds: 10) }

    func testR03KillFiveTimes() {
        host.record("B-002-five-times")
        var kept = 0
        for round in 1...5 {
            launchHome(at: 12, coins: 1_000)
            var places: [CGPoint] = []
            guard let cell = almostSolve(12, places: &places).first else { continue }
            host.mark("round \(round): last hedgehog, app closed half a second later")
            doubleTouch(places[cell])
            pause(0.35)
            app.terminate()
            pause(0.7)
            launch()
            _ = waitFor("Quick Game", 40)
            pause(1)
            let home = playLabel()
            let coins = coinsPill.label
            if home.contains("13"), coins != "1,000 Coins" { kept += 1 }
            host.mark("Home: \(home), \(coins)")
        }
        host.note("RESULT B-002 app closed 0.5 s after the last hedgehog: level 12 finished and paid \(kept) of 5 times")
    }

    /// Level 45, the Daily Garden and a Quick Game run, all half done, all still there.
    func testR04ThreeOpenBoards() {
        launchHome(at: 45)
        host.record("B-011-three-boards")
        tap("Play", then: 2)
        let info = Self.level(45)
        place(Array(info.q.filter { !info.s.contains($0) }.prefix(3)), on: spots(info.n), every: 0.9)
        let level = hedgehogs()
        tap("Pause")
        tap("Home", then: 1.5)
        tap("Daily Garden", then: 1.5)
        tap("Play today", then: 1)
        let daily = placeTwo()
        tap("Pause")
        tap("Home", then: 1.5)
        tap("Quick Game")
        tap("Size 5 x 5")
        tap("Easy")
        tap("Start", then: 1)
        let quick = placeTwo()
        tap("Pause")
        tap("Home", then: 1.5)
        host.picture("B-011-home")
        host.mark("all three are half done; now each again")
        tap("Continue", then: 3)
        let levelAgain = hedgehogs()
        tap("Pause")
        tap("Home", then: 1.5)
        tap("Daily Garden", then: 1.5)
        tap("Play today", then: 3)
        let dailyAgain = hedgehogs()
        tap("Pause")
        tap("Home", then: 1.5)
        tap("Quick Game")
        tap("Continue: Garden 1", then: 3)
        let quickAgain = hedgehogs()
        host.note("RESULT B-011 hedgehogs before and after: level 45 \(level)/\(levelAgain), daily \(daily)/\(dailyAgain), quick \(quick)/\(quickAgain)")
        pause(1)
        tap("Pause")
        tap("Home", then: 1.5)
        launchHome(at: 60)
        tap("Play", then: 2.5)
        if waitFor("Got it", 1) { tap("Got it") }
        tap("Pause")
        tap("Home", then: 1.5)
        host.note("RESULT board that was only looked at: Home says \(playLabel())")
    }

    private func placeTwo() -> Int {
        guard text("Row 1, column 1,").waitForExistence(timeout: 60) else { return -1 }
        pause(1.5)
        let board = read()
        let n = Int(Double(board.count).squareRoot())
        let cells = answer(board, k: text("2 per row").exists ? 2 : 1)
        place(Array(cells.prefix(2)), on: spots(n), every: 0.9)
        return hedgehogs()
    }

    /// The build of round R01 leaves a half-finished board, then this build is installed over it.
    func testR05UpdateFromTheOldBuild() {
        host.run("old")
        launchHome(at: 45)
        host.record("B-011-update")
        tap("Play", then: 2)
        let info = Self.level(45)
        place(Array(info.q.filter { !info.s.contains($0) }.prefix(3)), on: spots(info.n), every: 0.9)
        let before = hedgehogs()
        app.terminate()
        host.mark("new build installed over the old one")
        host.run("new")
        launch()
        _ = waitFor("Quick Game", 40)
        pause(1)
        host.mark("Home: \(playLabel())")
        tap("Continue", then: 3)
        host.note("RESULT update from the R01 build: hedgehogs on level 45 before \(before), after \(hedgehogs()); \(coinsPill.label)")
        pause(1.5)
    }

    func testR06NoAdAfterTheExtraHeart() {
        launchHome(at: 27)
        tap("Play", then: 2)
        let answer = Self.level(27).q
        host.record("R01-23")
        for _ in 0..<3 { wrong(answer) }
        guard waitFor("1 heart for 120", 20) else { return }
        pause(1)
        tap("1 heart for 120", then: 1)
        host.mark("extra heart taken, playing for 65 seconds")
        pause(65)
        wrong(answer)
        guard waitFor("Try again", 20) else { return }
        pause(1)
        tap("Try again", then: 0.3)
        let back = waitThroughAds(["Pause", "Got it"], 40, adName: "R01-23")
        host.note("RESULT R01-23 lost again after the extra heart, Try again: ad \(lastSawAd ? "SHOWN" : "not shown"), board open: \(back == nil ? "no" : "yes")")
        pause(1.5)
    }

    func testR07DoubleTapsOnPaidButtons() {
        var hearts: [String] = []
        for _ in 0..<3 {
            launchHome(at: 27, coins: 500)
            tap("Play", then: 2)
            for _ in 0..<3 { wrong(Self.level(27).q) }
            guard waitFor("1 heart for 120", 20), let spot = place(of: button("1 heart for 120")) else { continue }
            pause(0.8)
            doubleTouch(spot)
            pause(2)
            hearts.append(coinsPill.label)
        }
        host.note("RESULT B-024 500 Coins, double tap on 1 heart for 120: \(hearts.joined(separator: ", "))")
        var hints: [String] = []
        for _ in 0..<3 {
            launchHome(at: 45, coins: 500)
            tap("Play", then: 2)
            let buy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Buy'")).firstMatch
            for _ in 0..<8 where !buy.exists {
                tap("Hint", wait: 3, then: 1.5)
                for name in ["Put pebbles", "Move in", "Take it away"] where button(name).exists { tap(name, then: 1.5) }
            }
            guard buy.exists, let spot = place(of: buy) else { continue }
            pause(0.8)
            doubleTouch(spot)
            pause(2)
            hints.append("\(coinsPill.label) and \(button("Hint").exists ? button("Hint").label : "?")")
        }
        host.note("RESULT R01-03 500 Coins, double tap on Buy hints: \(hints.joined(separator: "; "))")
    }

    func testR08SniffLeftHalfWay() {
        launchHome(at: 45)
        tap("Play", then: 2)
        let before = button("Sniff").label
        guard let sniff = place(of: button("Sniff")), let stop = place(of: button("Pause")) else { return }
        host.record("B-025")
        _ = DirectTouch.taps([.init(place: sniff, time: 0), .init(place: stop, time: 0.35)])
        pause(1)
        tap("Home", wait: 4, then: 1.5)
        tap(button("Continue").exists ? "Continue" : "Play", then: 2.5)
        host.note("RESULT B-025 Sniff button before: \(before), after leaving during the sniff: \(button("Sniff").label), hedgehogs on the board: \(hedgehogs())")
        pause(1)
    }

    /// R01-13: the film is searched for plain cream pictures afterwards.
    func testR09ScreenChanges() {
        launchHome(at: 45)
        host.record("R01-13-screen-changes")
        pause(1)
        for _ in 0..<10 {
            tap("Shop", then: 0.8)
            tap("Back", then: 0.8)
        }
        for _ in 0..<3 {
            if button("Play").exists { tap("Play", then: 2) } else { tap("Continue", then: 2) }
            tap("Pause", then: 0.8)
            tap("Start again", then: 2)
            tap("Pause", then: 0.8)
            tap("Home", then: 1)
        }
        host.mark("10 times shop and back, 3 times level, start again, home")
    }

    /// B-028: the three on the win panel were all on the board.
    func testR10Level38() {
        launchHome(at: 38)
        host.record("B-028")
        tap("Play", then: 2)
        solve(38, every: 1)
        pause(0.1)
        host.picture("B-028-board")
        _ = waitForWin("level 38")
        pause(3)
        host.picture("B-028-win")
    }

    /// B-040: the ad rules count every finished run at once.
    func testR11FourQuickRuns() {
        launch(["-reviewstart", "1"])
        _ = waitFor("Quick Game", 40)
        host.record("B-040")
        for run in 1...4 {
            if run == 1 {
                tap("Quick Game")
                tap("Size 5 x 5")
                tap("Easy")
            }
            tap("Start", then: 2)
            guard text("Row 1, column 1,").waitForExistence(timeout: 60) else { return host.note("PROBLEM B-040 run \(run) did not open") }
            pause(1)
            let cells = answer(read(), k: 1)
            for _ in 0..<3 { wrong(cells) }
            _ = waitThroughAds(["Done", "1 more heart"], 30, adName: "B-040 fail panel \(run)")
            tap("Done", then: 0.2)
            let isAd = throughAd(leaving: "Done", back: ["New run"], adName: "B-040-run-\(run)")
            host.note("RESULT B-040 ad after Quick Game run \(run): \(isAd ? "yes" : "no")")
            tap("New run", then: 1.5)
        }
    }

    /// B-048: the bubble next to a five figure number of Coins.
    func testR12BubbleAndCoins() {
        launchHome(at: 240, coins: 12_400)
        host.record("B-048")
        tap("Play", then: 0.4)
        guard text("Row 1, column 1,").waitForExistence(timeout: 40) else { return host.note("PROBLEM B-048 board did not open") }
        for shot in 1...4 {
            host.picture("B-048-12400-\(shot)")
            pause(0.4)
        }
        for _ in 0..<2 { wrong(Self.level(240).q) }
        for shot in 1...3 {
            host.picture("B-048-12400-last-heart-\(shot)")
            pause(0.4)
        }
        host.stop()
    }

    /// B-055: the pass opened and closed twenty times straight after a win with an ad.
    func testR13PassTwentyTimes() {
        launchHome(at: 21)
        tap("Play", then: 1.5)
        solve(21, every: 0.9)
        guard waitForWin("B-055") else { return }
        if !button("Prefer no ads?").exists {
            pause(45)
            leaveWin()
            solve(22, every: 0.9)
            _ = waitForWin("B-055 second level")
        }
        guard button("Prefer no ads?").exists else { return host.note("PROBLEM B-055 no interstitial came") }
        host.record("B-055")
        var opened = 0
        for _ in 1...20 {
            tap("Prefer no ads?", then: 0.9)
            if button("Close").exists { opened += 1 }
            tap("Close", then: 0.9)
        }
        host.note("RESULT B-055 pass opened \(opened) of 20 times, win panel still there: \(button("Next").exists ? "yes" : "no")")
        host.stop()
    }

    /// B-032: Less motion switched on in Settings, then Home, path and win panel.
    func testR14LessMotion() {
        launchHome(at: 12)
        tap("Settings", then: 1.5)
        let control = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Less motion'")).firstMatch
        guard control.waitForExistence(timeout: 8) else { return host.note("PROBLEM B-032 no switch Less motion") }
        if let spot = place(of: control) { touch(CGPoint(x: control.frame.maxX - 30, y: spot.y)) }
        pause(1)
        host.note("RESULT B-032 Less motion is on: \((control.value as? String) == "1" ? "yes" : "no")")
        tap("Back", then: 1)
        host.record("B-032")
        host.mark("Home")
        pause(5)
        host.mark("level 12")
        tap("Play", then: 1.5)
        solve(12, every: 0.7)
        _ = waitForWin("B-032")
        pause(4)
        host.stop()
    }

    /// The owner's rule of 26 December: a video ad after every fifth level won, none after a lost one.
    func testR15EveryFifthLevel() {
        launch(["-reviewstart", "4", "-reviewlevelswon", "3"])
        _ = waitFor("Quick Game", 40)
        pause(1)
        host.record("ads-every-fifth-level")
        tap("Play", then: 1.5)
        for level in 4...6 {
            if level == 6, waitFor("Got it", 10) { tap("Got it", then: 1.5) }
            guard text("Row 1, column 1,").waitForExistence(timeout: 60) else { return host.note("PROBLEM level \(level) did not open") }
            pause(1)
            solve(level, every: 2)
            guard waitForWin("level \(level)") else { return }
            host.note("RESULT win \(level): ad \(lastSawAd ? "SHOWN" : "not shown")")
            leaveWin()
        }
        guard text("Row 1, column 1,").waitForExistence(timeout: 60) else { return host.note("PROBLEM level 7 did not open") }
        pause(1)
        for _ in 0..<3 { wrong(Self.level(7).q) }
        guard waitFor("Try again", 20) else { return }
        pause(1)
        tap("Try again", then: 0.3)
        _ = waitThroughAds(["Pause"], 40, adName: "level 7 lost")
        host.note("RESULT level 7 lost, Try again: ad \(lastSawAd ? "SHOWN" : "not shown")")
        host.stop()
    }
}
