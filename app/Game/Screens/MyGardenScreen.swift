import SwiftUI

/// 23 and 24 My Garden: the neighbors who moved in, and decor for Coins.
/// Neighbors move in by seeds (Neighbor.seedsNeeded: Snooze, the sixth, at 220). Tap one on the lawn and it hops
/// and says its line; tap a card for the neighbor card. Decor is bought with Coins and then stands in the garden.
struct MyGardenScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    @Environment(\.spikyCalm) private var reduceMotion
    let tab: GardenTab

    @State private var hopping: Neighbor?
    @State private var speaker: Neighbor?
    @State private var line = ""
    @State private var note: String?
    @State private var lineTask: Task<Void, Never>?

    init(tab: GardenTab) {
        self.tab = tab
    }

    var body: some View {
        GeometryReader { geometry in
            // The picture and the lawn use the whole screen, also under the status bar, so everybody stands on the grass.
            let insets = geometry.safeAreaInsets
            let screen = CGSize(width: geometry.size.width, height: geometry.size.height + insets.top + insets.bottom)
            let sheetHeight: CGFloat = 284 + (note == nil ? 0 : 28)
            ZStack(alignment: .top) {
                lawn(screen: screen, sheetTop: screen.height - insets.bottom - sheetHeight)
                    .frame(width: screen.width, height: screen.height)
                    .offset(y: -insets.top)
                VStack(spacing: 0) {
                    MetaTopBar(title: app.text("garden.title"))
                    Spacer(minLength: 0)
                    sheet
                        .frame(height: sheetHeight)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
        .background { SceneBackground(asset: "scene_garden") }
        .metaAnnounce(note)
        .onDisappear { lineTask?.cancel() }
    }

    private var seeds: Int { app.progress.seeds }

    private var movedIn: [Neighbor] {
        return Neighbor.movedIn(seeds: seeds, hasPass: store.isPass)
    }

    private var isCalm: Bool {
        return reduceMotion || app.progress.lessMotion
    }

    // MARK: Lawn

    /// Everybody who moved in and the decor that is owned, drawn back to front.
    private func lawn(screen: CGSize, sheetTop: CGFloat) -> some View {
        let field = Lawn(screen: screen, sheetTop: sheetTop)
        return ZStack(alignment: .topLeading) {
            ForEach(lawnThings) { thing in
                lawnView(thing, on: field)
            }
            if let speaker = speaker, let index = movedIn.firstIndex(of: speaker), index < GardenCatalog.spots.count {
                let spot = GardenCatalog.spots[index]
                let height = field.neighborWidth * CGFloat(GardenCatalog.neighborScale(y: spot.y))
                MetaBubble(text: line)
                    .frame(maxWidth: min(240, screen.width * 0.6))
                    .position(
                        x: min(max(screen.width * CGFloat(spot.x), 124), screen.width - 124),
                        y: field.y(spot.y) - height - 26
                    )
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: screen.width, height: screen.height)
    }

    /// Where things stand. The spots are fractions of the prototype's screen, which shows the whole picture; on a
    /// wider phone the picture is cropped and the sheet starts higher, so the feet are spread between the same line in
    /// the picture (0.31, behind the fence) and the top of the sheet.
    private struct Lawn {
        let screen: CGSize
        let sheetTop: CGFloat

        func y(_ spot: Double) -> CGFloat {
            // SceneBackground fills the width and centres the picture, so the prototype's screen is centred on this one.
            let prototypeHeight = screen.width * 852 / 393
            let first = 0.31 * prototypeHeight + (screen.height - prototypeHeight) / 2
            let last = sheetTop - 12
            let part = CGFloat((spot - 0.31) / (0.645 - 0.31))
            return first + (last - first) * part
        }

        /// 112 and 104 pt on the prototype's 393 pt screen, smaller where the lawn is short.
        var neighborWidth: CGFloat { return unit * 0.285 }
        var decorWidth: CGFloat { return unit * 0.265 }

        private var unit: CGFloat { return min(screen.width, (sheetTop - y(0.31)) * 1.38) }
    }

    private struct LawnThing: Identifiable {
        let id: String
        let neighbor: Neighbor?
        let decor: Decor?
        let x: Double
        let y: Double
    }

    private var lawnThings: [LawnThing] {
        var things: [LawnThing] = []
        for (index, neighbor) in movedIn.enumerated() where index < GardenCatalog.spots.count {
            let spot = GardenCatalog.spots[index]
            things.append(LawnThing(id: "n." + neighbor.rawValue, neighbor: neighbor, decor: nil, x: spot.x, y: spot.y))
        }
        for decor in app.progress.decor {
            let spot = GardenCatalog.spot(of: decor)
            // Decor stands a little behind a neighbor at the same height (ui.js sorts it 3 % higher).
            things.append(LawnThing(id: "d." + decor.rawValue, neighbor: nil, decor: decor, x: spot.x, y: spot.y - 0.03))
        }
        return things.sorted { $0.y < $1.y }
    }

    @ViewBuilder
    private func lawnView(_ thing: LawnThing, on field: Lawn) -> some View {
        let x = field.screen.width * CGFloat(thing.x)
        if let neighbor = thing.neighbor {
            let width = field.neighborWidth * CGFloat(GardenCatalog.neighborScale(y: thing.y))
            Button {
                pet(neighbor)
            } label: {
                Image(hopping == neighbor ? neighbor.assetName(.happy) : neighbor.assetName(.idle))
                    .resizable().scaledToFit()
                    .frame(width: width, height: width)
                    .shadow(color: .black.opacity(0.28), radius: 3, y: 6)
                    .offset(y: hopping == neighbor && !isCalm ? -width * 0.22 : 0)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .position(x: x, y: field.y(thing.y) - width * 0.32)
            .accessibilityLabel(app.text(neighbor.nameKey))
            .accessibilityHint(app.text(neighbor.lineKey))
        } else if let decor = thing.decor {
            // `thing.y` is 3 % higher than the spot, only for the drawing order.
            let y = thing.y + 0.03
            let width = field.decorWidth * CGFloat(GardenCatalog.decorScale(y: y))
            Image(decor.assetName).resizable().scaledToFit()
                .frame(width: width, height: width)
                .shadow(color: .black.opacity(0.28), radius: 3, y: 6)
                .position(x: x, y: field.y(y) - width * 0.4)
                .accessibilityLabel(app.text(decor.nameKey))
                .allowsHitTesting(false)
        }
    }

    private func pet(_ neighbor: Neighbor) {
        app.services.audio.play(SoundName("snuffle"))
        app.services.haptics.tap()
        lineTask?.cancel()
        let text = app.text(neighbor.lineKey)
        withAnimation(isCalm ? .easeOut(duration: 0.15) : .spring(response: 0.22, dampingFraction: 0.45)) {
            hopping = neighbor
            speaker = neighbor
            line = text
        }
        UIAccessibility.post(notification: .announcement, argument: text)
        lineTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { hopping = nil }
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { speaker = nil }
        }
    }

    // MARK: Sheet

    private var sheet: some View {
        let palette = MetaPalette(theme: theme)
        return VStack(spacing: 12) {
            tabs
            if tab == .neighbors {
                progressRow
                neighborCards
            } else {
                decorCards
            }
            if let note = note {
                MetaNote(text: note)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 14)
        .padding(.horizontal, palette.side)
        .frame(maxWidth: .infinity)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: palette.panelRadius, topTrailingRadius: palette.panelRadius, style: .continuous)
                .fill(LinearGradient(colors: [palette.paper, palette.paper2], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) {
                    UnevenRoundedRectangle(topLeadingRadius: palette.panelRadius, topTrailingRadius: palette.panelRadius, style: .continuous)
                        .stroke(SpikyShade.paperTop, lineWidth: 4)
                }
                .shadow(color: .black.opacity(0.25), radius: 10, y: -5)
                .ignoresSafeArea(edges: .bottom)
        )
        // The sheet has a fixed height: with larger text the seeds line and the names were cut (R02).
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var tabs: some View {
        let palette = MetaPalette(theme: theme)
        return HStack(spacing: 4) {
            ForEach(GardenTab.allCases, id: \.self) { item in
                let isOn = item == tab
                Button {
                    guard item != tab else { return }
                    SpikyFeedback.press()
                    app.replace(with: .myGarden(item))
                } label: {
                    Text(app.text(item == .neighbors ? "garden.neighbors" : "garden.decor"))
                        .font(theme.font(.display, size: 20))
                        .foregroundStyle(isOn ? palette.ink : palette.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(SegmentFace(isOn: isOn))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .background(SegmentTrack())
    }

    private var progressRow: some View {
        let palette = MetaPalette(theme: theme)
        let next = GardenCatalog.nextProgress(seeds: seeds)
        let text = next.next == nil ? app.text("garden.all") : app.text(next.seedsLeft == 1 ? "garden.next.one" : "garden.next", ["n": next.seedsLeft.formatted()])
        return HStack(spacing: 10) {
            Image("seed").resizable().scaledToFit().frame(width: 30, height: 30).accessibilityHidden(true)
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.paperEdge.opacity(0.6))
                    Capsule().fill(palette.color("green", .accent))
                        .frame(width: max(14, bar.size.width * CGFloat(next.fraction)))
                }
            }
            .frame(width: 110, height: 16)
            .accessibilityHidden(true)
            Text(text)
                .font(theme.font(.display, size: 17))
                .foregroundStyle(palette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var neighborCards: some View {
        let met = (app.services.save.value(MetaProgress.self, key: MetaProgress.key) ?? MetaProgress()).met
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Neighbor.allCases, id: \.self) { neighbor in
                    let status = GardenCatalog.status(of: neighbor, seeds: seeds, hasPass: store.isPass)
                    GardenNeighborCard(
                        neighbor: neighbor,
                        status: status,
                        isNew: status == .movedIn && !met.contains(neighbor)
                    ) {
                        SpikyFeedback.press()
                        app.go(.neighborCard(neighbor))
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .scrollClipDisabled()
    }

    private var decorCards: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Decor.allCases, id: \.self) { decor in
                    GardenDecorCard(
                        decor: decor,
                        check: GardenCatalog.check(decor, owned: app.progress.decor, coins: economy.coins)
                    ) {
                        buy(decor)
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .scrollClipDisabled()
    }

    private func buy(_ decor: Decor) {
        switch GardenCatalog.check(decor, owned: app.progress.decor, coins: economy.coins) {
        case .owned:
            return
        case .needsCoins:
            app.services.haptics.mistake()
            note = app.text("shop.notenough")
        case .canBuy:
            guard economy.spendCoins(decor.price, item: "decor_\(decor.rawValue)") else { return }
            app.updateProgress { progress in
                if !progress.decor.contains(decor) { progress.decor.append(decor) }
            }
            app.services.audio.play(.unlock)
            app.services.haptics.success()
            app.services.analytics.log(.custom(name: "decor_buy", params: ["id": decor.rawValue]))
            note = app.text("garden.placed") + ": " + app.text(decor.nameKey)
        }
    }
}

/// The face of a card in the sheet (.hc in style.css): green for somebody who moved in, sand while locked, lilac for
/// the pass, cream for decor.
private struct GardenCardFace: View {
    enum Tone { case home, locked, pass, decor }
    let tone: Tone

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let colors: (UInt32, UInt32, UInt32)
        switch tone {
        case .home: colors = (0xE7F6CB, 0xC4E59C, 0x8FB968)
        case .locked: colors = (0xF3E6D2, 0xDCC6A6, 0xB39670)
        case .pass: colors = (0xEADCFF, 0xC7ABFF, 0x8E6BD0)
        case .decor: colors = (0xFFFDF6, 0xF6DDB2, 0xCFA46E)
        }
        return shape
            .fill(LinearGradient(colors: [SpikyShade.hex(colors.0), SpikyShade.hex(colors.1)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.inset(by: 1.5).stroke(SpikyShade.paperTop, lineWidth: 3))
            .background(shape.fill(SpikyShade.hex(colors.2)).offset(y: 4))
    }
}

/// One neighbor in the sheet: picture and name, or a lock with the seeds, or a crown for the pass.
private struct GardenNeighborCard: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    let neighbor: Neighbor
    let status: GardenCatalog.Status
    let isNew: Bool
    let action: () -> Void

    var body: some View {
        let palette = MetaPalette(theme: theme)
        let isHome = status == .movedIn
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(neighbor.assetName(.idle)).resizable().scaledToFit()
                        .frame(width: 84, height: 84)
                        .saturation(isHome ? 1 : 0)
                        .opacity(isHome ? 1 : 0.55)
                    if case .locked = status {
                        Image("lock").resizable().scaledToFit().frame(width: 28, height: 28)
                    } else if status == .pass {
                        Image("crown").resizable().scaledToFit().frame(width: 30, height: 30)
                    } else if isNew {
                        Text(app.text("garden.new"))
                            .font(theme.font(.display, size: 13))
                            .foregroundStyle(palette.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(palette.color("coral", .danger)))
                    }
                }
                Text(caption)
                    .font(theme.font(.display, size: 15))
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
                    .frame(height: 40)
            }
            .padding(8)
            .frame(width: 118)
            .background(GardenCardFace(tone: isHome ? .home : (status == .pass ? .pass : .locked)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility)
    }

    private var caption: String {
        switch status {
        case .movedIn, .pass: return app.text(neighbor.nameKey)
        case .locked(let seeds): return app.text("garden.lockedshort", ["n": seeds.formatted()])
        }
    }

    private var accessibility: String {
        switch status {
        case .movedIn: return app.text(neighbor.nameKey) + (isNew ? ", " + app.text("garden.new") : "")
        case .pass: return app.text(neighbor.nameKey) + ", " + app.text("garden.pass")
        case .locked(let seeds): return app.text(neighbor.nameKey) + ", " + app.text("garden.locked", ["n": seeds.formatted()])
        }
    }
}

/// One decor piece: picture, name, price button or "In your garden".
private struct GardenDecorCard: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    let decor: Decor
    let check: GardenCatalog.DecorCheck
    let buy: () -> Void

    var body: some View {
        let palette = MetaPalette(theme: theme)
        VStack(spacing: 6) {
            Image(decor.assetName).resizable().scaledToFit().frame(width: 80, height: 80)
                .accessibilityHidden(true)
            Text(app.text(decor.nameKey))
                .font(theme.font(.display, size: 15))
                .foregroundStyle(palette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
                .frame(height: 38)
            if check == .owned {
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .black))
                    .foregroundStyle(palette.white)
                    .frame(width: 44, height: 30)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(palette.color("greenLip", .success)))
                    .frame(minHeight: 44)
                    .accessibilityLabel(app.text("garden.placed"))
            } else {
                Button(action: buy) {
                    HStack(spacing: 4) {
                        Image("coin").resizable().scaledToFit().frame(width: 20, height: 20)
                        Text(decor.price.formatted()).monospacedDigit()
                    }
                }
                .buttonStyle(MetaButtonStyle(theme: theme, tone: .honey, height: 44, fontSize: 17))
                .accessibilityLabel("\(app.text("garden.buy")), \(decor.price) \(app.text("common.coins"))")
            }
        }
        .padding(8)
        .frame(width: 128)
        .background(GardenCardFace(tone: .decor))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.text(decor.nameKey))
    }
}
