import SwiftUI

/// 06 Garden Path. 50 stepping stones of one chapter, stars, red stones for hard levels, arrows to other chapters.
/// You always see the current level, what comes next and how far the next garden is. Opens scrolled to the
/// current stone; the arrows switch between the six chapters (later ones show the lock until they open).
struct GardenPathScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy
    @Environment(\.theme) private var theme
    /// 1 to 6.
    let chapter: Int

    @State private var shown: Int

    init(chapter: Int) {
        self.chapter = chapter
        _shown = State(initialValue: min(6, max(1, chapter)))
    }

    private var world: Chapter {
        return Chapter(rawValue: shown) ?? .grandma
    }

    /// Level 1 of a chapter is open once the last level of the chapter before is finished.
    private var isOpen: Bool {
        return app.services.save.data.highestLevelFinished >= (shown - 1) * Chapter.levelsPerChapter
    }

    var body: some View {
        ZStack(alignment: .top) {
            theme.world(world, "ground").ignoresSafeArea()
            GeometryReader { space in
                PathMap(chapter: world, width: space.size.width, isOpen: isOpen)
                    .id(shown)
            }
            .ignoresSafeArea(edges: .bottom)
            header
            if !isOpen {
                lockedCard
                    .frame(maxHeight: .infinity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 6) {
            HStack {
                SpikyIconButton(systemImage: "chevron.left", label: app.text("common.back"), size: 50) {
                    app.back()
                }
                Spacer()
                CoinPill(amount: economy.coins) { app.go(.shop) }
            }
            HStack(spacing: 8) {
                SpikyIconButton(systemImage: "chevron.left", label: app.text("chapter.\(max(1, shown - 1))"), size: 46) {
                    switchTo(shown - 1)
                }
                .disabled(shown <= 1)
                WoodSign(title: app.text("chapter.\(shown)"), fontSize: theme.typeSize("h3") + 2, isCompact: true)
                    .frame(maxWidth: .infinity)
                SpikyIconButton(systemImage: "chevron.right", label: app.text("chapter.\(min(6, shown + 1))"), size: 46) {
                    switchTo(shown + 1)
                }
                .disabled(shown >= 6)
            }
            starCount
        }
        .padding(.horizontal, theme.space("screen"))
        .padding(.top, 4)
    }

    private var starCount: some View {
        let first = (shown - 1) * Chapter.levelsPerChapter + 1
        let total = (first..<(first + Chapter.levelsPerChapter)).reduce(0) { $0 + app.stars(level: $1) }
        let text = app.text("map.stars", ["a": String(total), "b": String(Chapter.levelsPerChapter * 3)])
        return SpikyPill {
            Image("star_won").resizable().scaledToFit().frame(width: 26, height: 26)
            Text(text)
                .font(theme.font(.display, size: theme.typeSize("h3")))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    private func switchTo(_ number: Int) {
        let next = min(6, max(1, number))
        guard next != shown else { return }
        withAnimation(.easeInOut(duration: theme.seconds("screen"))) { shown = next }
    }

    private var lockedCard: some View {
        let before = app.text("chapter.\(max(1, shown - 1))")
        return SpikyPanel(title: nil) {
            Image("lock").resizable().scaledToFit().frame(width: 64, height: 64).accessibilityHidden(true)
            Text(app.text("map.locked", ["chapter": before]))
                .font(theme.font(.bodyBold, size: theme.typeSize("body") + 2))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 320)
        .padding(.horizontal, 24)
    }
}

/// The scrolling picture: map tiles, the winding path, decor and the 50 stones. Port of SCREENS.map in ui.js.
private struct PathMap: View {
    let chapter: Chapter
    let width: CGFloat
    let isOpen: Bool

    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    private let count = Chapter.levelsPerChapter
    private let step: CGFloat = 76

    private var height: CGFloat { return CGFloat(count) * step + 250 }

    private func point(_ index: Int) -> CGPoint {
        return CGPoint(
            x: width / 2 + sin(CGFloat(index) * 0.72) * (width / 2 - 74),
            y: height - 150 - CGFloat(index) * step
        )
    }

    private var firstLevel: Int { return (chapter.rawValue - 1) * count + 1 }

    /// The stone to scroll to: the current level, or the first one.
    private var focusLevel: Int {
        let next = app.nextLevel
        if next >= firstLevel && next < firstLevel + count { return next }
        return next >= firstLevel + count ? firstLevel + count - 1 : firstLevel
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                ZStack(alignment: .topLeading) {
                    tiles
                    road
                    decor
                    ForEach(0..<count, id: \.self) { index in
                        let level = firstLevel + index
                        if level <= max(1, app.levels.count) {
                            StoneView(level: level, isChapterOpen: isOpen, meOnRight: point(index).x < width / 2)
                                .position(point(index))
                        }
                    }
                    stops
                }
                .frame(width: width, height: height)
            }
            .defaultScrollAnchor(.bottom)
            .onAppear {
                DispatchQueue.main.async {
                    proxy.scrollTo(Self.stop(focusLevel), anchor: UnitPoint(x: 0.5, y: 0.55))
                }
            }
        }
    }

    /// Invisible rows, one per stone, to scroll to. A view placed with `.position` fills the whole map, so the stones
    /// themselves cannot be scroll targets: the path always opened in its middle.
    private var stops: some View {
        VStack(spacing: 0) {
            ForEach((0..<count).reversed(), id: \.self) { index in
                Color.clear
                    .frame(width: 1, height: step)
                    .id(Self.stop(firstLevel + index))
            }
        }
        .padding(.top, point(count - 1).y - step / 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func stop(_ level: Int) -> String {
        return "stop.\(level)"
    }

    private var tiles: some View {
        let tileHeight = width * 2
        let pieces = Int((height / tileHeight).rounded(.up))
        return VStack(spacing: 0) {
            ForEach(0..<pieces, id: \.self) { index in
                Image("map_\(chapter.assetName)")
                    .resizable()
                    .frame(width: width, height: tileHeight)
                    .scaleEffect(x: 1, y: index.isMultiple(of: 2) ? 1 : -1)
            }
        }
        .frame(width: width, height: height, alignment: .top)
        .clipped()
        .accessibilityHidden(true)
    }

    private var road: some View {
        let path = Path { path in
            path.move(to: point(0))
            for index in 1..<count {
                let from = point(index - 1)
                let to = point(index)
                path.addCurve(
                    to: to,
                    control1: CGPoint(x: from.x, y: from.y - step / 2),
                    control2: CGPoint(x: to.x, y: to.y + step / 2)
                )
            }
        }
        return ZStack {
            path.stroke(theme.paint("paperEdge"), style: StrokeStyle(lineWidth: 50, lineCap: .round, lineJoin: .round))
                .offset(y: 4)
            path.stroke(theme.paint("paper2"), style: StrokeStyle(lineWidth: 44, lineCap: .round, lineJoin: .round))
            path.stroke(theme.paint("white").opacity(0.7), style: StrokeStyle(lineWidth: 7, lineCap: .round, dash: [1, 24]))
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }

    private var decor: some View {
        let sets: [Chapter: [String]] = [
            .grandma: ["decor_birdbath", "can", "decor_swing", "basket", "decor_gnome", "decor_beehive"],
            .pumpkin: ["decor_windmill", "basket", "plant_pumpkin", "signpost", "plant_mushroom", "decor_beehive"],
            .winter: ["gift", "decor_lantern", "decor_birdbath", "gift", "decor_mushhouse", "decor_lantern"],
            .zen: ["decor_lantern", "pond", "plant_tulip", "decor_bench", "plant_moss", "pond"],
            .rooftop: ["decor_bench", "can", "decor_beehive", "plant_sunflower", "basket", "decor_windmill"],
            .moonlight: ["decor_mushhouse", "decor_lantern", "pond", "decor_swing", "plant_mushroom", "decor_bench"]
        ]
        let items = sets[chapter] ?? []
        let cast = Neighbor.allCases.filter { $0.seedsNeeded != nil }
        return ZStack(alignment: .topLeading) {
            ForEach(0..<25, id: \.self) { index in
                let y = height - 230 - CGFloat(index) * 150
                let nearest = Int(((height - 150 - y) / step).rounded())
                let onLeft = point(min(count - 1, max(0, nearest))).x >= width / 2
                let isHog = index % 4 == 2
                let asset = isHog
                    ? cast[(index * 3 + chapter.rawValue) % cast.count].assetName(.idle)
                    : (items.isEmpty ? "basket" : items[index % items.count])
                let size: CGFloat = isHog ? 84 : 70
                Image(asset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .position(x: onLeft ? 10 + size / 2 : width - 10 - size / 2, y: y)
            }
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One stepping stone: done (green with stars), now (honey, pulsing, the favourite next to it), later (sand).
/// Hard levels get small thorns and a "Hard" tag, not only a colour (SN-UI-007).
private struct StoneView: View {
    let level: Int
    let isChapterOpen: Bool
    let meOnRight: Bool

    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.spikyCalm) private var reduceMotion
    @State private var pulse = false

    private enum Phase {
        case done, now, later
    }

    private var state: Phase {
        guard isChapterOpen else { return .later }
        if level < app.nextLevel || app.stars(level: level) > 0 { return .done }
        return level == app.nextLevel ? .now : .later
    }

    var body: some View {
        let record = app.record(level: level)
        let isHard = record?.isHard ?? false
        let stars = app.stars(level: level)
        let size: CGFloat = state == .now ? 66 : 60
        let tone: SpikyTone = state == .done ? .green : .honey
        // Closed stones are sand, not white, so the open ones stand out (06_SCREENS/06).
        let isLater = state == .later
        let faceTop = isLater ? SpikyShade.hex(0xECE0CE) : tone.top(theme)
        let faceLow = isLater ? SpikyShade.hex(0xDBCAB4) : tone.face(theme)
        let edge = isLater ? SpikyShade.hex(0xA58E74) : tone.lip(theme)
        return Button(action: open) {
            ZStack {
                if isHard { Thorns(color: theme.paint("coralLip")).frame(width: size + 16, height: size + 16) }
                if state == .now {
                    Circle()
                        .stroke(theme.paint("white").opacity(0.8), lineWidth: 6)
                        .frame(width: size + 14, height: size + 14)
                        .scaleEffect(pulse ? 1.08 : 0.96)
                }
                Circle()
                    .fill(edge)
                    .frame(width: size, height: size)
                    .offset(y: 5)
                Circle()
                    .fill(LinearGradient(colors: [faceTop, faceLow], startPoint: .top, endPoint: .bottom))
                    .frame(width: size, height: size)
                Text(String(level))
                    .font(theme.font(.display, size: 24))
                    .foregroundStyle(numberColor(isHard: isHard))
                    .minimumScaleFactor(0.6)
            }
            .frame(width: size + 16, height: size + 16)
            .overlay(alignment: .bottom) {
                if stars > 0 {
                    StarRow(stars: stars, size: 20, spacing: 0)
                        .offset(y: 14)
                }
            }
            .overlay(alignment: .top) {
                if isHard && state != .done {
                    Text(app.text("common.hard"))
                        .font(theme.font(.display, size: 13))
                        .foregroundStyle(theme.paint("white"))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(theme.paint("coralLip")))
                        .offset(y: -6)
                }
            }
            .overlay(alignment: meOnRight ? .trailing : .leading) {
                if state == .now {
                    Image(app.frontNeighbor.assetName(.idle))
                        .resizable()
                        .scaledToFit()
                        .frame(width: 70, height: 70)
                        .offset(x: meOnRight ? 64 : -64)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label(isHard: isHard, stars: stars))
        .onAppear {
            guard state == .now, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true }
        }
    }

    private func numberColor(isHard: Bool) -> Color {
        switch state {
        case .done: return theme.paint("white")
        case .now: return theme.paint("ink")
        case .later: return isHard ? theme.paint("coralLip") : theme.paint("inkSoft")
        }
    }

    private func label(isHard: Bool, stars: Int) -> String {
        var parts = [app.text("common.level", ["n": String(level)])]
        if isHard { parts.append(app.text("common.hard")) }
        switch state {
        case .done: parts.append("\(stars) / 3")
        case .now: parts.append(app.text("home.play"))
        case .later: parts.append(app.text("map.a11y.locked"))
        }
        return parts.joined(separator: ", ")
    }

    private func open() {
        guard state != .later else {
            app.services.haptics.tick()
            return
        }
        SpikyFeedback.tap(app.services)
        app.go(.play(.journey(level: level)))
    }
}

/// Short blunt thorns around a hard stone.
private struct Thorns: View {
    let color: Color

    var body: some View {
        GeometryReader { space in
            let radius = min(space.size.width, space.size.height) / 2
            ZStack {
                ForEach(0..<12, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: 7, height: 14)
                        .offset(y: -radius + 7)
                        .rotationEffect(.degrees(Double(index) * 30))
                }
            }
            .frame(width: space.size.width, height: space.size.height)
        }
        .accessibilityHidden(true)
    }
}
