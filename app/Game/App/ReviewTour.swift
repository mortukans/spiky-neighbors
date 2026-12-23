#if DEBUG
import Foundation

/// Debug builds only: `-preview -tour -reviewset <name>`. The pictures of the review hand-off, taken the same way as
/// ScreenTour does it. Everything on them is the real app; panels at the end of a level come from the real flow.
@MainActor
enum ReviewTour {
    static func run(_ name: String, _ app: AppModel) async {
        switch name {
        case "main": await main(app)
        case "levels": await levels(app)
        case "states": await states(app)
        case "key": await key(app)
        case "bigtext": await bigText(app)
        default: break
        }
    }

    // MARK: The pictures of 06_SCREENS, same names and same states

    private static func main(_ app: AppModel) async {
        await ScreenTour.shoot("01_splash")
        await tutorial(app)
        fill(app)
        app.reset(to: .home)
        await ScreenTour.pause(1.6)
        await ScreenTour.shoot("05_home")
        await ScreenTour.open(app, .gardenPath(chapter: 1), "06_garden_path")
        await board(app, 12, left: 3, "07_play_first_beds")
        await board(app, 44, left: 2, "08_play_sleeper")
        await board(app, 67, left: 3, "09_play_ponds")
        await board(app, 130, left: 6, "10_play_fog")
        await board(app, 220, left: 11, "11_play_two_by_two")
        await board(app, 268, left: 5, "12_play_hose")
        await hint(app)
        await twist(app, 151, "14_twist_card")
        await board(app, 37, left: 3, nil)
        await ScreenTour.overlay(app, .pause, "15_paused")
        app.services.save.update { $0.coins = 1_215 }
        await win(app, 12, mistakes: 0, "16_win", first: true)
        app.services.save.update { $0.coins = 1_240 }
        await fail(app, 37, left: 3, "17_fail")
        await board(app, 37, left: 3, nil)
        await ScreenTour.overlay(app, .outOfHints(.hint), "18_out_of_hints")
        await board(app, 37, left: 99, nil)
        await ScreenTour.overlay(app, .howToPlay, "19_how_to_play")
        await meta(app)
    }

    private static func tutorial(_ app: AppModel) async {
        app.reset(to: .onboarding)
        let names = ["02_onboarding_1_one_each", "03_onboarding_2_no_touching", "04_onboarding_3_rows_and_columns"]
        for (index, name) in names.enumerated() {
            await ScreenTour.pause(0.8)
            ScreenTour.onboarding?.jump(to: index + 1)
            await ScreenTour.pause(1.2)
            await ScreenTour.shoot(name)
        }
    }

    private static func meta(_ app: AppModel) async {
        app.services.save.update { $0.coins = 1_240 }
        app.updateProgress { $0.seeds = 720 }
        app.reset(to: .home)
        await ScreenTour.open(app, .daily, "20_daily_garden")
        await ScreenTour.open(app, .quickGame, "21_quick_game")
        await ScreenTour.open(app, .runOver(RunSummary(gardens: 4)), "22_run_over")
        await ScreenTour.open(app, .myGarden(.neighbors), "23_my_garden_neighbors")
        await ScreenTour.open(app, .myGarden(.decor), "24_my_garden_decor")
        await ScreenTour.open(app, .neighborCard(.buzz), "25_neighbor_card")
        await ScreenTour.open(app, .shop, "26_shop")
        await ScreenTour.open(app, .noAdsPass(from: "review"), "27_no_ads_pass")
        await ScreenTour.open(app, .settings, "28_settings")
        app.reset(to: .home)
        await ScreenTour.overlay(app, .dailyGift, "29_daily_gift")
        app.dismissOverlay()
    }

    // MARK: Levels

    private static func levels(_ app: AppModel) async {
        fill(app)
        for level in [1, 6, 10, 16, 51, 60, 101, 140, 151, 201, 240, 251, 290, 300] {
            let name = String(format: "level-%03d", level)
            if let intro = app.record(level: level)?.intro, intro != "home" {
                await twist(app, level, name + "-card")
                app.dismissOverlay()
                await ScreenTour.pause(1.2)
                await ScreenTour.shoot(name)
            } else {
                await board(app, level, left: 99, name)
            }
        }
    }

    // MARK: Small and large phones, and large text

    private static func key(_ app: AppModel) async {
        await ScreenTour.shoot("01_splash")
        await tutorial(app)
        fill(app)
        app.reset(to: .home)
        await ScreenTour.pause(1.6)
        await ScreenTour.shoot("05_home")
        await ScreenTour.open(app, .gardenPath(chapter: 1), "06_garden_path")
        await board(app, 12, left: 3, "07_play_first_beds")
        for level in [1, 140, 151, 300] {
            await board(app, level, left: 99, String(format: "level-%03d", level))
        }
        await hint(app)
        await twist(app, 151, "14_twist_card")
        await board(app, 37, left: 3, nil)
        await ScreenTour.overlay(app, .pause, "15_paused")
        await win(app, 12, mistakes: 0, "16_win", first: true)
        await fail(app, 37, left: 3, "17_fail")
        await board(app, 37, left: 3, nil)
        await ScreenTour.overlay(app, .outOfHints(.hint), "18_out_of_hints")
        await meta(app)
        await win(app, 50, mistakes: 0, "state-win-chapter-done", first: true)
        await wideWord(app)
        app.services.save.update { $0.highestLevelFinished = 299 }
        await win(app, 300, mistakes: 0, "state-win-last-level", first: true)
        app.goHome()
        await ScreenTour.pause(1.4)
        await ScreenTour.shoot("state-home-everything-finished")
        app.services.save.update { $0.highestLevelFinished = 36 }
        app.reset(to: .home)
        app.go(.play(.quick(QuickRun(size: 5, difficulty: .easy, seed: 3))))
        _ = await ready()
        app.goHome()
        await ScreenTour.pause(1.2)
        await ScreenTour.shoot("state-home-continue")
    }

    /// The longest word at the left edge of a 10 x 10 board (R01 B-053).
    private static func wideWord(_ app: AppModel) async {
        await board(app, 240, left: 99, nil)
        guard let game = ScreenTour.board else { return }
        game.scene.showWord(app.text("combo.5"), at: 40, step: 5)
        await ScreenTour.freeze(game, after: 0.4, "state-word-at-the-edge")
        await ScreenTour.pause(1.2)
    }

    private static func bigText(_ app: AppModel) async {
        fill(app)
        app.reset(to: .home)
        await ScreenTour.pause(1.6)
        await ScreenTour.shoot("bigtext-05_home")
        await board(app, 37, left: 3, "bigtext-play")
        await ScreenTour.overlay(app, .pause, "bigtext-15_paused")
        await hint(app, "bigtext-13_hint")
        await fail(app, 37, left: 3, "bigtext-17_fail")
        app.reset(to: .home)
        await ScreenTour.open(app, .daily, "bigtext-20_daily_garden")
        await ScreenTour.open(app, .quickGame, "bigtext-21_quick_game")
        await ScreenTour.open(app, .myGarden(.neighbors), "bigtext-23_my_garden_neighbors")
        await ScreenTour.open(app, .shop, "bigtext-26_shop")
        await ScreenTour.open(app, .noAdsPass(from: "review"), "bigtext-27_no_ads_pass")
        await ScreenTour.open(app, .settings, "bigtext-28_settings")
    }

    // MARK: Popups, empty states and moments

    private static func states(_ app: AppModel) async {
        // A new player: nothing earned yet.
        app.finishTutorial()
        app.reset(to: .home)
        await ScreenTour.pause(1.6)
        await ScreenTour.shoot("state-home-new-player")
        await ScreenTour.open(app, .myGarden(.neighbors), "state-garden-new-player")
        await ScreenTour.open(app, .myGarden(.decor), "state-decor-new-player")
        await ScreenTour.open(app, .daily, "state-daily-new-player")
        await ScreenTour.open(app, .quickGame, "state-quick-no-best-run")
        await ScreenTour.open(app, .gardenPath(chapter: 2), "state-path-locked-chapter")
        await wrong(app, 2, "state-practice-wrong-spot")

        fill(app)
        await wrong(app, 38, "state-wrong-spot")
        await moments(app)
        await panels(app)
    }

    private static func moments(_ app: AppModel) async {
        await board(app, 38, left: 99, nil)
        if let model = ScreenTour.board?.model {
            for _ in 0..<2 { await placeWrong(model); await ScreenTour.pause(2.6) }
            await ScreenTour.shoot("state-last-heart")
        }
        await wideWord(app)
        await board(app, 45, left: 2, nil)
        if let game = ScreenTour.board, let cell = nextCell(game.model) {
            game.model.play(.place(cell))
            await ScreenTour.freeze(game, after: 0.5, "state-combo-word")
            await ScreenTour.pause(1.2)
        }
        await board(app, 101, left: 99, nil)
        if let game = ScreenTour.board, let cell = nextCell(game.model) {
            await ScreenTour.shoot("state-fog-before")
            game.model.play(.place(cell))
            await ScreenTour.freeze(game, after: 0.5, "state-fog-lifting")
            await ScreenTour.pause(1.2)
            await ScreenTour.shoot("state-fog-after")
        }
        // A pebble on a right spot: the free hint.
        await board(app, 38, left: 4, nil)
        if let game = ScreenTour.board, let cell = nextCell(game.model) {
            game.model.play(.mark(cell))
            await ScreenTour.pause(0.6)
            if let hint = game.model.findHint() {
                game.model.open(hint)
                game.scene.showHint(hint)
                await ScreenTour.pause(1.2)
                await ScreenTour.shoot("state-hint-wrong-pebble")
            }
        }
        app.updateProgress { $0.strongLines = true }
        await board(app, 44, left: 2, "state-stronger-bed-lines")
        app.updateProgress { $0.strongLines = false; $0.autoPebbles = false }
        await board(app, 44, left: 2, "state-auto-pebbles-off")
        app.updateProgress { $0.autoPebbles = true }
        ScreenTour.board = nil
        app.saveOpenBoard(nil)
        app.reset(to: .home)
        app.go(.play(.quick(QuickRun(size: 10, difficulty: .hard, seed: 11))))
        await ScreenTour.pause(0.6)
        await ScreenTour.shoot("state-digging-new-beds")
        _ = await ScreenTour.wait(90) { ScreenTour.board != nil }
        await ScreenTour.pause(1.5)
        await ScreenTour.shoot("state-quick-board-10x10-hard")
        app.goHome()
        await ScreenTour.pause(1.2)
        await ScreenTour.shoot("state-home-continue")
    }

    private static func panels(_ app: AppModel) async {
        await win(app, 38, mistakes: 2, "state-win-one-star", first: false)
        await win(app, 50, mistakes: 0, "state-win-chapter-done", first: true)
        app.updateProgress { $0.seeds = 835 }
        await win(app, 41, mistakes: 1, "state-win-neighbor-moves-in", first: false)
        app.services.save.update { $0.highestLevelFinished = 299 }
        await win(app, 300, mistakes: 0, "state-win-last-level", first: true)
        await ScreenTour.pause(0.5)
        app.goHome()
        await ScreenTour.pause(1.4)
        await ScreenTour.shoot("state-home-everything-finished")
        app.services.save.update { $0.highestLevelFinished = 36 }

        ScreenTour.board = nil
        app.go(.play(.quick(QuickRun(size: 5, difficulty: .easy, seed: 3))))
        if await ready(), let model = ScreenTour.board?.model {
            await solve(model, left: 0)
            _ = await ScreenTour.wait(20) { if case .win? = app.overlay { return true } else { return false } }
            await ScreenTour.pause(2.6)
            await ScreenTour.shoot("state-win-quick-game")
        }
        ScreenTour.board = nil
        app.reset(to: .home)
        app.go(.play(.quick(QuickRun(size: 5, difficulty: .easy, garden: 2, hearts: 1, seed: 3))))
        if await ready(), let model = ScreenTour.board?.model {
            await placeWrong(model)
            _ = await ScreenTour.wait(20) { app.overlay == .fail }
            await ScreenTour.pause(1.5)
            await ScreenTour.shoot("state-fail-quick-game")
        }
        ScreenTour.board = nil
        app.reset(to: .home)
        app.go(.daily)
        app.go(.play(.daily(seed: DayClock.seed(for: Date()))))
        if await ready(), let model = ScreenTour.board?.model {
            await ScreenTour.shoot("state-daily-board")
            await solve(model, left: 0)
            _ = await ScreenTour.wait(20) { if case .win? = app.overlay { return true } else { return false } }
            await ScreenTour.pause(2.6)
            await ScreenTour.shoot("state-win-daily")
        }
        app.reset(to: .home)
        await ScreenTour.open(app, .daily, "state-daily-done")

        app.reset(to: .home)
        await ScreenTour.overlay(app, .outOfHints(.sniff), "state-out-of-sniffs")
        app.dismissOverlay()
        await ScreenTour.open(app, .runOver(RunSummary(gardens: 9, isBest: true)), "state-run-over-new-best")
        await ScreenTour.open(app, .runOver(RunSummary(gardens: 0)), "state-run-over-no-garden")
        await ScreenTour.open(app, .neighborCard(.cosmo), "state-neighbor-locked")
        await ScreenTour.open(app, .neighborCard(.quillam), "state-neighbor-pass-skin")
        await ScreenTour.open(app, .neighborCard(.bramble), "state-neighbor-on-front-page")
        app.updateProgress { $0.seeds = 2_500; $0.decor = Decor.allCases }
        await ScreenTour.open(app, .myGarden(.neighbors), "state-garden-everybody")
        await ScreenTour.open(app, .myGarden(.decor), "state-garden-all-decor")
        await ScreenTour.open(app, .gardenPath(chapter: 6), "state-path-chapter-6-locked")
    }

    // MARK: Helpers

    /// 36 levels done with 96 stars, 1,240 Coins, 4 day streak, best 9, best run 6, 720 seeds: the reference's player.
    private static func fill(_ app: AppModel) {
        app.finishTutorial()
        app.services.save.update { data in
            data.highestLevelFinished = 36
            data.stars = [:]
            for level in 1...36 { data.stars[level] = level % 3 == 1 ? 2 : 3 }
            data.coins = 1_240
            data.bestScores[QuickRunRules.bestScoreKey] = 6
        }
        app.updateProgress { progress in
            progress.seeds = 720
            progress.decor = [.gnome, .lantern, .birdbath, .swing]
            progress.seenIntros = ["confine", "sleeper", "pond", "fog", "hose", "twins"]
            progress.bestStreak = 9
        }
        for day in [21, 20, 19, 17, 16, 14, 13, 12, 10, 9, 8, 4, 3, 2, 1] {
            _ = app.services.economy.recordDailyWin(now: Date().addingTimeInterval(-86_400 * Double(day)))
        }
    }

    private static func ready() async -> Bool {
        let isReady = await ScreenTour.wait(90) { ScreenTour.board != nil }
        await ScreenTour.pause(1.5)
        return isReady
    }

    private static func nextCell(_ model: BoardModel) -> Int? {
        return SpikySolver.solve(model.level, model.tables).order.first { model.state.cells[$0] != .hedgehog }
    }

    private static func solve(_ model: BoardModel, left: Int) async {
        let order = SpikySolver.solve(model.level, model.tables).order.filter { model.state.cells[$0] != .hedgehog }
        for cell in order where model.hedgehogsLeft > left {
            model.play(.place(cell))
            await ScreenTour.pause(0.5)
        }
    }

    private static func placeWrong(_ model: BoardModel) async {
        if let cell = model.level.beds.indices.first(where: {
            model.level.beds[$0] >= 0 && model.state.cells[$0] == .empty && !model.blocked[$0] && !model.level.solution.contains($0)
        }) {
            model.play(.place(cell))
        }
    }

    /// Opens a journey level and moves hedgehogs in, in logical order, until `left` still need a home.
    private static func board(_ app: AppModel, _ level: Int, left: Int, _ name: String?) async {
        ScreenTour.board = nil
        app.saveOpenBoard(nil)
        app.reset(to: .home)
        app.go(.play(.journey(level: level)))
        guard await ready(), let model = ScreenTour.board?.model else {
            ScreenTour.check("level \(level) opens", false)
            return
        }
        await solve(model, left: left)
        guard let name = name else { return }
        await ScreenTour.pause(2.4)
        await ScreenTour.shoot(name)
    }

    private static func wrong(_ app: AppModel, _ level: Int, _ name: String) async {
        await board(app, level, left: 99, nil)
        guard let game = ScreenTour.board else { return }
        await placeWrong(game.model)
        await ScreenTour.freeze(game, after: 0.45, name)
        await ScreenTour.freeze(game, after: 0.5, name + "-rolls-away")
        await ScreenTour.pause(1.6)
        await ScreenTour.shoot(name + "-after")
    }

    private static func hint(_ app: AppModel, _ name: String = "13_hint") async {
        await board(app, 88, left: 3, nil)
        await ScreenTour.pause(1)
        if let game = ScreenTour.board, let hint = game.model.findHint() {
            game.model.open(hint)
            game.scene.showHint(hint)
        }
        await ScreenTour.pause(1.4)
        await ScreenTour.shoot(name)
    }

    /// The card opens by itself, as for a player who meets the twist for the first time.
    private static func twist(_ app: AppModel, _ level: Int, _ name: String) async {
        app.updateProgress { $0.seenIntros = [] }
        await board(app, level, left: 99, nil)
        let isShown = await ScreenTour.wait(12) { if case .twist? = app.overlay { return true } else { return false } }
        ScreenTour.check("level \(level) shows its card", isShown)
        await ScreenTour.pause(1.6)
        await ScreenTour.shoot(name)
        app.updateProgress { $0.seenIntros = ["confine", "sleeper", "pond", "fog", "hose", "twins"] }
    }

    private static func win(_ app: AppModel, _ level: Int, mistakes: Int, _ name: String, first: Bool) async {
        if first { app.services.save.update { $0.stars[level] = nil } }
        await board(app, level, left: 99, nil)
        guard let model = ScreenTour.board?.model else { return }
        for _ in 0..<mistakes { await placeWrong(model); await ScreenTour.pause(1.6) }
        await solve(model, left: 0)
        let isShown = await ScreenTour.wait(20) { if case .win? = app.overlay { return true } else { return false } }
        ScreenTour.check("level \(level) shows the win panel", isShown)
        await ScreenTour.pause(2.8)
        await ScreenTour.shoot(name)
    }

    private static func fail(_ app: AppModel, _ level: Int, left: Int, _ name: String) async {
        await board(app, level, left: left, nil)
        guard let model = ScreenTour.board?.model else { return }
        for _ in 0..<3 { await placeWrong(model); await ScreenTour.pause(1.6) }
        let isShown = await ScreenTour.wait(20) { app.overlay == .fail }
        ScreenTour.check("level \(level) shows the fail panel", isShown)
        await ScreenTour.pause(1.6)
        await ScreenTour.shoot(name)
    }
}
#endif
