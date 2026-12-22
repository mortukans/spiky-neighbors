import SwiftUI

/// 23 and 24 My Garden: the neighbors who moved in, and decor for Coins.
/// Neighbors move in by seeds (Neighbor.seedsNeeded: Snooze, the sixth, at 220). Tap one on the lawn and it hops
/// and says its line; tap a card for the neighbor card. Decor is bought with Coins and then stands in the garden.
struct MyGardenScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        let palette = MetaPalette(theme: theme)
        GeometryReader { geometry in
            let sheetHeight = min(max(270, geometry.size.height * 0.40), 380)
            VStack(spacing: 0) {
                header
                lawn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                sheet
                    .frame(height: sheetHeight)
            }
        }
        .background {
            Image("scene_garden").resizable().scaledToFill().ignoresSafeArea().accessibilityHidden(true)
        }
        .background(palette.paper.ignoresSafeArea())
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

    // MARK: Top

    private var header: some View {
        HStack(spacing: 10) {
            MetaRoundButton(symbol: "chevron.left", label: app.text("common.back")) { app.back() }
            Spacer(minLength: 0)
            MetaSign(title: app.text("garden.title"))
            Spacer(minLength: 0)
            MetaCoinPill(coins: economy.coins, label: app.text("common.coins")) { app.go(.shop) }
        }
        .padding(.horizontal, MetaPalette(theme: theme).side)
        .padding(.top, 8)
    }

    // MARK: Lawn

    /// Everybody who moved in and the decor that is owned, drawn back to front.
    private var lawn: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let things = lawnThings
            ZStack(alignment: .topLeading) {
                ForEach(things) { thing in
                    lawnView(thing, in: size)
                }
                if let speaker = speaker, let index = movedIn.firstIndex(of: speaker),
                   index < GardenCatalog.spots.count {
                    let spot = GardenCatalog.spots[index]
                    MetaBubble(text: line)
                        .frame(maxWidth: min(240, size.width * 0.6))
                        .position(
                            x: min(max(size.width * CGFloat(spot.x), 120), size.width - 120),
                            y: max(30, size.height * lawnY(spot.y) - size.width * 0.24)
                        )
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
            }
        }
        .clipped()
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

    /// The spots are percent of the full prototype screen; the lawn here starts below the header and ends above the
    /// sheet, so y is stretched from the 0.28...0.70 band of the prototype to the whole lawn.
    private func lawnY(_ y: Double) -> CGFloat {
        return CGFloat(min(0.95, max(0.12, (y - 0.24) / 0.46)))
    }

    @ViewBuilder
    private func lawnView(_ thing: LawnThing, in size: CGSize) -> some View {
        let unit = min(size.width, size.height * 0.9)
        if let neighbor = thing.neighbor {
            let scale = CGFloat(GardenCatalog.neighborScale(y: thing.y))
            let width = unit * 0.23 * scale
            Button {
                pet(neighbor)
            } label: {
                Image(hopping == neighbor ? neighbor.assetName(.happy) : neighbor.assetName(.idle))
                    .resizable().scaledToFit()
                    .frame(width: width, height: width)
                    .offset(y: hopping == neighbor && !isCalm ? -width * 0.22 : 0)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .position(x: size.width * CGFloat(thing.x), y: size.height * lawnY(thing.y) - width / 2)
            .accessibilityLabel(app.text(neighbor.nameKey))
            .accessibilityHint(app.text(neighbor.lineKey))
        } else if let decor = thing.decor {
            let scale = CGFloat(GardenCatalog.decorScale(y: thing.y))
            let width = unit * 0.2 * scale
            Image(decor.assetName).resizable().scaledToFit()
                .frame(width: width, height: width)
                .position(x: size.width * CGFloat(thing.x), y: size.height * lawnY(thing.y) - width / 2)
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
                .fill(palette.paper)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var tabs: some View {
        let palette = MetaPalette(theme: theme)
        return HStack(spacing: 4) {
            ForEach(GardenTab.allCases, id: \.self) { item in
                let isOn = item == tab
                Button {
                    guard item != tab else { return }
                    app.services.haptics.tap()
                    app.replace(with: .myGarden(item))
                } label: {
                    Text(app.text(item == .neighbors ? "garden.neighbors" : "garden.decor"))
                        .font(theme.font(.display, size: 20))
                        .foregroundStyle(isOn ? palette.ink : palette.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Capsule().fill(isOn ? palette.color("honey", .accent) : Color.clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(palette.woodDark))
    }

    private var progressRow: some View {
        let palette = MetaPalette(theme: theme)
        let next = GardenCatalog.nextProgress(seeds: seeds)
        let text = next.next == nil ? app.text("garden.all") : app.text("garden.next", ["n": next.seedsLeft.formatted()])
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
                        app.services.haptics.tap()
                        app.go(.neighborCard(neighbor))
                    }
                }
            }
            .padding(.vertical, 4)
        }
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
        let shape = RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous)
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
            .background(shape.fill(isHome ? palette.color("greenHi", .success).opacity(0.3) : palette.paper2))
            .overlay(shape.strokeBorder(palette.paperEdge, lineWidth: 2))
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
        let shape = RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous)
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
                Label(app.text("garden.placed"), systemImage: "checkmark.circle.fill")
                    .font(theme.font(.bodyBold, size: 13))
                    .foregroundStyle(palette.color("greenDeep", .success))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(minHeight: 44)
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
        .background(shape.fill(check == .owned ? palette.color("greenHi", .success).opacity(0.3) : palette.paper2))
        .overlay(shape.strokeBorder(palette.paperEdge, lineWidth: 2))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.text(decor.nameKey))
    }
}
