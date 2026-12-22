import SwiftUI

/// 01 Splash. Logo, tagline, three neighbors, loading bar. 1.7 s, then onboarding or home. Never an ad here.
struct SplashScreen: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var loaded = 0.0
    @State private var hogsIn = false

    var body: some View {
        ZStack {
            SceneBackground(asset: "scene_grandma")
            GeometryReader { space in
                let width = space.size.width
                VStack(spacing: 0) {
                    Spacer(minLength: 12)
                    Image("logo")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: min(360, width - 40), maxHeight: space.size.height * 0.24)
                        .accessibilityLabel(app.text("app.name"))
                        .accessibilityAddTraits(.isHeader)
                    Text(app.text("app.tagline"))
                        .font(theme.font(.display, size: theme.typeSize("h3")))
                        .foregroundStyle(theme.paint("white"))
                        .shadow(color: theme.paint("ink").opacity(0.9), radius: 0, x: 0, y: 2)
                        .shadow(color: theme.paint("ink").opacity(0.5), radius: 3)
                        .multilineTextAlignment(.center)
                        .padding(.top, 6)
                        .padding(.horizontal, 24)
                    Spacer(minLength: 8)
                    hogs(width: width)
                        .frame(maxHeight: space.size.height * 0.36)
                    Spacer(minLength: 8)
                    loading(width: width)
                        .padding(.bottom, 12)
                }
                .frame(width: width, height: space.size.height)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .task {
            withAnimation(.easeInOut(duration: 1.5)) { loaded = 1 }
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.6).delay(0.15)) {
                hogsIn = true
            }
            try? await Task.sleep(nanoseconds: 1_700_000_000)
            guard app.current == .splash else { return }
            #if DEBUG
            if ScreenTour.isOn || SplashScreen.openShot(app) { return }
            #endif
            app.reset(to: app.tutorialDone ? .home : .onboarding)
        }
    }

    private func hogs(width: CGFloat) -> some View {
        let big = min(220, width * 0.5)
        return ZStack(alignment: .bottom) {
            HStack(alignment: .bottom) {
                Image("hog_granny_idle").resizable().scaledToFit().frame(width: big * 0.62)
                Spacer()
                Image("hog_fern_idle").resizable().scaledToFit().frame(width: big * 0.62)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, big * 0.3)
            Image("hog_bramble_hello").resizable().scaledToFit().frame(width: big)
        }
        .frame(maxWidth: 440)
        .scaleEffect(hogsIn || reduceMotion ? 1 : 0.6, anchor: .bottom)
        .opacity(hogsIn ? 1 : 0)
        .accessibilityHidden(true)
    }

    private func loading(width: CGFloat) -> some View {
        VStack(spacing: 8) {
            SpikyProgressBar(value: loaded, tone: .green, height: 18)
                .frame(width: min(300, width * 0.6))
            Text(app.text("splash.loading"))
                .font(theme.font(.display, size: theme.typeSize("h3")))
                .foregroundStyle(theme.paint("white"))
                .shadow(color: theme.paint("greenDeep"), radius: 0, x: 0, y: 2)
                .shadow(color: theme.paint("ink").opacity(0.5), radius: 3)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
extension SplashScreen {
    /// Debug builds only, for screenshots on CI: `-preview -shot home|path|win|fail|pause|rules|twist|onboarding`.
    /// Uses the throw-away save of `-preview` and gives it some progress first.
    @MainActor
    static func openShot(_ app: AppModel) -> Bool {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-shot"), index + 1 < arguments.count,
              arguments.contains("-preview") else { return false }
        let shot = arguments[index + 1]
        if shot == "onboarding" {
            app.reset(to: .onboarding)
            return true
        }
        app.finishTutorial()
        app.services.save.update { data in
            data.highestLevelFinished = 36
            for level in 1...36 { data.stars[level] = level % 5 == 0 ? 2 : 3 }
        }
        app.updateProgress { $0.seeds = 60 }
        app.services.economy.addCoins(1_240, source: "shot")
        app.reset(to: .home)
        switch shot {
        case "path":
            app.go(.gardenPath(chapter: 1))
        case "win":
            app.go(.play(.journey(level: 12)))
            app.go(.win(WinResult(target: .journey(level: 12), stars: 3, coins: 25, seeds: 11)))
        case "fail":
            app.go(.play(.journey(level: 37)))
            app.go(.fail)
        case "pause":
            app.go(.play(.journey(level: 37)))
            app.go(.pause)
        case "rules":
            app.go(.howToPlay)
        case "twist":
            app.go(.play(.journey(level: 151)))
            app.go(.twist(TwistIntro(key: "hose", level: 151)))
        default:
            break
        }
        return true
    }
}
#endif
