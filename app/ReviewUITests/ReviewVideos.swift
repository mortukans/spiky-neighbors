import XCTest

/// One test per recording of the review hand-off. Real app (no `-preview`), real speed, real touches.
final class ReviewVideos: ReviewCase {

    func test01FirstStart() {
        host.run("reinstall")
        host.record("01-first-start")
        pause(1.5)
        launch()
        host.mark("app opened for the first time after installing")
        XCTAssertTrue(waitForText("Row 3, column 1,", 60), "tutorial")
        host.mark("tutorial step 1")
        pause(2.5)
        var places = spots(4)
        guard places.count == 16 else { return host.note("PROBLEM tutorial board not found") }
        host.note("RESULT B-054 tutorial board, step 1: \(places[0])")
        host.mark("a spot that does not glow (B-036)")
        touch(places[3])
        pause(1.5)
        doubleTouch(places[8])
        _ = waitForText("No touching", 12)
        host.mark("tutorial step 2: one tap, one drag, one tap")
        pause(2.5)
        places = spots(4)
        host.note("RESULT B-054 tutorial board, step 2: \(places[0])")
        touch(places[4])
        pause(0.8)
        if !DirectTouch.drag([places[5], places[9], places[13]], seconds: 0.6) {
            point(places[5]).press(forDuration: 0.05, thenDragTo: point(places[13]))
        }
        pause(1)
        touch(places[12])
        _ = waitForText("One per row, one per column", 12)
        host.mark("tutorial step 3")
        pause(2.5)
        places = spots(4)
        host.note("RESULT B-054 tutorial board, step 3: \(places[0])")
        for cell in [1, 7, 14] {
            doubleTouch(places[cell])
            pause(1.6)
        }
        for level in 1...5 {
            guard waitForBoard() else { return host.note("PROBLEM level \(level) did not open") }
            pause(level <= 3 ? 3 : 1)
            host.mark("level \(level) open")
            solve(level, every: 1.7)
            guard waitForWin("level \(level)") else { return }
            if level > 3 { host.note("RESULT ad between level \(level) and its win panel: \(lastSawAd ? "yes" : "no")") }
            pause(1)
            if level < 5 { leaveWin() }
        }
        pause(1.5)
    }

    /// The board, with a rule card over it read and closed.
    private func waitForBoard() -> Bool {
        guard waitThroughAds(["Pause", "Got it"], 40, adName: "board opens") != nil else { return false }
        pause(1.5)
        if button("Got it").exists { host.mark("rule card"); pause(2.5); tap("Got it") }
        return waitFor("Pause", 10)
    }

    /// Goes on with the player of the first recording: the consent questions were asked. Starts at level 4 again.
    func test02AdsLevels4To8() {
        host.record("02-ads-levels-4-to-8")
        launch(["-reviewstart", "4"])
        _ = waitFor("Quick Game", 40)
        pause(2)
        if button("Play").exists { tap("Play") } else { tap("Continue") }
        for level in 4...8 {
            guard waitForBoard() else { return host.note("PROBLEM level \(level) did not open") }
            host.mark("level \(level) open")
            pause(level >= 6 ? 3 : 1)
            if level >= 6 { host.picture("ad-banner-level-\(level)") }
            solve(level, every: 4.6)
            guard waitForWin("level \(level)") else { return }
            if level == 5 {
                if tap("Double Coins", wait: 1, then: 0.5) {
                    throughAd(leaving: "Next", back: ["Next"], adName: "double-coins")
                }
                pause(3)
            }
            if level < 8 { leaveWin() }
            if level == 7, waitForBoard() {
                host.picture("R01-06-level-8")
                tap("Pause", then: 2)
                host.picture("R01-06-level-8-paused")
                tap("Keep playing", then: 1.5)
            }
        }
        pause(2)
    }

    func test03NewRules() {
        host.record("03-new-rules")
        for level in [16, 51, 101, 151, 201] {
            launch(["-reviewstart", String(level)])
            host.mark("app started again as a player who reached level \(level)")
            _ = waitFor("Quick Game", 40)
            tap("Play", then: 1.5)
            if waitFor("Got it", 12) {
                host.mark("rule card of level \(level)")
                pause(4)
                tap("Got it", then: 1.5)
            } else {
                host.note("PROBLEM level \(level): no rule card")
            }
            solve(level, every: 1.5)
            let isWon = waitForWin("level \(level)")
            pause(0.8)
            app.terminate()
            guard isWon else { return }
        }
    }

    func test04HardLevel() {
        host.record("04-hard-level")
        launchHome(at: 240)
        tap("Play", then: 2)
        host.mark("level 240 open")
        pause(2)
        solve(240, every: 2.2)
        _ = waitForWin("level 240")
        pause(1.5)
    }

    func test05FailAndRevive() {
        let level = 27
        let answer = Self.level(level).q
        launchHome(at: level)
        host.record("05-fail-and-revive")
        pause(1)
        tap("Play", then: 2)
        pause(1)
        for _ in 0..<3 { wrong(answer) }
        guard waitThroughAds(["Try again"], 30, adName: "fail panel") != nil else { return }
        host.mark("fail panel")
        pause(2.5)
        tap("1 more heart", then: 0.5)
        throughAd(leaving: "Try again", back: ["Pause", "Try again"], adName: "extra-heart")
        if button("Try again").exists {
            host.note("RESULT extra heart: the fail panel is still open, no heart from the ad")
            tap("1 heart for 120", then: 1)
        }
        host.mark("back on the board")
        pause(2.5)
        wrong(answer)
        guard waitThroughAds(["Try again"], 30, adName: "second fail panel") != nil else { return }
        host.mark("fail panel again, extra heart offered: \(button("1 more heart").exists ? "yes" : "no")")
        pause(2.5)
        tap("Try again", then: 0.2)
        throughAd(leaving: "Try again", back: ["Pause"], adName: "after-try-again")
        host.mark("same level from the start")
        pause(3)
    }

    func test06Modes() {
        launchHome(at: 40)
        host.record("06-modes")
        tap("Daily Garden")
        pause(1.5)
        tap("Play today", then: 1)
        host.mark("daily board")
        if solveScreen(every: 1.3) {
            _ = waitForWin("daily garden")
            leaveWin("Done", to: ["Play today", "Done for today", "No thanks"])
            pause(2)
            host.picture("daily-after-win")
            if waitFor("No thanks", 1) { host.mark("reminder question"); tap("No thanks") }
        } else {
            host.note("PROBLEM daily garden: no board or no answer found")
        }
        if button("Back").exists { tap("Back") }
        tap("Quick Game")
        tap("Size 5 x 5")
        tap("Easy")
        tap("Start", then: 1)
        host.mark("quick game, garden 1")
        if solveScreen(every: 1.2), waitForWin("quick garden 1") {
            leaveWin()
            host.mark("quick game, garden 2")
            _ = text("Row 1, column 1,").waitForExistence(timeout: 60)
            pause(1.5)
            let cells = answer(read(), k: 1)
            for _ in 0..<3 { wrong(cells) }
            _ = waitThroughAds(["Done", "1 more heart"], 30, adName: "quick fail panel")
            host.mark("fail panel of the run")
            pause(2)
            tap("Done", then: 0.2)
            throughAd(leaving: "Done", back: ["New run"], adName: "run-over")
            host.mark("run over")
            pause(2.5)
            tap("New run")
            pause(1.5)
        }
    }

    func test07AllMenus() {
        launchHome(at: 40, coins: 1_240)
        host.record("07-all-menus")
        pause(1)
        noAdsPass()
        tap("Gift")
        pause(1)
        tap("Take it", then: 2.5)
        tap("Continue", wait: 3)
        tap("Garden Path", then: 2)
        swipeUp(from: 0.4, to: 0.8)
        host.picture("menu-garden-path-scrolled")
        tap("Back")
        settings()
        tap("My Garden", then: 2)
        tap("Decor")
        tap("Buy", wait: 3, then: 2)
        host.picture("menu-decor-after-buying")
        tap("Neighbors")
        tap("Bramble", then: 2)
        host.picture("menu-tap-on-bramble")
        if waitFor("Close", 1) { tap("Close") }
        if !button("Quick Game").exists { tap("Back") }
        if !button("Quick Game").exists { tap("Back") }
        shop()
        play()
    }

    private func noAdsPass() {
        tap("No ads", then: 2)
        tap("Monthly", then: 1.5)
        host.picture("menu-pass-monthly")
        tap("Yearly", then: 1)
        tap("Restore", then: 1)
        for _ in 0..<6 where !answerAlert() { pause(1) }
        host.picture("menu-pass-restore")
        host.note("RESULT B-051 pass, Restore and Apple's window closed: \(text("No earlier purchase").exists ? "says nothing was found" : "says nothing")")
        if waitFor("Got it", 2) { tap("Got it") }
        outside("Terms")
        outside("Privacy")
        tap("Close", then: 1.5)
    }

    /// A link that leaves the app.
    private func outside(_ label: String) {
        guard tap(label, then: 4) else { return }
        let left = app.state != .runningForeground
        host.note("RESULT link \"\(label)\": \(left ? "opened outside the app" : "app stayed in front")")
        host.picture("link-\(label.filter { $0.isLetter })")
        _ = answerAlert()
        app.activate()
        pause(1.5)
    }

    private func settings() {
        tap("Settings", then: 1.5)
        for name in ["Sounds", "Music", "Vibration", "Auto pebbles", "Stronger bed lines", "Less motion"] {
            let toggle = app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            guard toggle.waitForExistence(timeout: 3) else { host.mark("NOT FOUND: switch \"\(name)\""); continue }
            let before = toggle.value as? String ?? "?"
            for _ in 0..<2 {
                touch(CGPoint(x: toggle.frame.maxX - 30, y: toggle.frame.midY))
                pause(0.7)
                if before == toggle.value as? String ?? "?" { continue }
                host.mark("switch \"\(name)\" changed")
            }
            let after = toggle.value as? String ?? "?"
            host.mark("switch \"\(name)\" \(before) -> back to \(after)")
        }
        swipeUp()
        swipeUp()
        host.picture("menu-settings-bottom")
        tap("How to play", then: 2)
        tap("Got it")
        tap("Restore purchases", then: 1)
        for _ in 0..<6 where !answerAlert() { pause(1) }
        host.picture("menu-settings-restore")
        if waitFor("Got it", 1) { tap("Got it") }
        tap("Help and feedback", then: 1.5)
        host.note("RESULT R01-11 help without a mail app: \(text("No mail app found").exists ? text("No mail app found").label.components(separatedBy: ":")[0] : "nothing shown")")
        host.picture("menu-help-no-mail")
        outside("Terms of use")
        outside("Privacy policy")
        tap("Back")
    }

    private func shop() {
        tap("Shop", then: 2)
        if tap("Watch an ad", wait: 1, then: 0.5) {
            throughAd(leaving: "Back", back: ["Back"], adName: "free-coins")
            pause(2)
        }
        swipeUp()
        host.picture("menu-shop-bottom")
        tap("5 hints", then: 1.5)
        swipeUp(from: 0.3, to: 0.8)
        let pack = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '600 Coins'")).firstMatch
        if pack.exists {
            host.mark("tap the 600 Coins pack, \(pack.label)")
            touch(CGPoint(x: pack.frame.midX, y: pack.frame.midY))
            pause(6)
            host.picture("menu-shop-buy-window")
            for _ in 0..<3 { _ = answerAlert(); pause(1) }
            app.activate()
        } else {
            host.mark("NOT FOUND: 600 Coins pack")
        }
        pause(1.5)
        tap("Back")
        if !button("Quick Game").exists { tap("Back") }
    }

    private func play() {
        if button("Continue").exists { tap("Continue", then: 2) } else { tap("Play", then: 2) }
        pause(1.5)
        let places = spots(Self.level(40).n)
        if places.count > 5 { touch(places[0]); pause(0.6) }
        tap("Undo")
        tap("Hedgehog")
        tap("Pebble")
        tap("Hint", then: 2)
        for name in ["Put pebbles", "Move in", "Take it away"] where button(name).exists { tap(name, then: 2.5) }
        tap("Sniff", then: 4)
        tap("Pause", then: 1.5)
        tap("How to play", then: 2)
        tap("Got it", then: 1.5)
        host.note("RESULT after closing How to play from Pause: pause panel \(button("Keep playing").exists ? "is open" : "is closed, the board runs")")
        if !button("Start again").exists { tap("Pause", then: 1.5) }
        tap("Start again", then: 2.5)
        tap("Pause", then: 1.5)
        tap("Home", then: 2)
    }

    func test08Stress() {
        let level = 45
        launchHome(at: level)
        host.record("08-stress")
        let playButton = button("Play").frame
        host.mark("two quick taps on Play")
        doubleTouch(CGPoint(x: playButton.midX, y: playButton.midY))
        guard waitFor("Pause", 30) else { return host.note("PROBLEM no board after two quick taps on Play") }
        pause(1)
        let info = Self.level(level)
        let places = spots(info.n)
        guard !places.isEmpty else { return host.note("PROBLEM stress: no board") }
        host.mark("fast taps all over the board")
        for cell in stride(from: 0, to: places.count, by: 3) { touch(places[cell]) }
        host.mark("two hedgehogs at once, the second during the landing of the first")
        let cells = info.q.filter { !info.s.contains($0) }
        doubleTouch(places[cells[0]])
        doubleTouch(places[cells[1]])
        pause(1.5)
        host.mark("pause during a wrong hedgehog's roll")
        let board = read()
        if let bad = board.indices.first(where: { board[$0].what != "taken" && !board[$0].what.contains("hedgehog") && board[$0].bed != "pond" && !info.q.contains($0) }) {
            doubleTouch(places[bad])
            tap("Pause", wait: 2, then: 1)
            pause(1)
            tap("Keep playing", then: 1.5)
        }
        let before = summary()
        host.mark("home button, five seconds away, back")
        XCUIDevice.shared.press(.home)
        pause(5)
        app.activate()
        pause(2.5)
        host.mark("pause panel after coming back: \(button("Keep playing").exists ? "yes" : "no")")
        tap("Keep playing", wait: 2)
        host.note("RESULT board after background: \(summary() == before ? "same" : "DIFFERENT")")
        host.mark("force quit and open again")
        app.terminate()
        pause(1)
        launch()
        _ = waitFor("Quick Game", 40)
        pause(1.5)
        host.picture("stress-home-after-force-quit")
        host.mark("Home shows Continue: \(button("Continue").exists ? "yes" : "no")")
        if button("Continue").exists { tap("Continue", then: 2.5) } else { tap("Play", then: 2.5) }
        host.note("RESULT board after force quit: \(summary() == before ? "same" : "DIFFERENT")")
        leaveAfterWin(level, cells, places)
        pause(1)
    }

    /// The app is closed between the last hedgehog and the win panel. Is the win kept?
    private func leaveAfterWin(_ level: Int, _ cells: [Int], _ places: [CGPoint]) {
        let board = read()
        let missing = cells.filter { board.count > $0 && !board[$0].what.contains("hedgehog") }
        place(missing, on: places, every: 0.8)
        host.mark("last hedgehog is home, force quit before the win panel")
        app.terminate()
        pause(1)
        launch()
        _ = waitFor("Quick Game", 40)
        pause(1.5)
        let next = button("Play").exists ? button("Play").label : button("Continue").label
        host.note("RESULT closed between the last hedgehog and the win panel of level \(level): Home now says \"\(next)\"")
        host.picture("stress-home-after-quit-at-win")
    }

    private func summary() -> String {
        return read().map { $0.what }.joined(separator: "|")
    }

    // MARK: Without a recording

    func test09Performance() {
        for level in [1, 140, 300] {
            launchHome(at: max(2, level))
            if level == 1 { launch(["-reviewstart", "1"]); _ = waitFor("Quick Game", 40) }
            tap("Play", then: 2)
            if waitFor("Got it", 2) { tap("Got it") }
            let info = Self.level(level)
            let places = spots(info.n)
            place(Array(info.q.filter { !info.s.contains($0) }.dropLast()), on: places, every: 1.6)
            pause(12)
            host.run("pull", "perf-level-\(level).csv")
        }
        launchHome(at: 40)
        tap("Quick Game")
        tap("Size 7 x 7")
        tap("Start", then: 1)
        let end = Date().addingTimeInterval(330)
        var gardens = 0
        while Date() < end {
            guard solveScreen(every: 1.4), waitForWin("endless") else { break }
            gardens += 1
            leaveWin()
        }
        host.note("RESULT endless: \(gardens) gardens in a row in 5.5 minutes")
        host.run("pull", "perf-endless.csv")
    }

    /// The network to Apple and Google is blocked on the Mac while this runs.
    func test10Offline() {
        host.run("reinstall")
        host.run("offline")
        launchHome(at: 40)
        tap("Shop", then: 4)
        host.picture("state-shop-offline")
        tap("Back")
        tap("No ads", then: 4)
        host.picture("state-pass-offline")
        tap("Restore", then: 6)
        _ = answerAlert()
        host.picture("state-pass-restore-offline")
        if waitFor("Got it", 2) { tap("Got it") }
        tap("Close", then: 1.5)
        tap("Play", then: 2)
        if waitFor("Got it", 2) { tap("Got it") }
        let answer = Self.level(40).q
        for _ in 0..<3 { wrong(answer) }
        _ = waitFor("1 more heart", 20)
        pause(1)
        let start = Date()
        tap("1 more heart", then: 1)
        _ = waitForText("No ad is available", 25)
        host.note("RESULT extra heart without network: answer after \(Int(Date().timeIntervalSince(start))) s, message shown: \(text("No ad is available").exists)")
        host.picture("state-no-ad-available")
        host.run("online")
    }
}
