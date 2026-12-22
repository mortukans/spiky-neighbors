import SwiftUI

/// 05 Home. Logo, Coins, streak, settings, neighbors, No-ads sign, gift, chapter progress, Play, four tiles.
/// The eye goes logo, hedgehogs, Play; everything else is quieter. "Continue" resumes `SpikyProgress.openBoard`.
struct HomeScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme

    var body: some View {
        let level = app.nextLevel
        let chapter = Chapter(level: level)
        ZStack {
            SceneBackground(asset: "scene_\(chapter.assetName)")
            GeometryReader { space in
                let isShort = space.size.height < 700
                VStack(spacing: 0) {
                    topBar
                        .padding(.top, 4)
                    Image("logo")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 360, maxHeight: space.size.height * (isShort ? 0.15 : 0.19))
                        .padding(.top, 2)
                        .accessibilityLabel(app.text("app.name"))
                        .accessibilityAddTraits(.isHeader)
                    HomeNeighbors(
                        showsNoAds: !store.isAdFree,
                        giftReady: economy.isDailyGiftReady()
                    )
                    .frame(maxHeight: .infinity)
                    VStack(spacing: isShort ? 8 : 12) {
                        if let resume = resumeOther {
                            resumeChip(resume)
                        }
                        chapterCard(level: level, chapter: chapter)
                        playButton(level: level, isShort: isShort)
                        HomeTiles(isShort: isShort, dailyDone: economy.isDailyDone())
                    }
                    .padding(.bottom, 6)
                }
                .padding(.horizontal, theme.space("screen"))
                .frame(width: space.size.width, height: space.size.height)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: Top

    private var topBar: some View {
        HStack(spacing: 10) {
            CoinPill(amount: economy.coins) { app.go(.shop) }
            Spacer(minLength: 4)
            CountPill(asset: "seed", amount: app.progress.seeds, label: "\(app.progress.seeds.spikyFormatted) \(app.text("win.seeds"))")
            let streak = economy.currentStreak()
            if streak > 0 {
                CountPill(asset: "can", amount: streak, label: app.text("home.streak", ["n": String(streak)]))
            }
            SpikyIconButton(systemImage: "gearshape.fill", label: app.text("settings.title"), size: 50) {
                app.go(.settings)
            }
        }
    }

    // MARK: Progress and Play

    private func chapterCard(level: Int, chapter: Chapter) -> some View {
        let done = app.levels.count > 0 && app.services.save.data.highestLevelFinished >= app.levels.count
            ? Chapter.levelsPerChapter
            : (level - 1) % Chapter.levelsPerChapter
        let name = app.text("chapter.\(chapter.rawValue)")
        let progress = app.text("home.progress", ["a": String(done)])
        return Button {
            app.go(.gardenPath(chapter: chapter.rawValue))
        } label: {
            HStack(spacing: 12) {
                Text(name)
                    .font(theme.font(.display, size: theme.typeSize("h3")))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)
                SpikyProgressBar(value: Double(done) / Double(Chapter.levelsPerChapter), height: 16)
                    .frame(minWidth: 50)
                Text(progress)
                    .font(theme.font(.display, size: theme.typeSize("h3") - 2))
                    .foregroundStyle(theme.paint("inkSoft"))
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "chevron.right")
                    .font(.system(size: 18, weight: .black))
                    .foregroundStyle(theme.paint("inkSoft"))
            }
            .foregroundStyle(theme.paint("ink"))
        }
        .buttonStyle(SpikyButtonStyle(tone: .paper, height: 54, fontSize: theme.typeSize("h3")))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(app.text("map.title")), \(name), \(progress)")
        .accessibilityAddTraits(.isButton)
    }

    private func playButton(level: Int, isShort: Bool) -> some View {
        let record = app.record(level: level)
        let isHard = record?.isHard ?? false
        let resumesJourney: Bool
        if let saved = app.progress.openBoard, saved.kind == .journey, saved.number == level {
            resumesJourney = true
        } else {
            resumesJourney = false
        }
        var subtitle = app.text("home.level", ["n": String(level)])
        if isHard { subtitle += " · " + app.text("common.hard") }
        return Button {
            app.go(.play(.journey(level: level)))
        } label: {
            SpikyButtonLabel(
                title: resumesJourney ? app.text("common.continue") : app.text("home.play"),
                subtitle: subtitle
            )
        }
        .buttonStyle(SpikyButtonStyle(tone: isHard ? .coral : .green, height: isShort ? 74 : 86, fontSize: isShort ? 32 : 38))
    }

    // MARK: Continue

    /// A half-finished Daily Garden of today or Quick Game garden. A journey board resumes through Play.
    private var resumeOther: (route: AppRoute, title: String)? {
        guard let saved = app.progress.openBoard else { return nil }
        switch saved.kind {
        case .journey:
            if saved.number == app.nextLevel { return nil }
            guard saved.number >= 1, saved.number <= app.nextLevel else { return nil }
            return (.play(.journey(level: saved.number)), app.text("home.level", ["n": String(saved.number)]))
        case .daily:
            let today = DayClock.seed(for: Date())
            guard UInt32(clamping: saved.number) == today else { return nil }
            return (.play(.daily(seed: today)), app.text("home.daily"))
        case .quick:
            let run = QuickRun(
                size: saved.board.n,
                difficulty: .medium,
                twoPerRow: saved.board.k > 1,
                garden: saved.garden,
                hearts: saved.hearts,
                seed: UInt32(clamping: saved.number)
            )
            return (.play(.quick(run)), app.text("quick.run", ["n": String(saved.garden)]))
        }
    }

    private func resumeChip(_ resume: (route: AppRoute, title: String)) -> some View {
        Button {
            app.go(resume.route)
        } label: {
            SpikyButtonLabel(title: app.text("common.continue") + ": " + resume.title, systemImage: "play.fill")
        }
        .buttonStyle(SpikyButtonStyle(tone: .honey, height: 48, fontSize: 19))
    }
}
