import SpriteKit
import SwiftUI

/// The board part of the play screen: hearts, Bramble, the garden, the rules line and the tools.
/// PlayScreen (Game/Screens) puts the header above it, the banner below it, and AppModel shows the panels over it.
///
/// This is the working skeleton. Restyle it to 06_SCREENS/07_play_first_beds.png: scene picture behind,
/// glossy buttons, Bramble's speech bubble, coins flying. Keep the order of the calls.
struct SpikyBoardView: View {
    @EnvironmentObject private var services: GameServices
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ObservedObject private var session: PlaySession
    private let isPaused: Bool
    private let levels: LevelStore<LevelRecord>
    private let quick: QuickRun?
    /// Called once the board is made, so the play screen can save it, show the twist card and so on.
    private let onReady: ((BoardModel) -> Void)?

    @State private var game: RunningGame?
    @State private var showsRefill = false

    /// - Parameter quick: the Quick Game run for `.endless` sessions: size, difficulty, garden and hearts.
    init(
        session: PlaySession,
        isPaused: Bool,
        levels: LevelStore<LevelRecord>,
        quick: QuickRun? = nil,
        onReady: ((BoardModel) -> Void)? = nil
    ) {
        _session = ObservedObject(wrappedValue: session)
        self.isPaused = isPaused
        self.levels = levels
        self.quick = quick
        self.onReady = onReady
    }

    var body: some View {
        Group {
            if let game = game {
                RunningGameView(game: game, isPaused: isPaused, askForHint: { askForHint(game) }, askForSniff: { askForSniff(game) })
            } else {
                Text(GameText.shared("quick.digging"))
                    .font(theme.font(.display, size: 22))
                    .foregroundStyle(theme.color(.text))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await load() }
        .onChange(of: session.revives) { _, _ in
            game?.model.revive()
        }
        .confirmationDialog(GameText.shared("refill.hint.title"), isPresented: $showsRefill, titleVisibility: .visible) {
            Button(GameText.shared("refill.watch")) { Task { await watchForHint() } }
            Button(GameText.shared("refill.buy")) { buyHints() }
        } message: {
            Text(GameText.shared("refill.hint.text"))
        }
    }

    // MARK: Start

    private func load() async {
        guard game == nil else { return }
        let progress = services.save.value(SpikyProgress.self, key: SpikyProgress.key) ?? SpikyProgress()
        let loaded: BoardLoader.Loaded?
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
            autoPebbles: progress.autoPebbles
        )
        let scene = BoardScene(model: model, world: WorldColors(theme: theme, chapter: board.chapter))
        scene.isCalm = reduceMotion || progress.lessMotion
        scene.strongLines = progress.strongLines
        if let name = FontRegistry.postScriptName(file: "grandstander-900") { scene.displayFontName = name }
        // Weak, because the model keeps this closure.
        model.onOutcome = { [weak model, weak scene] outcome in
            guard let model = model, let scene = scene else { return }
            react(to: outcome, model: model, scene: scene)
        }
        game = RunningGame(model: model, scene: scene)
        onReady?(model)
        services.audio.play(.leafRustle, volume: 0.8)
    }

    // MARK: Sound, vibration, result

    private func react(to outcome: BoardModel.Outcome, model: BoardModel, scene: BoardScene) {
        switch outcome {
        case .nothing:
            break
        case .petted:
            services.audio.play(.snuffle, volume: 0.7)
            services.haptics.tap()
        case .refused:
            // The real screen also shows the "why.*" text in Bramble's bubble.
            services.audio.play(.markX, volume: 0.4)
        case .moved(let events):
            session.reportMove()
            events.forEach { react(to: $0, model: model, scene: scene) }
        }
    }

    private func react(to event: SpikyEvent, model: BoardModel, scene: BoardScene) {
        switch event {
        case .mark, .unmark:
            services.audio.play(.markX, volume: 0.8)
            services.haptics.tap()
        case .place(let cell):
            after(0.18) {
                services.audio.play(.place)
                services.haptics.thump()
            }
            if model.combo > 1 {
                let step = min(5, model.combo - 1)
                scene.showWord(GameText.shared("combo.\(step)"), at: cell)
                after(0.18) { services.audio.play(.combo(step), volume: 0.8) }
            }
        case .ouch:
            after(0.15) {
                services.audio.play(.ouch)
                services.haptics.mistake()
            }
        case .bedDone where model.state.status != .won:
            after(0.42) { services.audio.play(.bedDone, volume: 0.8) }
        case .fogLifted:
            after(0.26) { services.audio.play(.leafRustle) }
        case .lost:
            after(1.5) { session.reportFail(score: model.level.solution.count - model.hedgehogsLeft) }
        case .won:
            let stars = SpikyEngine.stars(model.state)
            // 1.1 s here plus the 1.2 s pause in PlayScreen gives the 2.3 s of GAME-DESIGN.md.
            after(1.1) { session.reportWin(stars: stars, score: 1) }
        case .bedDone, .refuse, .revive:
            break
        }
    }

    private func after(_ seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            action()
        }
    }

    // MARK: Hint and sniff

    private func askForHint(_ game: RunningGame) {
        guard let hint = game.model.findHint() else { return }
        if hint.kind != .fix {
            // Economy.useHint would pay with Coins on its own. This game asks first.
            let hasHint = economy.freeHintsLeft(isPass: store.isPass) > 0 || economy.count(of: Economy.hintKey) > 0
            guard hasHint, economy.useHint(level: session.level, isPass: store.isPass) != nil else {
                showsRefill = true
                return
            }
        }
        services.audio.play(.hint)
        services.haptics.tap()
        game.model.open(hint)
        game.scene.showHint(hint)
    }

    private func askForSniff(_ game: RunningGame) {
        var progress = services.save.value(SpikyProgress.self, key: SpikyProgress.key) ?? SpikyProgress()
        guard progress.sniffs > 0, let cell = game.model.findSniff() else { return }
        progress.sniffs -= 1
        services.save.setValue(progress, key: SpikyProgress.key)
        services.audio.play(.snuffle)
        game.model.countSniff()
        // The prototype first runs Bramble's nose over the board for 950 ms.
        game.model.play(.place(cell))
    }

    private func watchForHint() async {
        guard case .earned = await services.watchRewarded(.hint) else { return }
        economy.addBooster(Economy.hintKey)
    }

    private func buyHints() {
        guard economy.spendCoins(SpikyRules().threeHintsCoins, item: "hints_3") else { return }
        economy.addBooster(Economy.hintKey, count: 3)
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

private struct RunningGameView: View {
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    @ObservedObject private var model: BoardModel

    private let game: RunningGame
    private let isPaused: Bool
    private let askForHint: () -> Void
    private let askForSniff: () -> Void

    init(game: RunningGame, isPaused: Bool, askForHint: @escaping () -> Void, askForSniff: @escaping () -> Void) {
        _model = ObservedObject(wrappedValue: game.model)
        self.game = game
        self.isPaused = isPaused
        self.askForHint = askForHint
        self.askForSniff = askForSniff
    }

    private let text = GameText.shared

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { index in
                        Image(index < model.state.hearts ? "heart_full" : "heart_empty").resizable().frame(width: 26, height: 26)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Hearts \(model.state.hearts)")
                Spacer()
                HStack(spacing: 4) {
                    Image("hog_bramble_idle").resizable().frame(width: 30, height: 30)
                    Text("\(model.hedgehogsLeft)").font(theme.font(.display, size: 22))
                }
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 16)

            GeometryReader { space in
                let side = min(space.size.width - 14, space.size.height - 6, 460)
                SpriteView(scene: game.scene, isPaused: isPaused, options: [.allowsTransparency])
                    .frame(width: side, height: side + 6)
                    .position(x: space.size.width / 2, y: space.size.height / 2)
                    .accessibilityHidden(true)
                    .overlay { AccessibleBoard(model: model, side: side) }
            }

            if let hint = model.openHint {
                hintCard(hint)
            } else {
                rulesLine
                tools
            }
        }
        .foregroundStyle(theme.color(.text))
    }

    private var rulesLine: some View {
        HStack(spacing: 8) {
            Text(text("play.rule.\(model.level.k)"))
            Text(text("play.rule.touch"))
            if model.level.hasHose { Text(text("play.rule.hose")) }
        }
        .font(theme.font(.bodyBold, size: 14))
    }

    private var tools: some View {
        HStack(spacing: 8) {
            Button(text("play.undo")) { model.undo() }.disabled(!model.canUndo)
            Button(model.mode == .pebble ? text("play.mode.pebble") : text("play.mode.hog")) {
                model.mode = model.mode == .pebble ? .hedgehog : .pebble
            }
            Button("\(text("play.hint")) \(economy.freeHintsLeft(isPass: store.isPass) + economy.count(of: Economy.hintKey))", action: askForHint)
            Button(text("play.sniff"), action: askForSniff)
        }
        .buttonStyle(GlossyButtonStyle(theme: theme, height: 52))
        .padding(.horizontal, 12)
    }

    private func hintCard(_ hint: SpikySolver.Step) -> some View {
        let writer = HintWriter(text: text, plants: model.plants, fog: model.fogged)
        let action: String
        if hint.kind == .fix {
            action = "hint.apply.fix"
        } else {
            action = hint.place.isEmpty ? "hint.apply.mark" : "hint.apply.place"
        }
        return VStack(spacing: 10) {
            Text(text("hint.title")).font(theme.font(.display, size: 20))
            Text(writer.sentence(for: hint)).font(theme.font(.body, size: 16)).multilineTextAlignment(.center)
            Button(text(action)) { carryOut() }
                .buttonStyle(GlossyButtonStyle(theme: theme, height: 50))
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(theme.color(.background)))
        .padding(.horizontal, 12)
    }

    private func carryOut() {
        let moves = model.closeHint()
        game.scene.clearHint()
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

/// One invisible element per cell for VoiceOver. Reads "Row 3, column 4, Tulip bed, empty".
private struct AccessibleBoard: View {
    @ObservedObject var model: BoardModel
    let side: CGFloat

    var body: some View {
        let geometry = BoardGeometry(side: side, n: model.level.n)
        ZStack {
            ForEach(0..<model.level.cellCount, id: \.self) { cell in
                let center = geometry.center(cell)
                Color.clear
                    .frame(width: geometry.cell, height: geometry.cell)
                    .position(x: side / 2 + center.x, y: side / 2 - center.y)
                    .accessibilityElement()
                    .accessibilityLabel(label(cell))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { model.play(.toggle(cell)) }
                    .accessibilityAction(named: Text(GameText.shared("hint.apply.place"))) { model.play(.place(cell)) }
            }
        }
        .frame(width: side, height: side)
        .allowsHitTesting(false)
    }

    private func label(_ cell: Int) -> String {
        let bed = model.level.beds[cell]
        let bedName: String
        if bed < 0 {
            bedName = "pond"
        } else if model.fogged[cell] {
            bedName = "fog"
        } else {
            bedName = GameText.shared(model.plants[bed].nameKey) + " bed"
        }
        let content: String
        switch model.state.cells[cell] {
        case .hedgehog: content = "hedgehog"
        case .pebble: content = "pebble"
        case .pond: content = "nobody can live here"
        case .empty: content = model.autoPebbles && model.blocked[cell] ? "taken" : "empty"
        }
        return "Row \(cell / model.level.n + 1), column \(cell % model.level.n + 1), \(bedName), \(content)"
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
