import SwiftUI

/// 25 Neighbor card. Large picture, name, line, Invite to front page / seeds needed / pass.
/// Pass neighbors (Sprinkles, Sir Quillam) open the paywall, or join the next level for a reward ad.
struct NeighborCardScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let neighbor: Neighbor

    @State private var note: String?
    @State private var isBusy = false
    @State private var isHappy = false

    init(neighbor: Neighbor) {
        self.neighbor = neighbor
    }

    var body: some View {
        let palette = MetaPalette(theme: theme)
        MetaScreenFrame(scene: "scene_garden") {
            ScrollView {
                VStack(spacing: 14) {
                    MetaCard(padding: 20) {
                        VStack(spacing: 12) {
                            Button(action: pet) {
                                Image(isHappy ? neighbor.assetName(.happy) : neighbor.assetName(.idle))
                                    .resizable().scaledToFit()
                                    .frame(maxWidth: 240, maxHeight: 240)
                                    .saturation(status == .movedIn ? 1 : 0.15)
                                    .scaleEffect(isHappy && !isCalm ? 1.06 : 1)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(app.text(neighbor.nameKey))
                            .accessibilityHint(app.text(neighbor.lineKey))
                            Text(app.text(neighbor.nameKey))
                                .font(theme.font(.display, size: 32))
                                .foregroundStyle(palette.ink)
                                .multilineTextAlignment(.center)
                                .accessibilityAddTraits(.isHeader)
                            Text(app.text(neighbor.lineKey))
                                .font(theme.font(.bodyBold, size: 18))
                                .foregroundStyle(palette.inkSoft)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                            actions
                            if let note = note {
                                MetaNote(text: note)
                            }
                        }
                    }
                }
                .padding(.horizontal, palette.side)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
        }
        .disabled(isBusy)
        .metaAnnounce(note)
        .onAppear(perform: meet)
    }

    private var status: GardenCatalog.Status {
        return GardenCatalog.status(of: neighbor, seeds: app.progress.seeds, hasPass: store.isPass)
    }

    private var isCalm: Bool {
        return reduceMotion || app.progress.lessMotion
    }

    @ViewBuilder
    private var actions: some View {
        let palette = MetaPalette(theme: theme)
        switch status {
        case .movedIn:
            if app.progress.favourite == neighbor {
                Label(app.text("garden.isfav"), systemImage: "house.fill")
                    .font(theme.font(.display, size: 19))
                    .foregroundStyle(palette.color("greenDeep", .success))
                    .frame(minHeight: 52)
            } else {
                Button(app.text("garden.fav"), action: invite)
                    .buttonStyle(MetaButtonStyle(theme: theme, tone: .green, height: 56, fontSize: 21))
            }
        case .locked(let seeds):
            let progress = min(1, Double(app.progress.seeds) / Double(max(1, seeds)))
            VStack(spacing: 8) {
                Text(app.text("garden.locked", ["n": seeds.formatted()]))
                    .font(theme.font(.display, size: 19))
                    .foregroundStyle(palette.ink)
                ProgressView(value: progress)
                    .tint(palette.color("green", .accent))
                    .accessibilityLabel(app.text("garden.next", ["n": max(0, seeds - app.progress.seeds).formatted()]))
            }
        case .pass:
            VStack(spacing: 10) {
                Text(app.text("garden.pass"))
                    .font(theme.font(.display, size: 19))
                    .foregroundStyle(palette.ink)
                    .multilineTextAlignment(.center)
                Button(app.text("shop.pass.cta")) {
                    app.openNoAdsPass(from: "neighbor")
                }
                .buttonStyle(MetaButtonStyle(theme: theme, tone: .plum, height: 56, fontSize: 21))
                if app.progress.tryOut == neighbor {
                    Label(app.text("garden.trying"), systemImage: "checkmark.circle.fill")
                        .font(theme.font(.bodyBold, size: 17))
                        .foregroundStyle(palette.color("greenDeep", .success))
                        .frame(minHeight: 44)
                } else {
                    Button {
                        Task { await tryOut() }
                    } label: {
                        Label(app.text("garden.try"), systemImage: "play.rectangle.fill")
                    }
                    .buttonStyle(MetaButtonStyle(theme: theme, tone: .green, height: 52, fontSize: 19))
                }
            }
        }
    }

    // MARK: Actions

    private func meet() {
        guard status == .movedIn else { return }
        var meta = app.services.save.value(MetaProgress.self, key: MetaProgress.key) ?? MetaProgress()
        guard !meta.met.contains(neighbor) else { return }
        meta.met.append(neighbor)
        app.services.save.setValue(meta, key: MetaProgress.key)
    }

    private func pet() {
        app.services.audio.play(SoundName("snuffle"))
        app.services.haptics.tap()
        withAnimation(isCalm ? .easeOut(duration: 0.15) : .spring(response: 0.25, dampingFraction: 0.5)) { isHappy = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            withAnimation(.easeOut(duration: 0.2)) { isHappy = false }
        }
    }

    private func invite() {
        app.updateProgress { $0.favourite = neighbor }
        app.services.audio.play(.popup)
        app.services.haptics.success()
        app.services.analytics.log(.custom(name: "neighbor_favourite", params: ["id": neighbor.rawValue]))
    }

    private func tryOut() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        note = nil
        // Pays nothing itself: the skin joins the next level here. AppModel.recordWin clears it after that win.
        let reward = await app.watchReward(.skinTryOut)
        guard reward.isEarned else {
            note = reward.message
            return
        }
        app.updateProgress { $0.tryOut = neighbor }
        app.services.audio.play(.unlock)
        app.services.haptics.success()
    }
}
