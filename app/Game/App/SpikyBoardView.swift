import SpriteKit
import SwiftUI

/// The board part of the play screen (06_SCREENS/07 to 13): hearts, Bramble peeking over the rim, hedgehogs left,
/// the garden, the rule line, the tools and the live hint card.
/// PlayScreen (Game/Screens) puts the header above it, the banner below it, and AppModel shows the panels over it.
///
/// It loads or resumes the board, saves it after every move (`SpikyProgress.boards`), plays the sounds and
/// vibrations of GAME-DESIGN.md section 13 for the events of the engine, and reports the end to the PlaySession.
struct SpikyBoardView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var services: GameServices
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    @ObservedObject private var session: PlaySession
    private let isPaused: Bool
    private let levels: LevelStore<LevelRecord>
    private let quick: QuickRun?
    private let target: PlayTarget?
    private let metrics: PlayMetrics
    /// Called once the board is made, so the play screen can show the twist card and so on.
    private let onReady: ((BoardModel) -> Void)?
    /// True while Bramble speaks; the play screen fades the title under his bubble.
    private let onSpeech: ((Bool) -> Void)?

    @State private var game: RunningGame?
    @StateObject private var coach = BrambleCoach()

    /// - Parameters:
    ///   - quick: the Quick Game run for `.endless` sessions: size, difficulty, garden and hearts.
    ///   - target: what is played. Needed to save the open board and to resume it.
    init(
        session: PlaySession,
        isPaused: Bool,
        levels: LevelStore<LevelRecord>,
        quick: QuickRun? = nil,
        target: PlayTarget? = nil,
        metrics: PlayMetrics = PlayMetrics(screenHeight: 800),
        onReady: ((BoardModel) -> Void)? = nil,
        onSpeech: ((Bool) -> Void)? = nil
    ) {
        _session = ObservedObject(wrappedValue: session)
        self.isPaused = isPaused
        self.levels = levels
        self.quick = quick
        self.target = target
        self.metrics = metrics
        self.onReady = onReady
        self.onSpeech = onSpeech
    }

    private var isCalm: Bool {
        return reduceMotion || app.progress.lessMotion
    }

    var body: some View {
        Group {
            if let game = game {
                RunningGameView(
                    game: game,
                    coach: coach,
                    isPaused: isPaused,
                    metrics: metrics,
                    isCalm: isCalm,
                    askForHint: { askForHint(game) },
                    askForSniff: { askForSniff(game) },
                    saveBoard: { save(game.model) }
                )
            } else {
                digging
            }
        }
        .task { await load() }
        .onChange(of: session.revives) { _, _ in
            game?.model.revive()
        }
        .onChange(of: app.progress.autoPebbles) { _, isOn in
            guard let game = game else { return }
            game.model.setAutoPebbles(isOn)
            game.scene.autoPebblesChanged()
        }
        .onChange(of: app.progress.strongLines) { _, isOn in
            game?.scene.strongLines = isOn || differentiateWithoutColor
        }
        .onChange(of: coach.line) { _, line in
            onSpeech?(line != nil)
        }
        .onChange(of: isPaused) { _, paused in
            if paused { coach.stopIdle() } else { noteMove() }
        }
        .onDisappear { coach.stop() }
    }

    /// Shown while a daily or Quick Game garden is being made.
    private var digging: some View {
        VStack(spacing: 10) {
            Image("hog_fern_happy").resizable().scaledToFit().frame(width: 150)
                .phaseAnimator([false, true]) { view, up in
                    view.offset(y: up && !isCalm ? -8 : 0)
                } animation: { _ in .easeInOut(duration: 0.35) }
            OutlinedTitle(text: GameText.shared("quick.digging"), size: 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Start

    private func load() async {
        guard game == nil else { return }
        let progress = app.progress
        var saved = target.flatMap { app.savedBoard(for: $0) }
        var loaded: BoardLoader.Loaded?
        if let resume = saved {
            loaded = BoardLoader.resumed(resume, levels: levels)
            if loaded == nil { saved = nil }
        }
        if loaded == nil {
            switch session.mode {
            case .journey:
                loaded = BoardLoader.journey(session.level, store: levels)
            case .daily:
                loaded = await BoardLoader.daily(date: Date(), seed: session.seed)
            case .endless:
                // The Quick Game screen passes size, difficulty and garden number here. 7 x 7 medium is the default.
                let run = quick ?? QuickRun(seed: session.seed)
                loaded = await BoardLoader.quick(spec: run.spec, garden: run.garden, seed: run.gardenSeed)
            }
        }
        guard let board = loaded else {
            assertionFailure("no board for \(session.mode) \(session.level)")
            return
        }
        let model = BoardModel(
            level: board.level,
            plantSeed: board.plantSeed,
            cast: Neighbor.cast(seeds: progress.seeds, hasPass: store.isPass, tryOut: progress.tryOut, boardSeed: board.plantSeed),
            chapter: board.chapter,
            isPractice: board.record?.isPractice ?? false,
            hearts: quick?.hearts ?? 3,
            autoPebbles: progress.autoPebbles,
            resumeFrom: saved?.state,
            // An open hint is counted again when it opens again.
            hintsUsed: max(0, (saved?.hintsUsed ?? 0) - (saved?.hasOpenHint == true ? 1 : 0)),
            sniffsUsed: saved?.sniffsUsed ?? 0
        )
        let fontName = FontRegistry.postScriptName(file: "grandstander-900") ?? "AvenirNext-Heavy"
        let art = BoardArt(displayFontName: fontName)
        await art.preload(for: model)
        guard game == nil else { return }

        let scene = BoardScene(model: model, world: WorldColors(theme: theme, chapter: board.chapter), art: art)
        scene.isCalm = isCalm
        scene.strongLines = progress.strongLines || differentiateWithoutColor
        scene.displayFontName = fontName
        // Weak, because the model keeps this closure.
        model.onOutcome = { [weak model, weak scene] outcome in
            guard let model = model, let scene = scene else { return }
            react(to: outcome, model: model, scene: scene)
        }
        coach.restingFace = { [weak model] in
            guard let model = model, model.state.status != .won else { return "happy" }
            return model.state.hearts == 1 && !model.isPractice ? "worried" : "idle"
        }
        let running = RunningGame(model: model, scene: scene)
        game = running
        #if DEBUG
        ScreenTour.board = running
        #endif
        onReady?(model)
        // A paid hint that was open when the player left opens again (R01 B-012).
        let hint = saved?.hasOpenHint == true ? model.findHint() : nil
        if let hint = hint {
            model.open(hint)
            scene.showHint(hint)
        }
        // A new board is only saved with its first move, so a look at another level deletes nothing (R01 B-011).
        // A Quick Game garden is saved at once: it is the next step of a run.
        if saved != nil || session.mode == .endless { save(model) }
        services.audio.play(.leafRustle, volume: 0.8)
        coach.mood(coach.restingFace(), for: nil)
        noteMove()
        if hint == nil {
            greet(model, record: board.record)
        } else {
            coach.mood("think", for: nil)
        }
        runLaunchScript(running)
    }

    private func greet(_ model: BoardModel, record: LevelRecord?) {
        if model.isPractice, let record = record, record.id < 4 {
            after(0.5) { coach.say(GameText.shared("play.practice"), for: 3) }
        } else if record?.isHard == true {
            after(0.5) { coach.say(GameText.shared("say.hard"), for: 2.6) }
        }
    }

    private func noteMove() {
        coach.noteMove { GameText.shared("say.idle") }
    }

    // MARK: Save and resume

    /// After every move, so killing the app shows the same board. A lost board is cleared here. A won board is
    /// cleared by AppModel.recordWin together with the reward, so there is no moment without either (R01 B-002).
    private func save(_ model: BoardModel) {
        guard let target = target else { return }
        switch model.state.status {
        case .playing:
            var board = SavedBoard(target: target, level: model.level, state: model.state)
            if let hint = model.openHint, hint.kind != .fix { board.hasOpenHint = true }
            board.hintsUsed = model.hintsUsed
            board.sniffsUsed = model.sniffsUsed
            app.saveOpenBoard(board)
        case .lost:
            app.dropBoard(of: target)
        case .won:
            break
        }
    }

    // MARK: Sound, vibration, Bramble, result

    private func react(to outcome: BoardModel.Outcome, model: BoardModel, scene: BoardScene) {
        switch outcome {
        case .nothing:
            break
        case .petted:
            services.audio.play(.snuffle, volume: 0.7)
            services.haptics.tap()
        case .refused(let reason):
            // A blocked spot costs nothing: it wiggles and Bramble says why.
            services.audio.play(.markX, volume: 0.4)
            let words = why(reason, model: model)
            coach.say(words)
            announce(words)
            coach.mood("smug")
            noteMove()
        case .undone:
            services.audio.play(.leafRustle, volume: 0.6)
            services.haptics.tap()
            save(model)
        case .moved(let events):
            session.reportMove()
            noteMove()
            events.forEach { react(to: $0, model: model, scene: scene) }
            save(model)
        }
    }

    private func react(to event: SpikyEvent, model: BoardModel, scene: BoardScene) {
        let text = GameText.shared
        switch event {
        case .mark, .unmark:
            services.audio.play(.markX, volume: 0.8)
            services.haptics.tap()
        case .place(let cell):
            after(isCalm ? 0 : 0.18) {
                services.audio.play(.place)
                services.haptics.thump()
            }
            coach.mood("happy")
            if model.combo > 1 {
                let step = min(5, model.combo - 1)
                scene.showWord(text("combo.\(step)"), at: cell, step: step)
                after(isCalm ? 0 : 0.18) { services.audio.play(.combo(step), volume: 0.8) }
            } else if model.state.status == .playing {
                coach.say(text("say.place"), for: 1.2)
            }
        case .ouch(_, let hearts):
            after(0.15) {
                services.audio.play(.ouch)
                services.haptics.mistake()
            }
            coach.mood("ouch", for: 1.2)
            coach.say(text("say.ouch"), for: 1.3)
            announce(text(hearts == 1 ? "play.a11y.ouch.one" : "play.a11y.ouch", ["n": String(hearts)]))
            services.analytics.log(.custom(name: "mistake", params: ["id": String(session.level), "hearts": String(hearts)]))
            if hearts == 1, !model.isPractice, model.state.status == .playing {
                after(1.5) {
                    // The board may be won or lost by now (R01 B-027).
                    guard model.state.status == .playing, model.state.hearts == 1 else { return }
                    coach.mood("worried", for: nil)
                    coach.say(text("say.last"), for: 2.6)
                }
            }
        case .bedDone(let bed) where model.state.status != .won:
            let name = text(model.plants[bed].nameKey)
            after(0.42) {
                services.audio.play(.bedDone, volume: 0.8)
                services.haptics.tap()
                if model.level.k == 2 || bed % 5 < 2 {
                    coach.say(text("say.bed", ["bed": name]), for: 1.4)
                }
            }
            announce(text("play.a11y.beddone", ["bed": name]))
        case .fogLifted:
            after(0.26) { services.audio.play(.leafRustle) }
        case .lost:
            coach.stopIdle()
            coach.mood("worried", for: nil)
            // At once: from now on nothing else may open. PlayScreen waits 1.5 s before the fail panel.
            session.reportFail(score: model.level.solution.count - model.hedgehogsLeft)
        case .won:
            let stars = SpikyEngine.stars(model.state)
            coach.stopIdle()
            coach.mood("happy", for: nil)
            coach.say(text("say.win"), for: 3)
            announce(text("play.a11y.won"))
            after(isCalm ? 0.2 : 0.52) {
                services.audio.play(.win)
                services.haptics.success()
            }
            // At once, so the win is saved before the celebration. PlayScreen waits the 2.3 s of GAME-DESIGN.md.
            session.reportWin(stars: stars, score: 1)
        case .revive:
            services.audio.play(.unlock, volume: 0.7)
            coach.mood("happy")
            coach.say(text("say.last"), for: 2)
            noteMove()
        case .bedDone, .refuse:
            break
        }
    }

    /// The "why.*" line for a blocked spot. Same order of checks as `why` in board.js.
    private func why(_ reason: SpikyEngine.RefusalReason, model: BoardModel) -> String {
        let text = GameText.shared
        switch reason {
        case .pond: return text("why.pond")
        case .touching: return text("why.touch")
        case .rowFull: return text("why.row")
        case .columnFull: return text("why.col")
        case .hoseTaken: return text("why.hose")
        case .bedFull(let bed):
            guard bed >= 0, bed < model.plants.count else { return text("why.touch") }
            return text("why.bed", ["bed": text(model.plants[bed].nameKey)])
        }
    }

    private func announce(_ words: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: words)
    }

    private func after(_ seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
            action()
        }
    }

    // MARK: Hint and sniff

    /// A wrong pebble is pointed out for free. Every other hint uses one; with none left the "Out of hints" panel
    /// asks first (watch an ad or pay Coins). Economy.useHint would pay with Coins on its own, so it is only called
    /// when a hint is there.
    private func askForHint(_ game: RunningGame) {
        guard game.model.isOpen, let hint = game.model.findHint() else { return }
        if hint.kind != .fix {
            let hasHint = economy.freeHintsLeft(isPass: store.isPass) > 0 || economy.count(of: Economy.hintKey) > 0
            guard hasHint, economy.useHint(level: session.level, isPass: store.isPass) != nil else {
                services.audio.play(.popup, volume: 0.8)
                app.go(.outOfHints(.hint))
                return
            }
        }
        services.audio.play(.hint)
        services.haptics.tap()
        coach.hush()
        coach.mood("think", for: nil)
        game.model.open(hint)
        game.scene.showHint(hint)
        save(game.model)
        announce(HintWriter(text: GameText.shared, plants: game.model.plants, fog: game.model.fogged).sentence(for: hint))
    }

    /// Bramble's nose runs over the board and moves the next hedgehog in, in logical order. Not a mistake.
    private func askForSniff(_ game: RunningGame) {
        guard game.model.isOpen else { return }
        guard app.progress.sniffs > 0 else {
            services.audio.play(.popup, volume: 0.8)
            app.go(.outOfHints(.sniff))
            return
        }
        guard let cell = game.model.findSniff() else { return }
        services.audio.play(.snuffle)
        services.haptics.tap()
        coach.mood("smug", for: 1.5)
        coach.say(GameText.shared("sniff.title"))
        announce(GameText.shared("play.a11y.sniffing"))
        game.model.beginSniff()
        game.scene.playSniff(to: cell) { [weak model = game.model] in
            guard let model = model, model.isSniffing else { return }
            // Paid when the hedgehog moves in: leaving while the nose still runs costs nothing (R01 B-025).
            app.updateProgress { $0.sniffs = max(0, $0.sniffs - 1) }
            services.analytics.log(.boosterUsed(name: "sniff", level: session.level))
            model.endSniff(at: cell)
        }
    }

    // MARK: QA

    /// With `-preview` only: `-autoplay <n>` moves the first n hedgehogs in, `-openhint` then opens a hint.
    /// For the CI screenshots of 06_SCREENS 07 to 13.
    private func runLaunchScript(_ game: RunningGame) {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-preview") else { return }
        var count = 0
        if let index = arguments.firstIndex(of: "-autoplay"), index + 1 < arguments.count {
            count = Int(arguments[index + 1]) ?? 0
        }
        let wantsHint = arguments.contains("-openhint")
        guard count > 0 || wantsHint else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            let model = game.model
            let order = SpikySolver.solve(model.level, model.tables).order
            for cell in order.filter({ model.state.cells[$0] != .hedgehog }).prefix(count) {
                model.play(.place(cell))
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
            if wantsHint {
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                askForHint(game)
            }
        }
        #endif
    }
}

/// Keeps the model and its scene together.
@MainActor
final class RunningGame: ObservableObject {
    let model: BoardModel
    let scene: BoardScene

    init(model: BoardModel, scene: BoardScene) {
        self.model = model
        self.scene = scene
    }
}

private struct CardHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct RunningGameView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var services: GameServices
    @Environment(\.theme) private var theme
    @ObservedObject private var model: BoardModel
    @ObservedObject private var coach: BrambleCoach

    private let game: RunningGame
    private let isPaused: Bool
    private let metrics: PlayMetrics
    private let isCalm: Bool
    private let askForHint: () -> Void
    private let askForSniff: () -> Void
    private let saveBoard: () -> Void

    @State private var cardHeight: CGFloat = 190

    init(
        game: RunningGame,
        coach: BrambleCoach,
        isPaused: Bool,
        metrics: PlayMetrics,
        isCalm: Bool,
        askForHint: @escaping () -> Void,
        askForSniff: @escaping () -> Void,
        saveBoard: @escaping () -> Void
    ) {
        _model = ObservedObject(wrappedValue: game.model)
        _coach = ObservedObject(wrappedValue: coach)
        self.game = game
        self.isPaused = isPaused
        self.metrics = metrics
        self.isCalm = isCalm
        self.askForHint = askForHint
        self.askForSniff = askForSniff
        self.saveBoard = saveBoard
    }

    private let text = GameText.shared

    var body: some View {
        GeometryReader { space in
            let side = max(150, min(space.size.width - 14, space.size.height - metrics.hud - metrics.belowBoard, 460))
            let below = space.size.height - (metrics.hud - 6 + side + 6)
            let scale = boardScale(side: side, below: below)
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    hud
                        .dynamicTypeSize(...DynamicTypeSize.large)
                        .frame(height: metrics.hud)
                        .opacity(app.isWinOpen ? 0 : 1)
                        .animation(.easeOut(duration: 0.2), value: app.isWinOpen)
                        .zIndex(2)
                    board(side: side)
                        .scaleEffect(scale, anchor: .top)
                        .padding(.top, -6)
                        .zIndex(1)
                    // Over the board's soft shadow, which made this strip look dirty (R01-09).
                    rulesLine
                        .dynamicTypeSize(...DynamicTypeSize.large)
                        .padding(.top, 2)
                        .padding(.horizontal, 10)
                        .zIndex(2)
                        .opacity(model.openHint == nil ? 1 : 0)
                    Spacer(minLength: 6)
                    tools
                        .dynamicTypeSize(...DynamicTypeSize.large)
                        .opacity(model.openHint == nil ? 1 : 0)
                        .allowsHitTesting(model.openHint == nil)
                    Spacer(minLength: metrics.isCompact ? 4 : 8)
                }
                .frame(width: space.size.width, height: space.size.height)

                if let hint = model.openHint {
                    hintCard(hint)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .background(GeometryReader { card in
                            Color.clear.preference(key: CardHeightKey.self, value: card.size.height)
                        })
                        .padding(.bottom, 4)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(isCalm ? .easeOut(duration: 0.2) : .spring(response: 0.34, dampingFraction: 0.78), value: model.openHint)
            .onPreferenceChange(CardHeightKey.self) { height in
                Task { @MainActor in
                    if height > 0, abs(height - cardHeight) > 0.5 { cardHeight = height }
                }
            }
        }
        .foregroundStyle(theme.playColor("ink"))
    }

    /// The hint card needs room under the board. When there is not enough, the board shrinks from its top edge
    /// (no new picture is drawn, and touches are closed while the card is open).
    private func boardScale(side: CGFloat, below: CGFloat) -> CGFloat {
        guard model.openHint != nil else { return 1 }
        let missing = cardHeight + 10 - below
        guard missing > 0 else { return 1 }
        // 0.5 only with large text: the row the hint talks about must stay visible (R01 B-022).
        return max(0.5, (side - missing) / side)
    }

    // MARK: HUD

    private var hud: some View {
        ZStack(alignment: .bottom) {
            HStack(alignment: .bottom) {
                HeartsPill(hearts: model.state.hearts, metrics: metrics, isCalm: isCalm, isPractice: model.isPractice)
                Spacer()
                leftPill
                    .opacity(metrics.isCompact && coach.line != nil ? 0 : 1)
            }
            .padding(.horizontal, 16)
            // Bramble is taller than this row and pushes it down by 16 pt; the pills must not touch the board.
            .padding(.bottom, metrics.isCompact ? 26 : 34)

            BramblePeek(coach: coach, metrics: metrics, isCalm: isCalm)
                .offset(y: metrics.isCompact ? 3 : 5)
                .allowsHitTesting(false)
        }
        .animation(.spring(response: 0.26, dampingFraction: 0.7), value: coach.line)
    }

    private var leftPill: some View {
        PaperPill(height: metrics.pill) {
            HStack(spacing: 4) {
                Image("hog_bramble_idle").resizable().scaledToFit()
                    .frame(width: metrics.pill * 0.82, height: metrics.pill * 0.82)
                Text("\(model.hedgehogsLeft)")
                    .font(theme.playFont("display", size: metrics.isCompact ? 17 : 19))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.25), value: model.hedgehogsLeft)
            }
            .padding(.trailing, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text("play.a11y.left", ["n": String(model.hedgehogsLeft)]))
    }

    // MARK: Board

    private func board(side: CGFloat) -> some View {
        let world = WorldColors(theme: theme, chapter: model.chapter)
        return ZStack {
            // Only its shadow shows: the rim of the painted board covers it.
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(uiColor: world.frameLow))
                .frame(width: side - 6, height: side - 6)
                .shadow(color: PlayTone.shade.opacity(0.34), radius: 12, y: 12)
            BoardPicture(scene: game.scene)
                .equatable()
                .frame(width: side, height: side + 6)
                .onChange(of: isPaused, initial: true) { _, paused in game.scene.holdsStill = paused }
                .accessibilityHidden(true)
            // Taken away, not only hidden: under a panel the spots could still be found (R03-06).
            if !isPaused, model.openHint == nil {
                AccessibleBoard(model: model, side: side, isActive: true)
            }
        }
        .frame(width: side, height: side + 6)
    }

    // MARK: Rule line

    private var rulesLine: some View {
        let hasHose = model.level.hasHose
        return HStack(spacing: hasHose ? 6 : 8) {
            if !hasHose {
                Text(model.level.k == 2 ? "2" : "1")
                    .font(theme.playFont("display", size: 15))
                    .foregroundStyle(.white)
                    .frame(width: 23, height: 23)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(model.level.k == 2 ? PlayTone.badge : PlayTone.ruleGreen))
            }
            Text(text("play.rule.\(model.level.k)"))
            dot
            Text(text("play.rule.touch"))
            if hasHose {
                dot
                Text(text("play.rule.hose"))
            }
        }
        .font(theme.playFont("bodyBold", size: metrics.isCompact || hasHose ? 13 : 14))
        .lineLimit(1)
        .minimumScaleFactor(0.9)
        .padding(.leading, hasHose ? 13 : 7)
        .padding(.trailing, hasHose ? 11 : 14)
        .padding(.vertical, metrics.isCompact ? 4 : 6)
        .background(
            Capsule().fill(PlayTone.paperTop.opacity(0.95))
                .background(Capsule().fill(PlayTone.lip).offset(y: 3))
        )
        .accessibilityElement(children: .combine)
    }

    private var dot: some View {
        Circle().fill(PlayTone.lip).frame(width: 5, height: 5)
    }

    // MARK: Tools

    private var hintCount: Int {
        return economy.freeHintsLeft(isPass: store.isPass) + economy.count(of: Economy.hintKey)
    }

    private var tools: some View {
        HStack(spacing: 9) {
            ToolButton(
                label: text("play.undo"),
                metrics: metrics,
                badge: nil,
                isDim: !model.canUndo,
                action: { model.undo() }
            ) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: metrics.isCompact ? 24 : 28, weight: .heavy))
                    .foregroundStyle(theme.playColor("inkSoft"))
            }
            ModeSwitch(model: model, metrics: metrics, isCalm: isCalm) {
                services.audio.play(.button, volume: 0.6)
                services.haptics.tick()
            }
            ToolButton(
                label: text("play.hint"),
                metrics: metrics,
                badge: hintCount > 0 ? String(hintCount) : "+",
                isDim: false,
                action: askForHint
            ) {
                Image("hint").resizable().scaledToFit()
            }
            ToolButton(
                label: text("play.sniff"),
                metrics: metrics,
                badge: app.progress.sniffs > 0 ? String(app.progress.sniffs) : "+",
                isDim: false,
                action: askForSniff
            ) {
                Image("sniff").resizable().scaledToFit()
            }
        }
        .padding(.horizontal, 12)
        .frame(height: metrics.tools)
    }

    // MARK: Hint card

    private func hintCard(_ hint: SpikySolver.Step) -> some View {
        let writer = HintWriter(text: text, plants: model.plants, fog: model.fogged)
        let action: String
        if hint.kind == .fix {
            action = "hint.apply.fix"
        } else {
            action = hint.place.isEmpty ? "hint.apply.mark" : "hint.apply.place"
        }
        return HStack(alignment: .bottom, spacing: 0) {
            if !metrics.isCompact {
                Image("hog_bramble_think").resizable().scaledToFit()
                    .frame(width: 118)
                    .padding(.leading, -14)
                    .padding(.bottom, 12)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: metrics.isCompact ? 7 : 10) {
                Text(text("hint.title"))
                    .font(theme.playFont("display", size: metrics.isCompact ? 18 : 19))
                    .foregroundStyle(PlayTone.ruleGreen)
                    .accessibilityAddTraits(.isHeader)
                Text(writer.sentence(for: hint))
                    .font(theme.playFont("body", size: metrics.isCompact ? 15 : 16.5))
                    .foregroundStyle(theme.playColor("ink"))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                Button(text(action)) { carryOut() }
                    .buttonStyle(ChunkyButtonStyle(tone: .green, height: metrics.isCompact ? 46 : 52))
            }
            .padding(.leading, metrics.isCompact ? 18 : 4)
            .padding(.trailing, 18)
            .padding(.vertical, metrics.isCompact ? 14 : 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperPanel(radius: 26)
        .padding(.horizontal, 12)
    }

    private func carryOut() {
        services.audio.play(.button, volume: 0.6)
        let moves = model.closeHint()
        saveBoard()
        game.scene.clearHint()
        coach.mood(coach.restingFace(), for: nil)
        Task { @MainActor in
            for (index, move) in moves.enumerated() {
                let isPlace: Bool
                if case .place = move { isPlace = true } else { isPlace = false }
                if index > 0 { try? await Task.sleep(nanoseconds: isPlace ? 260_000_000 : 45_000_000) }
                model.play(move, isPartOfDrag: index > 0)
            }
        }
    }
}

/// The SpriteKit view. Equatable, because every update from SwiftUI sets `SKView.isPaused` back and a resting board draws
/// once more (B-021).
private struct BoardPicture: View, Equatable {
    let scene: BoardScene

    nonisolated static func == (one: BoardPicture, two: BoardPicture) -> Bool {
        return one.scene === two.scene
    }

    var body: some View {
        SpriteView(scene: scene, options: [.allowsTransparency])
    }
}

/// A paper tool button: icon, word under it, and the red count.
private struct ToolButton<Icon: View>: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var services: GameServices
    let label: String
    let metrics: PlayMetrics
    let badge: String?
    let isDim: Bool
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        Button {
            services.audio.play(.button, volume: 0.6)
            services.haptics.tap()
            action()
        } label: {
            VStack(spacing: 2) {
                icon()
                    .frame(width: metrics.toolIcon, height: metrics.toolIcon)
                    .opacity(isDim ? 0.45 : 1)
                Text(label)
                    .font(theme.playFont("display", size: metrics.isCompact ? 13 : 14))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(theme.playColor("ink"))
            }
            .padding(.bottom, metrics.isCompact ? 5 : 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .buttonStyle(PaperButtonStyle(radius: 21, lip: 5))
        .frame(width: 62, height: metrics.tools)
        .overlay(alignment: .topTrailing) {
            if let badge = badge {
                CountBadge(text: badge)
                    .offset(x: 6, y: -8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(badge.map { "\(label), \($0)" } ?? label)
    }
}

/// Pebble or hedgehog: a dark wooden well with a honey knob that slides to the chosen side (240 ms, pop).
private struct ModeSwitch: View {
    @Environment(\.theme) private var theme
    @ObservedObject var model: BoardModel
    let metrics: PlayMetrics
    let isCalm: Bool
    let onChange: () -> Void

    var body: some View {
        GeometryReader { space in
            let half = space.size.width / 2
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .fill(PlayTone.modeWell)
                    .overlay(
                        RoundedRectangle(cornerRadius: 21, style: .continuous)
                            .stroke(Color.black.opacity(0.35), lineWidth: 3)
                            .blur(radius: 2)
                            .offset(y: 2)
                            .mask(RoundedRectangle(cornerRadius: 21, style: .continuous))
                    )
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color(uiColor: UIColor(hex: 0xFFE79E)), Color(uiColor: UIColor(hex: 0xFFC043))],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(theme.playColor("honeyLip")).offset(y: 3))
                    .frame(width: half - 5, height: space.size.height - 10)
                    .offset(x: model.mode == .hedgehog ? half + 1 : 4, y: 4)
                HStack(spacing: 0) {
                    side(.pebble, image: "pebble", label: GameText.shared("play.mode.pebble"))
                    side(.hedgehog, image: "hog_bramble_idle", label: GameText.shared("play.mode.hog"))
                }
            }
            .animation(isCalm ? .easeOut(duration: 0.15) : .spring(response: 0.24, dampingFraction: 0.66), value: model.mode)
        }
        .frame(height: metrics.tools)
        .frame(maxWidth: .infinity)
    }

    private func side(_ mode: BoardModel.Mode, image: String, label: String) -> some View {
        let isOn = model.mode == mode
        return Button {
            guard model.mode != mode else { return }
            model.mode = mode
            onChange()
        } label: {
            VStack(spacing: 2) {
                Image(image).resizable().scaledToFit()
                    .frame(width: metrics.isCompact ? 36 : 46, height: metrics.isCompact ? 32 : 43)
                Text(label)
                    .font(theme.playFont("display", size: metrics.isCompact ? 13 : 13.5))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(isOn ? theme.playColor("ink") : PlayTone.modeText)
            }
            .padding(.bottom, metrics.isCompact ? 7 : 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One invisible element per cell for VoiceOver: "Row 3, column 4, Tulip bed, empty".
/// Double tap acts like a tap on the board (a pebble in pebble mode); the custom action "Move in" places a hedgehog.
private struct AccessibleBoard: View {
    @ObservedObject var model: BoardModel
    let side: CGFloat
    /// False under a panel or an open hint card: nothing can be played there (R01 B-034).
    let isActive: Bool

    var body: some View {
        let geometry = BoardGeometry(side: side, n: model.level.n)
        let height = side + 6
        ZStack {
            ForEach(0..<model.level.cellCount, id: \.self) { cell in
                let center = geometry.center(cell)
                Color.clear
                    .frame(width: geometry.cell, height: geometry.cell)
                    .position(x: side / 2 + center.x, y: height / 2 - center.y)
                    .accessibilityElement()
                    .accessibilityLabel(label(cell))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { if isActive { _ = model.touchDown(cell, isSecondTap: false) } }
                    .accessibilityAction(named: Text(GameText.shared("play.a11y.move"))) {
                        if isActive, model.isOpen { model.play(.place(cell)) }
                    }
            }
        }
        .frame(width: side, height: height)
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(GameText.shared("play.a11y.board"))
        .accessibilityHidden(!isActive)
    }

    private func label(_ cell: Int) -> String {
        let text = GameText.shared
        let bed = model.level.beds[cell]
        let bedName: String
        if bed < 0 {
            bedName = text("play.a11y.pond")
        } else if model.fogged[cell] {
            bedName = text("play.a11y.fog")
        } else {
            bedName = text("play.a11y.bed", ["bed": text(model.plants[bed].nameKey)])
        }
        let content: String
        switch model.state.cells[cell] {
        case .hedgehog:
            content = model.level.sleepers.contains(cell) ? text("play.a11y.sleeper") : text("play.a11y.hog")
        case .pebble:
            content = text("play.a11y.pebble")
        case .pond:
            content = text("why.pond")
        case .empty:
            content = model.autoPebbles && model.blocked[cell] ? text("play.a11y.taken") : text("play.a11y.empty")
        }
        return text("play.a11y.cell", [
            "r": String(cell / model.level.n + 1),
            "c": String(cell % model.level.n + 1),
            "bed": bedName,
            "what": content
        ])
    }
}

extension SoundName {
    static let place = SoundName("place")
    static let markX = SoundName("mark_x")
    static let ouch = SoundName("ouch")
    static let snuffle = SoundName("snuffle")
    static let bedDone = SoundName("bed_done")
    static let leafRustle = SoundName("leaf_rustle")

    static let spikySounds: [SoundName] = [.place, .markX, .ouch, .snuffle, .bedDone, .leafRustle]
}
