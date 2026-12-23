#if DEBUG
import Foundation

/// Debug builds only. Launch arguments `-preview -tour`: the app walks through every screen and plays real boards,
/// so one launch on CI gives all pictures of 06_SCREENS plus gameplay moments and a few checks of the real flow.
///
/// Handshake with .github/workflows/ios-ci.yml, because a CI simulator can be ten times slower than a phone and fixed
/// waits then show half-loaded screens: the app writes the picture's name to Documents/tour/now.txt and stands still
/// until CI has taken the screenshot and deleted the file. Results of the checks go to Documents/tour/log.txt.
@MainActor
enum ScreenTour {
    static var isOn: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-preview") && arguments.contains("-tour")
    }

    /// Set by SpikyBoardView when a board is ready.
    static var board: RunningGame?
    /// Set by OnboardingScreen.
    static weak var onboarding: OnboardingFlow?

    private static var isRunning = false
    private static var lines: [String] = []

    private static var folder: URL {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tour")
    }

    static func runIfAsked(_ app: AppModel) async {
        guard isOn, !isRunning else { return }
        isRunning = true
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        await pause(1.0)
        if let set = ReviewHelper.value("-reviewset") {
            await ReviewTour.run(set, app)
            await shoot("END")
            return
        }
        await shoot("01_splash")
        app.reset(to: .onboarding)
        for step in 1...3 {
            await pause(0.8)
            onboarding?.jump(to: step)
            await pause(1.2)
            await shoot("0\(step + 1)_onboarding_\(step)")
        }
        fillSave(app)
        await screens(app)
        await gameplay(app)
        await checks(app)
        await shoot("END")
    }

    // MARK: Screens

    /// `-short`: without the pictures that only differ in the board. For the second phone size.
    private static var isShort: Bool { return ProcessInfo.processInfo.arguments.contains("-short") }

    private static func screens(_ app: AppModel) async {
        app.reset(to: .home)
        await pause(1.5)
        await shoot("05_home")
        await open(app, .gardenPath(chapter: 1), "06_garden_path")

        await play(app, level: 12, moves: 3, "07_play_first_beds")
        if !isShort {
            await play(app, level: 44, moves: 4, "08_play_sleeper")
            await play(app, level: 67, moves: 4, "09_play_ponds")
            await play(app, level: 130, moves: 2, "10_play_fog")
            await play(app, level: 220, moves: 7, "11_play_two_by_two")
            await play(app, level: 268, moves: 3, "12_play_hose")
        }
        await play(app, level: 300, moves: 5, "12b_play_last_level")

        await play(app, level: 88, moves: 3, nil)
        if let game = board, let hint = game.model.findHint() {
            game.model.open(hint)
            game.scene.showHint(hint)
        }
        await pause(1.2)
        await shoot("13_hint")

        await play(app, level: 151, moves: 0, nil)
        await overlay(app, .twist(TwistIntro(key: "hose", level: 151)), "14_twist_card")
        await play(app, level: 37, moves: 3, nil)
        await overlay(app, .pause, "15_paused")
        await overlay(app, .fail, "17_fail")
        await overlay(app, .outOfHints(.hint), "18_out_of_hints")
        await overlay(app, .howToPlay, "19_how_to_play")

        app.reset(to: .home)
        await open(app, .daily, "20_daily_garden")
        await open(app, .quickGame, "21_quick_game")
        await open(app, .runOver(RunSummary(gardens: 4, coins: 60, isBest: false)), "22_run_over")
        await open(app, .myGarden(.neighbors), "23_my_garden_neighbors")
        await open(app, .myGarden(.decor), "24_my_garden_decor")
        await open(app, .neighborCard(.buzz), "25_neighbor_card")
        await open(app, .shop, "26_shop")
        await open(app, .noAdsPass(from: "tour"), "27_no_ads_pass")
        await open(app, .settings, "28_settings")
        app.reset(to: .home)
        await overlay(app, .dailyGift, "29_daily_gift")
        app.dismissOverlay()
    }

    // MARK: Gameplay

    /// One level from the first tap to the win panel, with the moments a player sees. The board is frozen
    /// (scene speed 0) for each picture, so a slow simulator still shows the middle of an animation.
    private static func gameplay(_ app: AppModel) async {
        await play(app, level: 38, moves: 0, nil)
        guard let game = board else { return }
        let model = game.model
        await shoot("40_game_start")

        // A wrong spot first: any free cell that is not part of the answer.
        if let wrong = model.level.beds.indices.first(where: {
            model.level.beds[$0] >= 0 && model.state.cells[$0] == .empty && !model.blocked[$0] && !model.level.solution.contains($0)
        }) {
            let hearts = model.state.hearts
            model.play(.place(wrong))
            await freeze(game, after: 0.36, "41_game_ouch")
            await freeze(game, after: 0.5, "42_game_roll_away")
            check("wrong spot costs one heart", model.state.hearts == hearts - 1)
            await pause(1.4)
        }
        var number = 43
        let order = SpikySolver.solve(model.level, model.tables).order.filter { model.state.cells[$0] != .hedgehog }
        for (index, cell) in order.enumerated() {
            model.play(.place(cell))
            if index < 3 {
                await freeze(game, after: index == 0 ? 0.27 : 0.5, "\(number)_game_move_\(index + 1)")
                number += 1
            }
            if index < order.count - 1 { await pause(1.2) }
        }
        check("board is won", model.state.status == .won)
        await freeze(game, after: 1.0, "46_game_celebration")

        // From here the real flow of PlayScreen: celebration, reward, possible ad, win panel.
        let isShown = await wait(20) { if case .win? = app.overlay { return true } else { return false } }
        check("win panel opens by itself", isShown)
        await pause(2.6)
        await shoot("16_win")
    }

    // MARK: Checks

    private static func checks(_ app: AppModel) async {
        // Leaving the board through the shop and coming back shows the same board.
        await play(app, level: 45, moves: 2, nil)
        let before = board?.model.state.cells
        app.go(.shop)
        await pause(1.0)
        board = nil
        app.back()
        let isBack = await wait(20) { board != nil }
        check("board is the same after the shop", isBack && before != nil && board?.model.state.cells == before)

        // Three wrong spots open the fail panel.
        if let model = board?.model {
            for cell in model.level.beds.indices where model.state.status == .playing {
                guard model.level.beds[cell] >= 0, model.state.cells[cell] == .empty, !model.blocked[cell],
                      !model.level.solution.contains(cell) else { continue }
                model.play(.place(cell))
                await pause(0.3)
            }
        }
        let isFailed = await wait(20) { app.overlay == .fail }
        check("fail panel opens by itself", isFailed)
        await pause(1.5)
        await shoot("49_fail_real")

        for target in [PlayTarget.daily(seed: DayClock.seed(for: Date())), .quick(QuickRun(size: isShort ? 7 : 10, difficulty: .hard, seed: 7))] {
            board = nil
            let start = Date()
            app.reset(to: .home)
            app.go(.play(target))
            let isReady = await wait(60) { board != nil }
            check("generated board opens (\(String(format: "%.1f", Date().timeIntervalSince(start))) s)", isReady)
            await pause(1.5)
            if case .daily = target { await shoot("47_daily_board") } else { await shoot("48_quick_board_hard") }
        }
    }

    // MARK: Helpers

    /// The state of the pictures in 06_SCREENS: 36 levels done, 1,240 Coins, a 4 day streak, some neighbors and decor.
    private static func fillSave(_ app: AppModel) {
        app.finishTutorial()
        app.services.save.update { data in
            data.highestLevelFinished = 36
            for level in 1...36 { data.stars[level] = level % 5 == 0 ? 2 : 3 }
            data.coins = 1_240
        }
        app.updateProgress { progress in
            progress.seeds = 720
            progress.decor = [.gnome, .lantern, .birdbath, .swing]
            // No twist card over the boards; the card has its own picture.
            progress.seenIntros = ["confine", "sleeper", "pond", "fog", "hose", "twins"]
        }
        for day in (1...4).reversed() {
            _ = app.services.economy.recordDailyWin(now: Date().addingTimeInterval(-86_400 * Double(day)))
        }
    }

    static func open(_ app: AppModel, _ route: AppRoute, _ name: String) async {
        app.go(route)
        await pause(1.5)
        await shoot(name)
    }

    static func overlay(_ app: AppModel, _ route: AppRoute, _ name: String) async {
        app.go(route)
        await pause(1.5)
        await shoot(name)
    }

    private static func play(_ app: AppModel, level: Int, moves: Int, _ name: String?) async {
        board = nil
        let start = Date()
        app.saveOpenBoard(nil)
        app.reset(to: .home)
        app.go(.play(.journey(level: level)))
        guard await wait(40, until: { board != nil }), let model = board?.model else {
            check("level \(level) opens", false)
            return
        }
        lines.append(String(format: "INFO level %d opened in %.1f s", level, Date().timeIntervalSince(start)))
        await pause(1.4)
        let order = SpikySolver.solve(model.level, model.tables).order
        for cell in order.filter({ model.state.cells[$0] != .hedgehog }).prefix(moves) {
            model.play(.place(cell))
            await pause(0.5)
        }
        guard let name = name else { return }
        await pause(2.2)
        await shoot(name)
    }

    static func freeze(_ game: RunningGame, after seconds: Double, _ name: String) async {
        await pause(seconds)
        game.scene.speed = 0
        await shoot(name)
        game.scene.speed = 1
    }

    /// Stands still until CI took the picture (it deletes the file), at most 180 s.
    static func shoot(_ name: String) async {
        let file = folder.appendingPathComponent("now.txt")
        try? lines.joined(separator: "\n").write(to: folder.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
        try? name.write(to: file, atomically: true, encoding: .utf8)
        _ = await wait(180) { !FileManager.default.fileExists(atPath: file.path) }
    }

    static func check(_ what: String, _ isGood: Bool) {
        lines.append("\(isGood ? "PASS" : "FAIL") \(what)")
    }

    static func wait(_ seconds: Double, until isDone: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isDone() { return true }
            await pause(0.1)
        }
        return isDone()
    }

    static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}
#endif
