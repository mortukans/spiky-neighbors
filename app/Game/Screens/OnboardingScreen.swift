import SwiftUI

/// 02 to 04 Onboarding: three played steps on the 4x4 board `TUT` of ui.js. Winning step 3 opens level 1.
///
/// Step 1 "One each": double tap the glowing spot (cell 8). Step 2 "No touching": pebbles on the five glowing spots
/// around Bramble. Step 3 "One per row, one per column": auto pebbles on, find the last three; after 3.5 s without
/// a move the next right spot glows. Mistakes cost nothing here.
struct OnboardingScreen: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.spikyCalm) private var reduceMotion

    @State private var flow: OnboardingFlow?

    var body: some View {
        ZStack {
            SceneBackground(asset: "scene_garden")
            if let flow = flow {
                OnboardingContent(flow: flow, skip: skip)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onAppear(perform: begin)
        .onDisappear { flow?.stop() }
    }

    private func begin() {
        guard flow == nil else { return }
        let progress = app.progress
        let made = OnboardingFlow(
            services: app.services,
            theme: theme,
            isCalm: reduceMotion || progress.lessMotion,
            strongLines: progress.strongLines
        )
        made.onFinish = { finish() }
        flow = made
        made.start()
        #if DEBUG
        ScreenTour.onboarding = made
        #endif
    }

    private func skip() {
        flow?.stop()
        app.services.analytics.log(.custom(name: "tutorial_skipped", params: ["step": String(flow?.step ?? 1)]))
        finish()
    }

    /// The first time: Home under level 1, so Back from level 1 goes home. Played again from Settings: Home.
    private func finish() {
        let firstTime = !app.tutorialDone
        app.finishTutorial()
        app.reset(to: .home)
        if firstTime {
            app.go(.play(.journey(level: 1)))
        }
    }
}

private struct OnboardingContent: View {
    @ObservedObject var flow: OnboardingFlow
    let skip: () -> Void

    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { space in
            let side = min(space.size.width - 48, 360, space.size.height * 0.5)
            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, theme.space("screen"))
                    .padding(.top, 6)
                ZStack(alignment: .bottom) {
                    // Room for the longest text, so Bramble and the board never move (R01 B-054).
                    ForEach(1...3, id: \.self) { step in
                        SpeechBubble(text: app.text("onb.\(step).text"), title: app.text("onb.\(step).title"))
                            .hidden()
                    }
                    .accessibilityHidden(true)
                    SpeechBubble(text: flow.text, title: flow.title)
                }
                .modifier(Jiggle(amount: CGFloat(flow.jiggles)))
                .animation(.linear(duration: 0.3), value: flow.jiggles)
                .padding(.horizontal, theme.space("screen"))
                .padding(.top, 10)
                .animation(.spring(response: 0.26, dampingFraction: 0.6), value: flow.step)
                .accessibilitySortPriority(2)
                Spacer(minLength: 14)
                Image(flow.face)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: side * 0.58, maxHeight: max(60, space.size.height * 0.22))
                    .padding(.bottom, -26)
                    .accessibilityHidden(true)
                    .zIndex(0)
                TutorialBoardView(game: flow.game, side: side, glow: flow.glow)
                    .zIndex(1)
                Spacer(minLength: 16)
            }
            .frame(width: space.size.width, height: space.size.height)
        }
    }

    private var topBar: some View {
        HStack {
            HStack(spacing: 8) {
                ForEach(1...3, id: \.self) { index in
                    Capsule()
                        .fill(index <= flow.step ? theme.paint("honey") : theme.paint("white").opacity(0.55))
                        .frame(width: 34, height: 12)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(flow.step) / 3")
            Spacer()
            Button(app.text("onb.skip"), action: skip)
                .buttonStyle(SpikyButtonStyle(tone: .paper, height: 46, width: 96, fontSize: 19))
        }
    }
}

/// A short side-to-side shake when `amount` goes up (the bubble after a pebble in step 1).
private struct Jiggle: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let fraction = amount - amount.rounded(.down)
        return ProjectionTransform(CGAffineTransform(translationX: sin(fraction * .pi * 4) * 6, y: 0))
    }
}

/// The steps of `step`, `tut` and `nudge` in ui.js.
@MainActor
final class OnboardingFlow: ObservableObject {
    static let homeCell = 8
    static let pebbleCells = [4, 5, 9, 12, 13]

    let game: RunningGame
    @Published private(set) var step = 1
    @Published private(set) var glow: [Int] = []
    @Published private(set) var title = ""
    @Published private(set) var text = ""
    @Published private(set) var face = "hog_bramble_hello"
    @Published private(set) var jiggles = 0
    var onFinish: (() -> Void)?

    private let services: GameServices
    private let words = GameText.shared
    private var model: BoardModel { return game.model }
    private var timers: [Task<Void, Never>] = []
    private var nudgeTimer: Task<Void, Never>?
    private var stepTwoDone = false
    private var isFinished = false
    private var stepStartedAt = Date()

    init(services: GameServices, theme: Theme, isCalm: Bool, strongLines: Bool) {
        self.services = services
        game = TutorialBoards.make(
            TutorialBoards.tutorial,
            // Bramble is the one who moves in at the glowing spot, as the text says (R01 B-037): the third home of the
            // answer takes cast[(2 + plantSeed) % 4].
            cast: [.fern, .bramble, .granny, .drizzle],
            chapter: .grandma,
            plantSeed: 11,
            theme: theme,
            isCalm: isCalm,
            strongLines: strongLines
        )
        game.model.onOutcome = { [weak self] outcome in self?.react(to: outcome) }
    }

    func start() {
        show(step: 1)
    }

    func stop() {
        timers.forEach { $0.cancel() }
        timers.removeAll()
        nudgeTimer?.cancel()
        onFinish = nil
    }

    #if DEBUG
    /// ScreenTour only.
    func jump(to number: Int) { show(step: number) }
    #endif

    private func show(step number: Int) {
        guard !isFinished else { return }
        if number > 1 {
            services.analytics.log(.custom(name: "tutorial_step", params: [
                "step": String(step), "seconds": String(Int(Date().timeIntervalSince(stepStartedAt)))
            ]))
        }
        stepStartedAt = Date()
        step = number
        title = words("onb.\(number).title")
        text = words("onb.\(number).text")
        face = "hog_bramble_hello"
        if number > 1, model.state.cells[Self.homeCell] != .hedgehog {
            model.play(.place(Self.homeCell))
        }
        switch number {
        case 1:
            model.allowedCells = [Self.homeCell]
            glow = [Self.homeCell]
        case 2:
            model.allowedCells = Set(Self.pebbleCells)
            glow = Self.pebbleCells
        default:
            for cell in Self.pebbleCells where model.state.cells[cell] == .empty {
                model.play(.mark(cell))
            }
            model.autoPebbles = true
            game.scene.autoPebblesChanged()
            model.allowedCells = nil
            glow = []
            nudge()
        }
    }

    private func react(to outcome: BoardModel.Outcome) {
        switch outcome {
        case .refused:
            services.audio.play(.markX, volume: 0.5)
        case .petted:
            services.audio.play(.snuffle, volume: 0.7)
            services.haptics.tap()
        case .moved(let events):
            var placed = false
            var won = false
            for event in events {
                switch event {
                case .mark:
                    services.audio.play(.markX, volume: 0.8)
                    services.haptics.tap()
                    if step == 1 { jiggles += 1 }
                case .place:
                    placed = true
                    face = "hog_bramble_happy"
                    later(0.18) { [weak self] in
                        self?.services.audio.play(.place)
                        self?.services.haptics.thump()
                    }
                case .ouch:
                    face = "hog_bramble_ouch"
                    later(0.15) { [weak self] in
                        self?.services.audio.play(.ouch)
                        self?.services.haptics.mistake()
                    }
                case .won:
                    won = true
                default:
                    break
                }
            }
            advance(placed: placed, won: won)
        default:
            // .nothing, and whatever the board adds later (undo ...).
            break
        }
    }

    private func advance(placed: Bool, won: Bool) {
        switch step {
        case 1:
            if placed { later(0.9) { [weak self] in self?.show(step: 2) } }
        case 2:
            let allMarked = Self.pebbleCells.allSatisfy { model.state.cells[$0] == .pebble }
            if allMarked, !stepTwoDone {
                stepTwoDone = true
                later(0.5) { [weak self] in self?.show(step: 3) }
            }
        default:
            glow = []
            if won {
                finish()
            } else {
                nudge()
            }
        }
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        nudgeTimer?.cancel()
        services.analytics.log(.custom(name: "tutorial_step", params: [
            "step": "3", "seconds": String(Int(Date().timeIntervalSince(stepStartedAt)))
        ]))
        services.analytics.log(.custom(name: "tutorial_done", params: [:]))
        later(0.3) { [weak self] in
            guard let self = self else { return }
            self.services.audio.play(.win)
            self.services.haptics.success()
            self.face = "hog_bramble_happy"
            self.title = self.words("say.win")
            self.text = self.words("onb.done")
        }
        later(2.2) { [weak self] in self?.onFinish?() }
    }

    /// After 3.5 s without a move in step 3, the next right spot glows and Bramble gives the nudge line.
    private func nudge() {
        nudgeTimer?.cancel()
        nudgeTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard let self = self, !Task.isCancelled, self.step == 3, !self.isFinished,
                  let cell = self.model.findSniff() else { return }
            self.glow = [cell]
            self.text = self.words("onb.3.nudge")
        }
    }

    private func later(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        let task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            action()
        }
        timers.append(task)
    }
}
