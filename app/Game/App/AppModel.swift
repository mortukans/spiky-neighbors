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
    /// A screen on top of an open panel: the No-Ads Pass opened from the win panel. Closing it shows the same panel
    /// again, with everything that was already done on it (R01 B-003).
    @Published private(set) var cover: AppRoute?
    /// A reward ad is being fetched. SpikyRootView shows a short line, so the button does not look dead.
    @Published var isFetchingAd = false
    /// Today as "2026-12-22". Changes at midnight and when the app comes back on another day (R01 B-014).
    @Published private(set) var today = DayClock.key(for: Date())
    /// The board `level_started` was logged for, so a visit to the shop does not count as a new start (B-044).
    private var startedBoard: PlayTarget?
    /// n, k, mistakes, hints, sniffs and revives of the board just lost, for `level_failed` (B-044).
    var lostBoardDetails: [String: String] = [:]
    /// The banner space of the open board, so a purchase in the middle of a level moves nothing (R01 B-039).
    private var bannerSpace: (target: PlayTarget, height: CGFloat)?
    /// The session of the board that is open. Set when a `.play` route opens.
    @Published private(set) var session: PlaySession?
    /// Changes on every screen change, so the new screen starts with fresh @State even when its route is the same
    /// (Try again opens the same level again).
    @Published private(set) var screenID = UUID() {
        didSet { screenCount += 1 }
    }
    /// Counts the screen changes: the newest screen lies lowest while the old one fades out over it.
    private(set) var screenCount = 0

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
        SpikyFeedback.services = services
        services.allowsAppOpenAd = { [weak self] in self?.allowsAppOpenAd ?? true }
        // The daily reminder's words, before GameServices.start() reschedules it at launch (else the kit's English
        // default would be scheduled until Daily or Settings opens).
        services.notifications.title = text("remind.title")
        services.notifications.body = text("remind.body")
    }

    // MARK: Where am I

    var current: AppRoute {
        return stack.last ?? .home
    }

    var isWinOpen: Bool {
        if case .win? = overlay { return true }
        return false
    }

    /// The pass screen is open, on the stack or over the win panel.
    var isPassOpen: Bool {
        if case .noAdsPass? = cover { return true }
        if case .noAdsPass = current { return true }
        return false
    }

    /// Never an ad over the pass, Settings or the first steps.
    private var allowsAppOpenAd: Bool {
        if isPassOpen { return false }
        switch current {
        case .settings, .splash, .onboarding: return false
        default: return true
        }
    }

    func refreshDay() {
        let key = DayClock.key(for: Date())
        guard key != today else { return }
        today = key
        // The pass Coins of the new day, also when Home stays open over midnight.
        Task { await services.dayChanged() }
    }

    /// The banner space a board opened with, or nil when it opens for the first time.
    func keptBannerSpace(for target: PlayTarget) -> CGFloat? {
        guard let kept = bannerSpace, kept.target.isSameBoard(as: target) else { return nil }
        return kept.height
    }

    func keepBannerSpace(_ height: CGFloat, for target: PlayTarget) {
        guard keptBannerSpace(for: target) == nil else { return }
        bannerSpace = (target, height)
    }

    /// True once for every start of a board: not again after the shop, but again after Start again or a win.
    func isNewStart(of target: PlayTarget) -> Bool {
        if let started = startedBoard, started.isSameBoard(as: target) { return false }
        startedBoard = target
        return true
    }

    /// The neighbor on the front page. A pass skin goes back to its box when the pass ends (R01 B-017).
    var frontNeighbor: Neighbor {
        let favourite = progress.favourite
        return favourite.seedsNeeded == nil && !services.store.isPass ? .bramble : favourite
    }

    /// Every journey level is finished.
    var isJourneyDone: Bool {
        return levels.count > 0 && services.save.data.highestLevelFinished >= levels.count
    }

    // MARK: Moving around

    /// Opens a screen on top of the current one, or shows an overlay.
    func go(_ route: AppRoute) {
        if route.isOverlay {
            overlay = route
            return
        }
        if case .noAdsPass = route, case .win? = overlay {
            cover = route
            return
        }
        cover = nil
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
            dropBoard(of: open)
            startedBoard = nil
        }
        cover = nil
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
        if cover != nil {
            cover = nil
            return
        }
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
        cover = nil
        overlay = nil
        bannerSpace = nil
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

    // MARK: Open boards (SpikyBoardView saves them after every move and restores one when the same board opens again)

    /// The board the player left last, for the "Continue" button on Home: a Quick Game run, today's Daily Garden or a
    /// journey level other than the one Play opens. Nil when there is none.
    var openBoardTarget: PlayTarget? {
        let saved = progress
        if let run = saved.nextRun { return .quick(run) }
        for board in saved.boards.reversed() {
            switch board.kind {
            case .journey:
                if board.number != nextLevel, board.number >= 1, board.number < nextLevel { return AppModel.target(of: board) }
            case .daily:
                if UInt32(clamping: board.number) == DayClock.seed(for: Date()), !services.economy.isDailyDone() {
                    return AppModel.target(of: board)
                }
            case .quick:
                return AppModel.target(of: board)
            }
        }
        return nil
    }

    /// The Quick Game run that can go on: a half-finished garden, or the next one after a won garden.
    var openQuickRun: QuickRun? {
        let saved = progress
        if let run = saved.nextRun { return run }
        guard let board = saved.boards.last(where: { $0.kind == .quick }),
              case .quick(let run)? = AppModel.target(of: board) else { return nil }
        return run
    }

    /// The saved state for the board of `target`, if the player left exactly that board.
    func savedBoard(for target: PlayTarget) -> SavedBoard? {
        return progress.boards.last { $0.belongs(to: target) }
    }

    /// Nil forgets every open board (a new player, the test tours). See `dropBoard(of:)` for one board.
    func saveOpenBoard(_ board: SavedBoard?) {
        guard progress.openBoard != board else { return }
        updateProgress { $0.openBoard = board }
    }

    /// The board was won, lost or started again.
    func dropBoard(of target: PlayTarget) {
        guard savedBoard(for: target) != nil else { return }
        updateProgress { progress in progress.boards.removeAll { $0.belongs(to: target) } }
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
            run.keepGoingUsed = saved.keepGoingUsed ?? 0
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
        case .daily(let seed):
            // The day of the garden, not of the clock: it may be after midnight by now (R01 B-004).
            let day = DayClock.key(seed: seed)
            let wasDone = services.economy.isDailyDone(key: day)
            isFirstWin = !wasDone
            services.economy.recordDailyWin(key: day)
            coins = wasDone ? 0 : rules.dailyCoins
            services.notifications.reschedule()
        case .quick(let run):
            coins = SpikyRewards.quickCoins(garden: run.garden, rules: rules)
            // The run is safe from here on: best result now, and where it goes on (R01 B-005).
            let best = services.save.data.bestScores[QuickRunRules.bestScoreKey] ?? 0
            let next = run.nextGarden(heartsLeft: heartsLeft, revivesThisGarden: session?.revives ?? 0, rules: rules)
            updateProgress { progress in
                if run.garden == 1 { progress.quickBestBefore = best }
                progress.nextRun = next
            }
            services.economy.keepBest(mode: QuickRunRules.bestScoreKey, score: run.garden)
        }
        services.economy.addCoins(coins, source: "win")
        for neighbor in GardenCatalog.arrivals(from: progress.seeds, to: progress.seeds + seeds) {
            services.analytics.log(.custom(name: "neighbor_unlock", params: ["id": neighbor.rawValue]))
        }
        updateProgress { progress in
            progress.seeds += seeds
            progress.boards.removeAll { $0.belongs(to: target) }
            // A pass skin tried out for one level ("Try for one level" on the neighbor card) leaves after this win.
            progress.tryOut = nil
        }
        startedBoard = nil
        // On disk at once: closing the app during the celebration must not lose the win (R01 B-002).
        services.save.flush()
        var result = WinResult(target: target, stars: stars, coins: coins, seeds: seeds, heartsLeft: heartsLeft)
        result.isFirstWin = isFirstWin
        return result
    }

    // MARK: Ends of a board (MONETIZATION.md section 1)

    /// After the 2.3 s celebration: the interstitial, if the rules allow it. The win is already paid (`recordWin`).
    /// Returns true when an ad was seen. Quick Game gardens never show one.
    func showAdAfterWin(_ target: PlayTarget) async -> Bool {
        if case .quick = target {
            services.director.noteLevelWon()
            return false
        }
        return await services.director.levelEnded(.levelWon, level: journeyLevel(target))
    }

    /// When the player leaves the win panel: the consent questions, if they are due (R01-05). They come after the
    /// result, not between the last hedgehog and the stars.
    func askConsentAfterWin(_ target: PlayTarget) async {
        if case .quick = target { return }
        await services.askConsentIfDue(currentLevel: journeyLevel(target))
    }

    /// The player gave up a lost board (Try again or Home on the fail panel, or the end of a Quick Game run).
    /// Saves a Quick Game run first, so it counts for the ad rules (R01 B-040). Then the interstitial if the rules
    /// allow it, then consent if due. Navigate after it returns.
    func finishFail(_ target: PlayTarget) async {
        if case .quick(let run) = target {
            let gardens = RunSummary(endOf: run, rules: rules).gardens
            services.economy.recordEndlessRun(mode: QuickRunRules.bestScoreKey, score: gardens)
            services.analytics.log(.custom(name: "quick_over", params: ["gardens": String(gardens)]))
        }
        let session = self.session
        services.analytics.log(.levelFailed(
            mode: session?.mode.rawValue ?? "journey", level: target.level, seconds: session?.secondsPlayed ?? 0,
            details: lostBoardDetails))
        let trigger: AdTrigger
        if case .quick = target {
            trigger = .endlessGameOver
        } else {
            // MONETIZATION 2: after a fail only when the player did not take the extra heart (R01-23).
            trigger = (session?.revives ?? 0) > 0 ? .levelRevived : .levelFailed
        }
        await services.director.levelEnded(trigger, level: journeyLevel(target))
        await services.askConsentIfDue(currentLevel: nil)
    }

    private func journeyLevel(_ target: PlayTarget) -> Int? {
        if case .journey(let level) = target { return level }
        return nil
    }
}
