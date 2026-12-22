import SwiftUI

/// 07 to 12 Play. Header, the board (SpikyBoardView), banner space. Win and fail open as overlays over it.
///
/// Order at the end of a board (MONETIZATION.md section 1): the board celebrates 1.1 s and reports the win, this
/// screen waits 1.2 s more, AppModel.finishWin pays and runs the interstitial and consent, then the win panel opens.
struct PlayScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var director: AdDirector
    @EnvironmentObject private var economy: Economy
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase

    @ObservedObject private var session: PlaySession
    private let target: PlayTarget

    @State private var bannerHeight: CGFloat?
    @State private var board: BoardModel?

    init(target: PlayTarget, session: PlaySession) {
        self.target = target
        _session = ObservedObject(wrappedValue: session)
    }

    /// The board stops for overlays, for ads and when the app is not in front.
    private var isBoardPaused: Bool {
        return app.overlay != nil || director.isShowingAd || scenePhase != .active
    }

    private var quickRun: QuickRun? {
        if case .quick(let run) = target { return run }
        return nil
    }

    var body: some View {
        GeometryReader { geometry in
            // Fixed when the screen opens, so buying "Remove ads" in the middle of a level moves nothing.
            let reserved = bannerHeight ?? director.reservedBannerHeight(width: geometry.size.width)
            VStack(spacing: 0) {
                header
                SpikyBoardView(
                    session: session,
                    isPaused: isBoardPaused,
                    levels: app.levels,
                    quick: quickRun,
                    onReady: boardIsReady
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                BannerSlot(level: session.journeyLevel, width: geometry.size.width, height: reserved)
            }
            .onAppear {
                if geometry.size.width > 0 { bannerHeight = reserved }
            }
        }
        .onAppear(perform: begin)
        .onChange(of: session.report) { _, report in
            guard let report = report else { return }
            Task { await handle(report) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, app.overlay == nil, session.report == nil {
                app.go(.pause)
            }
        }
    }

    private var title: String {
        switch target {
        case .journey(let level): return app.text("home.level", ["n": String(level)])
        case .daily: return app.text("daily.title")
        case .quick(let run): return app.text("quick.title") + " \(run.garden)"
        }
    }

    private var header: some View {
        HStack {
            Button(app.text("pause.title")) {
                if app.overlay == nil, session.report == nil { app.go(.pause) }
            }
            .frame(minWidth: 64, minHeight: 44)
            Spacer()
            Text(title)
            Spacer()
            Text("\(economy.coins)")
                .frame(minWidth: 64, alignment: .trailing)
        }
        .font(theme.font(.bodyBold, size: 18))
        .foregroundStyle(theme.color(.text))
        .padding(.horizontal, 16)
    }

    // MARK: Flow

    private func begin() {
        let director = app.services.director
        session.onMove = { [weak director] in director?.notePlay() }
        director.notePlay()
        app.services.haptics.prepare()
        app.services.analytics.log(.levelStarted(mode: session.mode.rawValue, level: session.level))
    }

    /// The board is made. Shows the twist card the first time a twist appears.
    private func boardIsReady(_ model: BoardModel) {
        board = model
        guard case .journey(let level) = target,
              let intro = app.record(level: level)?.intro, intro != "home",
              !app.progress.seenIntros.contains(intro) else { return }
        app.go(.twist(TwistIntro(key: intro, level: level)))
    }

    private func handle(_ report: PlaySession.Report) async {
        switch report {
        case .won(let stars, _):
            app.services.audio.play(.win)
            app.services.haptics.success()
            app.services.analytics.log(.levelWon(
                mode: session.mode.rawValue, level: session.level, stars: stars, seconds: session.secondsPlayed))
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let model = board else { return }
            let result = await app.finishWin(target, level: model.level, stars: stars, heartsLeft: model.state.hearts)
            app.go(.win(result))
        case .failed:
            app.services.audio.play(.fail)
            app.services.haptics.mistake()
            app.go(.fail)
        }
    }
}
