import StoreKit
import SwiftUI

/// 26 Shop. Pass card, free Coins, three Coin packs, helpers, Remove Ads forever, Restore.
/// Every price comes from StoreKit (`app.coinPackOffers`, `Store.displayPrice`), never from this file. Coin amounts come
/// from remote config (600 / 1,800 / 4,500, MONETIZATION.md section 4); the Store pays them out. Buying, restoring and
/// the free Coins go through the money API (Game/Money/README.md).
struct ShopScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme

    @State private var note: String?
    @State private var isBusy = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        let palette = MetaPalette(theme: theme)
        MetaScreenFrame(scene: "scene_rooftop", title: app.text("shop.title"), showsShopPlus: false) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    passCard
                    if let note = note {
                        MetaCard(padding: 12) { MetaNote(text: note) }
                    }
                    sectionTitle(app.text("shop.coins"))
                    if store.products.isEmpty && !store.isLoadingProducts {
                        offline
                    }
                    LazyVGrid(columns: columns, spacing: 12) {
                        freeCoinsCard
                        ForEach(Array(app.coinPackOffers.enumerated()), id: \.element.id) { index, offer in
                            packCard(offer, image: index + 2)
                        }
                    }
                    sectionTitle(app.text("shop.helpers"))
                    LazyVGrid(columns: columns, spacing: 12) {
                        helperCard(image: "hint", name: app.text("shop.hints"), price: app.rules.shopFiveHintsCoins) {
                            buyHelper(price: app.rules.shopFiveHintsCoins, item: "hints_5") {
                                economy.addBooster(Economy.hintKey, count: 5)
                            }
                        }
                        helperCard(image: "sniff", name: app.text("shop.sniffs"), price: app.rules.shopThreeSniffsCoins) {
                            buyHelper(price: app.rules.shopThreeSniffsCoins, item: "sniffs_3") {
                                app.updateProgress { $0.sniffs += 3 }
                            }
                        }
                    }
                    removeAdsCard
                    Button(app.text("shop.restore")) { Task { await restore() } }
                        .buttonStyle(MetaButtonStyle(theme: theme, tone: .paper, height: 50, fontSize: 18))
                }
                .padding(.horizontal, palette.side)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .disabled(isBusy)
        .metaAnnounce(note)
        .task {
            if store.products.isEmpty { await store.loadProducts() }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        let palette = MetaPalette(theme: theme)
        return Text(text)
            .font(theme.font(.display, size: 26))
            .foregroundStyle(palette.white)
            .shadow(color: palette.ink.opacity(0.6), radius: 0, x: 0, y: 2)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Pass

    private var passCard: some View {
        let palette = MetaPalette(theme: theme)
        let plum = palette.color("plum", .accent)
        return HStack(spacing: 10) {
            Image("hog_quillam_happy").resizable().scaledToFit().frame(width: 136, height: 136)
                .padding(.leading, -8)
                .padding(.vertical, -8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(app.text("shop.pass.title"))
                    .font(theme.font(.display, size: 26))
                    .foregroundStyle(palette.white)
                    .accessibilityAddTraits(.isHeader)
                Text(app.text(store.isPass ? "pay.active" : "shop.pass.text"))
                    .font(theme.font(.bodyBold, size: 16))
                    .foregroundStyle(palette.white)
                    .fixedSize(horizontal: false, vertical: true)
                if !store.isPass {
                    Button(app.text("shop.pass.cta")) {
                        app.services.haptics.tap()
                        app.openNoAdsPass(from: "shop")
                    }
                    .buttonStyle(MetaButtonStyle(theme: theme, tone: .honey, height: 48, fontSize: 19))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: palette.panelRadius, style: .continuous).fill(
            LinearGradient(colors: [palette.color("plumHi", .accent), plum], startPoint: .top, endPoint: .center)))
        .background(RoundedRectangle(cornerRadius: palette.panelRadius, style: .continuous)
            .fill(palette.color("plumLip", .accentDark)).offset(y: 5))
        .overlay(alignment: .topTrailing) {
            Image("crown").resizable().scaledToFit().frame(width: 48, height: 48)
                .rotationEffect(.degrees(12))
                .offset(x: 6, y: -16)
                .accessibilityHidden(true)
        }
        .padding(.top, 14)   // room for the crown, the scroll view clips
        .padding(.bottom, 5)
    }

    // MARK: Coins

    private var offline: some View {
        MetaCard(padding: 12) {
            VStack(spacing: 8) {
                MetaNote(text: app.text("store.offline"))
                Button(app.text("store.retry")) { Task { await store.loadProducts() } }
                    .buttonStyle(MetaButtonStyle(theme: theme, tone: .sky, height: 44, fontSize: 17))
            }
        }
    }

    private var freeCoinsCard: some View {
        ShopTile(
            images: ["coin"],
            amount: app.rules.rewardedCoins.formatted(),
            caption: app.text("shop.free")
        ) {
            Button {
                Task { await freeCoins() }
            } label: {
                Label(app.text("common.free"), systemImage: "play.rectangle.fill")
            }
            .buttonStyle(MetaButtonStyle(theme: theme, tone: .green, height: 48, fontSize: 19))
            .accessibilityLabel(app.text("shop.free.text"))
        }
    }

    private func packCard(_ offer: CoinPackOffer, image count: Int) -> some View {
        return ShopTile(
            images: Array(repeating: "coin", count: count),
            amount: offer.coins.formatted(),
            caption: offer.name
        ) {
            Button {
                Task { await buy(offer.kind) }
            } label: {
                Text(offer.price ?? "…")
            }
            .buttonStyle(MetaButtonStyle(theme: theme, tone: .honey, height: 48, fontSize: 20))
            .disabled(offer.price == nil || store.isPurchasing)
            .accessibilityLabel("\(offer.coins) \(app.text("common.coins")), \(offer.price ?? "")")
        }
    }

    // MARK: Helpers and Remove Ads

    private func helperCard(image: String, name: String, price: Int, action: @escaping () -> Void) -> some View {
        ShopTile(images: [image], amount: name, caption: nil) {
            Button(action: action) {
                HStack(spacing: 4) {
                    Image("coin").resizable().scaledToFit().frame(width: 20, height: 20)
                    Text(price.formatted()).monospacedDigit()
                }
            }
            .buttonStyle(MetaButtonStyle(theme: theme, tone: .honey, height: 48, fontSize: 19))
            .accessibilityLabel("\(name), \(price) \(app.text("common.coins"))")
        }
    }

    private var removeAdsCard: some View {
        let palette = MetaPalette(theme: theme)
        let price = store.displayPrice(.removeAds)
        let owned = app.entitlements.hasNoForcedAds
        return MetaCard(padding: 14) {
            HStack(spacing: 12) {
                Image("noads").resizable().scaledToFit().frame(width: 64, height: 64).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.text("shop.remove"))
                        .font(theme.font(.display, size: 20))
                        .foregroundStyle(palette.ink)
                    Text(app.text("shop.remove.text"))
                        .font(theme.font(.body, size: 15))
                        .foregroundStyle(palette.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if owned {
                    Text(app.text("shop.owned"))
                        .font(theme.font(.display, size: 17))
                        .foregroundStyle(palette.color("greenDeep", .success))
                } else {
                    Button(price ?? "…") { Task { await buy(.removeAds) } }
                        .buttonStyle(MetaButtonStyle(theme: theme, tone: .honey, height: 48, fontSize: 18))
                        .frame(maxWidth: 110)
                        .disabled(price == nil || store.isPurchasing)
                }
            }
        }
    }

    // MARK: Actions

    private func freeCoins() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        note = nil
        // Pays the Coins itself (spiky.rewardedCoins), only on the SDK's reward callback.
        let reward = await app.watchReward(.shopCoins)
        guard reward.isEarned else {
            note = reward.message
            return
        }
        app.services.audio.play(.coin)
        app.services.haptics.success()
    }

    private func buy(_ kind: ProductKind) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        note = nil
        let coinsBefore = economy.coins
        let hadNoAds = app.entitlements.hasNoForcedAds
        // nil for success and for a cancel (a cancel shows nothing); otherwise the line to show.
        if let line = await app.buy(kind) {
            note = line
            return
        }
        let gotIt = kind.isCoinPack ? economy.coins > coinsBefore : (!hadNoAds && app.entitlements.hasNoForcedAds)
        guard gotIt else { return }
        note = app.text("shop.thanks")
        app.services.audio.play(.unlock)
        app.services.haptics.success()
    }

    private func buyHelper(price: Int, item: String, give: () -> Void) {
        note = nil
        guard economy.spendCoins(price, item: item) else {
            app.services.haptics.mistake()
            note = app.text("shop.notenough")
            return
        }
        give()
        app.services.audio.play(.unlock)
        app.services.haptics.success()
        note = app.text("shop.thanks")
    }

    private func restore() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        note = nil
        note = await app.restorePurchases()
    }
}

/// One square of the shop grid: pictures, big amount, caption and one button.
private struct ShopTile<Action: View>: View {
    @Environment(\.theme) private var theme
    let images: [String]
    let amount: String
    let caption: String?
    @ViewBuilder let action: () -> Action

    var body: some View {
        let palette = MetaPalette(theme: theme)
        VStack(spacing: 6) {
            HStack(spacing: -22) {
                ForEach(Array(images.enumerated()), id: \.offset) { _, name in
                    Image(name).resizable().scaledToFit().frame(width: 52, height: 52)
                }
            }
            .frame(height: 56)
            .accessibilityHidden(true)
            Text(amount)
                .font(theme.font(.display, size: 26))
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let caption = caption {
                Text(caption)
                    .font(theme.font(.bodyBold, size: 15))
                    .foregroundStyle(palette.inkSoft)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: 0)
            action()
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 200)
        .background(RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous).fill(palette.paper))
        .background(RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous).fill(palette.paperEdge).offset(y: 5))
        .padding(.bottom, 5)
        .accessibilityElement(children: .contain)
    }
}
