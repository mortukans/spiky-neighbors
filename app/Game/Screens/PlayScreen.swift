import SwiftUI

/// 07 to 12 Play. Scene picture, header (pause, title, Coins), the board (SpikyBoardView), banner space.
/// Win and fail open as overlays over it.
///
/// Order at the end of a board (MONETIZATION.md section 1, Screens/README.md): the board celebrates 1.1 s and
/// reports the win, this screen waits 1.2 s more, AppModel.finishWin pays and runs the interstitial and consent,
/// then the win panel opens.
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

    private var chapter: Chapter {
        return BoardLoader.chapter(for: target, levels: app.levels)
    }

    var body: some View {
        GeometryReader { geometry in
            let fullHeight = geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
            let metrics = PlayMetrics(screenHeight: fullHeight)
            // Fixed when the screen opens, so buying "Remove ads" in the middle of a level moves nothing.
            let reserved = bannerHeight ?? director.reservedBannerHeight(width: geometry.size.width)
            VStack(spacing: 0) {
                header(metrics)
                    .frame(height: metrics.header)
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
                BannerSlot(level: session.journeyLevel, width: geometry.size.width, height: reserved)
            }
            .padding(.top, metrics.isCompact ? 0 : 4)
            .onAppear {
                if geometry.size.width > 0 { bannerHeight = reserved }
            }
        }
        .background { backdrop }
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
                if app.overlay == nil, session.report == nil { app.go(.pause) }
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
                    Text(economy.coins.formatted())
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
        guard app.overlay == nil, session.report == nil, !(board?.isSniffing ?? false) else { return }
        app.services.audio.play(.button, volume: 0.6)
        app.services.haptics.tap()
        app.go(.shop)
    }

    private func begin() {
        let director = app.services.director
        session.onMove = { [weak director] in director?.notePlay() }
        director.notePlay()
        app.services.haptics.prepare()
        app.services.analytics.log(.levelStarted(mode: session.mode.rawValue, level: session.level))
    }

    /// The board is made. Shows the twist card the first time a twist appears (650 ms later, as the prototype).
    private func boardIsReady(_ model: BoardModel) {
        board = model
        guard case .journey(let level) = target,
              let intro = app.record(level: level)?.intro, intro != "home",
              !app.progress.seenIntros.contains(intro) else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard app.overlay == nil, case .play(let open) = app.current, open == target else { return }
            app.services.audio.play(.popup, volume: 0.8)
            app.go(.twist(TwistIntro(key: intro, level: level)))
        }
    }

    private func handle(_ report: PlaySession.Report) async {
        switch report {
        case .won(let stars, _):
            // The board already played the win sound and the success vibration during its celebration.
            app.services.analytics.log(.levelWon(
                mode: session.mode.rawValue, level: session.level, stars: stars, seconds: session.secondsPlayed))
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let model = board else { return }
            var result = await app.finishWin(target, level: model.level, stars: stars, heartsLeft: model.state.hearts)
            result.cast = model.cast
            app.services.audio.play(.popup, volume: 0.8)
            app.go(.win(result))
        case .failed:
            app.services.audio.play(.fail)
            app.services.haptics.mistake()
            app.go(.fail)
        }
    }
}
