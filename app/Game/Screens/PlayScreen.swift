import SwiftUI

/// 07 to 12 Play. Scene picture, header (pause, title, Coins), the board (SpikyBoardView), banner space.
/// Win and fail open as overlays over it.
///
/// Order at the end of a board (MONETIZATION.md section 1): the board reports the win in the moment of the last
/// hedgehog, AppModel.recordWin pays and saves at once, the celebration runs 2.3 s, then the interstitial, then the
/// win panel. The consent questions come when the player leaves the win panel. From the report on, Pause and the
/// shop stay closed (R01 B-001, B-002, B-009).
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
    @State private var isSpeaking = false
    @State private var didBegin = false
    /// Coins of this win that the header does not show yet: they arrive with the win panel.
    @State private var heldCoins = 0
    /// Dims the finished board while an ad covers it, so it does not flash back between the ad and the win panel.
    @State private var isCurtainDown = false

    init(target: PlayTarget, session: PlaySession) {
        self.target = target
        _session = ObservedObject(wrappedValue: session)
    }

    /// The board stops for overlays, for ads, when the app is not in front, and while this screen fades out.
    private var isBoardPaused: Bool {
        return app.overlay != nil || director.isShowingAd || scenePhase != .active || app.session !== session
    }

    private var quickRun: QuickRun? {
        if case .quick(let run) = target { return run }
        return nil
    }

    private var chapter: Chapter {
        return BoardLoader.chapter(for: target, levels: app.levels)
    }

    var body: some View {
        GeometryReader { geometry in
            let fullHeight = geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
            let metrics = PlayMetrics(screenHeight: fullHeight)
            // Fixed when the screen opens, so buying "Remove ads" in the middle of a level moves nothing.
            // AppModel remembers it for this board, because the shop closes this screen (R01 B-039).
            let reserved = bannerHeight ?? app.keptBannerSpace(for: target)
                ?? director.reservedBannerHeight(width: geometry.size.width)
            VStack(spacing: 0) {
                header(metrics)
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .frame(height: metrics.header)
                    // The win title stands here (R01 B-023).
                    .opacity(app.isWinOpen ? 0 : 1)
                    .animation(.easeOut(duration: 0.2), value: app.isWinOpen)
                    .zIndex(1)
                SpikyBoardView(
                    session: session,
                    isPaused: isBoardPaused,
                    levels: app.levels,
                    quick: quickRun,
                    target: target,
                    metrics: metrics,
                    onReady: boardIsReady,
                    onSpeech: { speaking in
                        withAnimation(.easeOut(duration: 0.16)) { isSpeaking = speaking }
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .zIndex(2)
                BannerSlot(level: session.journeyLevel, width: geometry.size.width, height: reserved,
                           // The board of the level before is still fading out for a moment. It must not take the banner back.
                           isCovered: app.overlay != nil || app.cover != nil || app.session !== session)
            }
            .padding(.top, metrics.isCompact ? 0 : 4)
            .onAppear {
                if geometry.size.width > 0 {
                    bannerHeight = reserved
                    app.keepBannerSpace(reserved, for: target)
                }
            }
        }
        .background { backdrop }
        .overlay {
            if isCurtainDown { theme.scrim(isWin: true).ignoresSafeArea() }
        }
        .onChange(of: director.isShowingAd) { _, isShowing in
            if isShowing, session.isOver, app.overlay == nil { isCurtainDown = true }
        }
        .onAppear(perform: begin)
        .onChange(of: session.report) { _, report in
            guard let report = report else { return }
            Task { await handle(report) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, app.overlay == nil, !session.isOver {
                app.go(.pause)
            }
        }
    }

    // MARK: Look

    /// The world's scene picture, anchored at the bottom, with a soft vignette top and bottom.
    private var backdrop: some View {
        GeometryReader { space in
            Image("scene_\(chapter.assetName)")
                .resizable()
                .scaledToFill()
                .frame(width: space.size.width, height: space.size.height, alignment: .bottom)
                .clipped()
                .overlay(
                    LinearGradient(
                        stops: [
                            .init(color: Color(red: 0.16, green: 0.08, blue: 0.24).opacity(0.22), location: 0),
                            .init(color: .clear, location: 0.16),
                            .init(color: .clear, location: 0.74),
                            .init(color: Color(red: 0.16, green: 0.08, blue: 0.24).opacity(0.28), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var title: String {
        switch target {
        case .journey(let level): return app.text("common.level", ["n": String(level)])
        case .daily: return app.text("daily.title")
        case .quick(let run): return app.text("quick.run", ["n": String(run.garden)])
        }
    }

    private var isHard: Bool {
        if case .journey(let level) = target { return app.record(level: level)?.isHard ?? false }
        return false
    }

    private func header(_ metrics: PlayMetrics) -> some View {
        HStack(spacing: 10) {
            Button {
                app.services.audio.play(.button, volume: 0.6)
                app.services.haptics.tap()
                if app.overlay == nil, !session.isOver {
                    app.services.audio.play(.popup, volume: 0.8)
                    app.go(.pause)
                }
            } label: {
                Image(systemName: "pause.fill")
                    .font(.system(size: metrics.isCompact ? 19 : 21, weight: .black))
                    .foregroundStyle(theme.playColor("ink"))
                    .frame(width: metrics.isCompact ? 44 : 46, height: metrics.isCompact ? 44 : 46)
            }
            .buttonStyle(PaperButtonStyle(radius: 17, lip: 4))
            .accessibilityLabel(app.text("play.a11y.pause"))

            HStack(spacing: 8) {
                OutlinedTitle(text: title, size: metrics.title)
                    .accessibilityAddTraits(.isHeader)
                if isHard {
                    Text(app.text("common.hard"))
                        .font(theme.playFont("display", size: 15))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(PlayTone.badge)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(PlayTone.badgeLip).offset(y: 3))
                        )
                }
            }
            .frame(maxWidth: .infinity)
            // Bramble's bubble rises over the title on tall phones; on short phones it sits beside him.
            .opacity(isSpeaking && !metrics.isCompact ? 0 : 1)

            Button(action: openShop) {
              PaperPill(height: metrics.pill) {
                HStack(spacing: 6) {
                    Image("coin").resizable().scaledToFit()
                        .frame(width: metrics.pill * 0.74, height: metrics.pill * 0.74)
                    Text((economy.coins - heldCoins).formatted())
                        .font(theme.playFont("display", size: metrics.isCompact ? 17 : 19))
                        .foregroundStyle(theme.playColor("ink"))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: metrics.pill * 0.58, height: metrics.pill * 0.58)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.playColor("green"))
                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.playColor("greenLip")).offset(y: 2))
                        )
                }
              }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(app.text("play.a11y.coins", ["n": String(economy.coins)]))
            .accessibilityHint(app.text("shop.title"))
            .accessibilityAddTraits(.isButton)
        }
        .padding(.horizontal, 14)
    }

    // MARK: Flow

    /// The board is saved after every move, so Back from the shop shows it exactly as it was.
    private func openShop() {
        guard app.overlay == nil, !session.isOver, !(board?.isSniffing ?? false) else { return }
        app.services.audio.play(.button, volume: 0.6)
        app.services.haptics.tap()
        app.go(.shop)
    }

    /// `onAppear` comes again when a full-screen ad closes; a level starts only once (R01-01).
    private func begin() {
        guard !didBegin else { return }
        didBegin = true
        let director = app.services.director
        session.onMove = { [weak director] in director?.notePlay() }
        director.notePlay()
        app.services.haptics.prepare()
    }

    /// The board is made. Shows the twist card the first time a twist appears (650 ms later, as the prototype).
    private func boardIsReady(_ model: BoardModel) {
        board = model
        if app.isNewStart(of: target) {
            app.services.analytics.log(.levelStarted(mode: session.mode.rawValue, level: session.level, details: details(model)))
        }
        guard case .journey(let level) = target,
              let intro = app.record(level: level)?.intro, intro != "home",
              !app.progress.seenIntros.contains(intro) else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard app.overlay == nil, !session.isOver, case .play(let open) = app.current, open == target else { return }
            app.services.audio.play(.popup, volume: 0.8)
            app.go(.twist(TwistIntro(key: intro, level: level)))
        }
    }

    private func handle(_ report: PlaySession.Report) async {
        switch report {
        case .won(let stars, _):
            // The board already played the win sound and the success vibration during its celebration.
            app.services.analytics.log(.levelWon(
                mode: session.mode.rawValue, level: session.level, stars: stars, seconds: session.secondsPlayed,
                details: board.map { details($0) } ?? [:]))
            guard let model = board else { return }
            // First the save, then the show.
            var result = app.recordWin(target, level: model.level, stars: stars, heartsLeft: model.state.hearts)
            heldCoins = result.coins
            result.cast = model.level.solution.map { model.neighbor(at: $0) }
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            await untilActive()
            result.sawAd = await app.showAdAfterWin(target)
            guard case .play(let open) = app.current, open == target else { return }
            app.services.audio.play(.popup, volume: 0.8)
            app.go(.win(result))
            heldCoins = 0
            withAnimation(.easeOut(duration: 0.3)) { isCurtainDown = false }
        case .failed:
            app.lostBoardDetails = board.map { details($0) } ?? [:]
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await untilActive()
            guard case .play(let open) = app.current, open == target, case .failed? = session.report else { return }
            app.services.audio.play(.fail)
            app.services.haptics.mistake()
            app.go(.fail)
        }
    }

    /// The fields of GAME-DESIGN 15 for the three level events.
    private func details(_ model: BoardModel) -> [String: String] {
        return [
            "n": String(model.level.n), "k": String(model.level.k), "mistakes": String(model.state.mistakes),
            "hints": String(model.hintsUsed), "sniffs": String(model.sniffsUsed), "revived": String(session.revives)
        ]
    }

    /// The player may have left the app during the celebration: no ad and no panel behind the Home Screen.
    private func untilActive() async {
        while UIApplication.shared.applicationState != .active {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }
}
