import Combine
import Foundation

/// The one shared state of the app: services, levels, the player's progress and where the player is.
/// Every screen reads it with `@EnvironmentObject private var app: AppModel`. See Game/Screens/README.md.
@MainActor
final class AppModel: ObservableObject {
    let services: GameServices
    let levels: LevelStore<LevelRecord>
    let text = GameText.shared

    /// Screens, bottom to top. Never empty; the last one is on screen.
    @Published private(set) var stack: [AppRoute]
    /// Drawn over the top screen. Only one at a time.
    @Published private(set) var overlay: AppRoute?
    /// The session of the board that is open. Set when a `.play` route opens.
    @Published private(set) var session: PlaySession?
    /// Changes on every screen change, so the new screen starts with fresh @State even when its route is the same
    /// (Try again opens the same level again).
    @Published private(set) var screenID = UUID()

    private var watchers: Set<AnyCancellable> = []

    init(services: GameServices, levels: LevelStore<LevelRecord>, start: AppRoute = .splash) {
        self.services = services
        self.levels = levels
        self.stack = [start]
        if case .play(let target) = start {
            session = AppModel.makeSession(target, revives: savedBoard(for: target)?.revives ?? 0)
        }
        // Progress lives in the save file: pass its changes on to the screens that show it.
        services.save.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &watchers)
        giveStartHelpers()
        // The daily reminder's words, before GameServices.start() reschedules it at launch (else the kit's English
        // default would be scheduled until Daily or Settings opens).
        services.notifications.title = text("remind.title")
        services.notifications.body = text("remind.body")
    }

    // MARK: Where am I

    var current: AppRoute {
        return stack.last ?? .home
    }

    // MARK: Moving around

    /// Opens a screen on top of the current one, or shows an overlay.
    func go(_ route: AppRoute) {
        if route.isOverlay {
            overlay = route
            return
        }
        overlay = nil
        prepare(route)
        stack.append(route)
        screenID = UUID()
    }

    /// Swaps the top screen, for Next, Try again and the next Quick Game garden. Back then skips the old one.
    func replace(with route: AppRoute) {
        guard !route.isOverlay else { return go(route) }
        if case .play(let again) = route, case .play(let open) = current, again.isSameBoard(as: open) {
            // Start again / Try again: the same board starts fresh instead of resuming.
            saveOpenBoard(nil)
        }
        overlay = nil
        prepare(route)
        if stack.isEmpty {
            stack = [route]
        } else {
            stack[stack.count - 1] = route
        }
        screenID = UUID()
    }

    /// Closes the overlay if one is open, otherwise the top screen. Home is never closed.
    func back() {
        if overlay != nil {
            overlay = nil
            return
        }
        guard stack.count > 1 else { return }
        stack.removeLast()
        if case .play(let target) = current {
            prepare(.play(target))
        } else {
            session = nil
        }
        screenID = UUID()
    }

    /// Everything closes and Home stays.
    func goHome() {
        reset(to: .home)
    }

    /// Starts a new stack, for example splash to home or onboarding to level 1.
    func reset(to route: AppRoute) {
        overlay = nil
        prepare(route)
        stack = [route.isOverlay ? .home : route]
        screenID = UUID()
    }

    func dismissOverlay() {
        overlay = nil
    }

    private func prepare(_ route: AppRoute) {
        if case .play(let target) = route {
            session = AppModel.makeSession(target, revives: savedBoard(for: target)?.revives ?? 0)
        } else {
            session = nil
        }
    }

    private static func makeSession(_ target: PlayTarget, revives: Int) -> PlaySession {
        switch target {
        case .journey(let level):
            return PlaySession(mode: .journey, level: level, seed: UInt32(clamping: level), revives: revives)
        case .daily(let seed):
            return PlaySession(mode: .daily, level: 0, seed: seed, revives: revives)
        case .quick(let run):
            return PlaySession(mode: .endless, level: run.garden, seed: run.gardenSeed, revives: revives)
        }
    }

    // MARK: Progress

    /// The game's own save data (seeds, sniffs, decor, switches, the open board).
    var progress: SpikyProgress {
        return services.save.value(SpikyProgress.self, key: SpikyProgress.key) ?? SpikyProgress()
    }

    func updateProgress(_ change: (inout SpikyProgress) -> Void) {
        var copy = progress
        change(&copy)
        services.save.setValue(copy, key: SpikyProgress.key)
    }

    var rules: SpikyRules {
        return services.config.values.spiky
    }

    var tutorialDone: Bool {
        return services.save.data.tutorialDone
    }

    func finishTutorial() {
        services.save.update { $0.tutorialDone = true }
    }

    /// The level the Play button opens.
    var nextLevel: Int {
        return min(max(1, levels.count), services.save.data.highestLevelFinished + 1)
    }

    func record(level: Int) -> LevelRecord? {
        return levels.level(number: level)
    }

    func stars(level: Int) -> Int {
        return services.save.data.stars[level] ?? 0
    }

    /// 3 hints (Economy's inventory) and 2 sniffs (SpikyProgress) for a new player. Runs once per save file.
    private func giveStartHelpers() {
        guard services.save.value(SpikyProgress.self, key: SpikyProgress.key) == nil else { return }
        var start = SpikyProgress()
        start.sniffs = rules.startSniffs
        services.save.setValue(start, key: SpikyProgress.key)
        services.economy.addBooster(Economy.hintKey, count: rules.startHints)
    }

    // MARK: Open board (SpikyBoardView saves it after every move and restores it when the same board opens again)

    /// Where the saved open board belongs, for a "Continue" button on Home. Nil when no board was left open.
    var openBoardTarget: PlayTarget? {
        guard let saved = progress.openBoard else { return nil }
        return AppModel.target(of: saved)
    }

    /// Opens the board the player left, with the same pebbles, hearts and hedgehogs. False when there is none.
    /// Opening `.play` with the same target does the same; this only finds the target.
    @discardableResult
    func resumeOpenBoard() -> Bool {
        guard let target = openBoardTarget else { return false }
        go(.play(target))
        return true
    }

    /// The saved state for the board of `target`, if the player left exactly that board.
    func savedBoard(for target: PlayTarget) -> SavedBoard? {
        guard let saved = progress.openBoard, saved.belongs(to: target) else { return nil }
        return saved
    }

    /// Nil when the board was won or lost.
    func saveOpenBoard(_ board: SavedBoard?) {
        guard progress.openBoard != board else { return }
        updateProgress { $0.openBoard = board }
    }

    static func target(of saved: SavedBoard) -> PlayTarget? {
        switch saved.kind {
        case .journey:
            return .journey(level: saved.number)
        case .daily:
            return .daily(seed: UInt32(truncatingIfNeeded: saved.number))
        case .quick:
            var run = QuickRun()
            run.size = saved.board.n
            run.difficulty = saved.difficulty ?? .medium
            run.twoPerRow = saved.board.k == 2
            run.garden = saved.garden
            run.hearts = saved.hearts
            run.seed = UInt32(truncatingIfNeeded: saved.number)
            return .quick(run)
        }
    }

    // MARK: Rewards

    /// Saves a won board and pays Coins and seeds with SpikyRewards (not Economy.recordJourneyWin, which pays its own
    /// amounts). Returns what the win panel shows.
    func recordWin(_ target: PlayTarget, level: SpikyLevel, stars: Int, heartsLeft: Int) -> WinResult {
        let seeds = SpikyRewards.seeds(level: level, stars: stars)
        var coins = 0
        var isFirstWin = true
        switch target {
        case .journey(let number):
            let oldStars = self.stars(level: number)
            isFirstWin = oldStars == 0
            let isHard = record(level: number)?.isHard ?? false
            coins = SpikyRewards.journeyCoins(stars: stars, isHard: isHard, oldStars: oldStars, rules: rules)
            services.save.update { data in
                data.stars[number] = max(stars, data.stars[number] ?? 0)
                data.highestLevelFinished = max(number, data.highestLevelFinished)
            }
        case .daily:
            let wasDone = services.economy.isDailyDone()
            isFirstWin = !wasDone
            services.economy.recordDailyWin()
            coins = wasDone ? 0 : rules.dailyCoins
            services.notifications.reschedule()
        case .quick(let run):
            coins = SpikyRewards.quickCoins(garden: run.garden, rules: rules)
        }
        services.economy.addCoins(coins, source: "win")
        updateProgress { progress in
            progress.seeds += seeds
            // A pass skin tried out for one level ("Try for one level" on the neighbor card) leaves after this win.
            progress.tryOut = nil
        }
        var result = WinResult(target: target, stars: stars, coins: coins, seeds: seeds, heartsLeft: heartsLeft)
        result.isFirstWin = isFirstWin
        return result
    }

    // MARK: Ends of a board (MONETIZATION.md section 1)

    /// After the 2.3 s celebration: pays the win, then the interstitial if the rules allow it, then consent if due.
    /// Returns the win panel's facts; show them with `go(.win(result))`. Quick Game gardens never show an ad.
    func finishWin(_ target: PlayTarget, level: SpikyLevel, stars: Int, heartsLeft: Int) async -> WinResult {
        var result = recordWin(target, level: level, stars: stars, heartsLeft: heartsLeft)
        if case .quick = target { return result }
        result.sawAd = await services.director.levelEnded(.levelWon, level: journeyLevel(target))
        await services.askConsentIfDue(currentLevel: journeyLevel(target))
        return result
    }

    /// The player gave up a lost board (Try again or Home on the fail panel, or the end of a Quick Game run).
    /// Shows the interstitial if the rules allow it, then consent if due. Navigate after it returns.
    func finishFail(_ target: PlayTarget) async {
        let session = self.session
        services.analytics.log(.levelFailed(
            mode: session?.mode.rawValue ?? "journey", level: target.level, seconds: session?.secondsPlayed ?? 0))
        let trigger: AdTrigger
        if case .quick = target { trigger = .endlessGameOver } else { trigger = .levelFailed }
        await services.director.levelEnded(trigger, level: journeyLevel(target))
        await services.askConsentIfDue(currentLevel: nil)
    }

    private func journeyLevel(_ target: PlayTarget) -> Int? {
        if case .journey(let level) = target { return level }
        return nil
    }
}
