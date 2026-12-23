import StoreKit
import SwiftUI

/// 27 No-Ads Pass. GameKitLite's PaywallView restyled after 06_SCREENS/27_no_ads_pass.png: hero, four benefits,
/// yearly and monthly cards, trial tag, buy button, terms, Remove Ads forever, Restore, Terms, Privacy, close.
///
/// Every price and period comes from StoreKit; the trial is mentioned only when Apple says this account can take it.
/// The close button is there from the first frame. Fits 375x667 (compact sizes under 740 pt, then it scrolls).
struct NoAdsPassScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    /// Where it was opened, for analytics: "home", "shop", "win", "after_ad", "garden" and so on.
    let from: String

    private enum Plan: Hashable {
        case yearly, monthly

        var kind: ProductKind { return self == .yearly ? .passYearly : .passMonthly }
    }

    @State private var plan: Plan = .yearly
    @State private var message: String?
    @State private var closesAfterMessage = false
    @State private var isBusy = false

    init(from: String) {
        self.from = from
    }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 740
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [theme.paint("paper"), theme.paint("paper2")], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: compact ? 9 : 10) {
                        hero(compact: compact, top: geometry.safeAreaInsets.top)
                        titles(compact: compact)
                        benefits(compact: compact)
                        if store.isPass {
                            activePass
                        } else if store.products.isEmpty {
                            unavailable
                        } else {
                            plans(compact: compact)
                            buyArea(compact: compact)
                            removeAdsLine
                        }
                        footer
                    }
                    .padding(.bottom, 12)
                }
                .ignoresSafeArea(edges: .top)
                closeButton
            }
        }
        // Prices and periods must stay readable with large text (R01 B-022).
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onAppear {
            app.services.analytics.log(.paywallShown(from: from))
        }
        .task {
            if store.products.isEmpty {
                await store.loadProducts()
            }
        }
        .alert(
            app.text("pay.title"),
            isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } }),
            presenting: message
        ) { _ in
            Button(app.text("common.gotit"), role: .cancel) {
                if closesAfterMessage { app.back() }
            }
        } message: { text in
            Text(text)
        }
    }

    // MARK: Parts

    private var closeButton: some View {
        Button {
            SpikyFeedback.press()
            app.back()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(theme.color(.text))
                .frame(width: 52, height: 52)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(theme.color(path: "color.white") ?? .white)
                        .shadow(color: .black.opacity(0.15), radius: 0, x: 0, y: 4)
                )
        }
        .accessibilityLabel(app.text("common.close"))
        .disabled(isBusy)
        .padding(.trailing, 16)
        .padding(.top, 8)
    }

    /// Full bleed under the status bar. Built from its parts (.payhero in the prototype), so the hedgehogs are whole
    /// on every phone and the crown stays below the Dynamic Island.
    private func hero(compact: Bool, top: CGFloat) -> some View {
        let height: CGFloat = (compact ? 165 : 180) + top
        let side: CGFloat = compact ? 120 : 146
        let middle: CGFloat = compact ? 142 : 172
        let crown: CGFloat = compact ? 50 : 60
        return GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .bottom) {
                Image("scene_garden")
                    .resizable()
                    .frame(width: width, height: width * 2.5)
                    .offset(y: (width * 2.5 - height) * 0.78)
                HStack(alignment: .bottom, spacing: 0) {
                    heroPicture("hog_quillam_happy", size: side)
                    Spacer(minLength: 0)
                    heroPicture("hog_cupcake_happy", size: side)
                }
                heroPicture("hog_bramble_asleep", size: middle).offset(y: 12)
                heroPicture("crown", size: crown).offset(y: -middle * 0.74)
            }
            .frame(width: width, height: height, alignment: .bottom)
        }
        .frame(height: height)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 40, bottomTrailingRadius: 40, style: .continuous))
        .accessibilityHidden(true)
    }

    private func heroPicture(_ name: String, size: CGFloat) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.25), radius: 3, y: 5)
    }

    private func titles(compact: Bool) -> some View {
        VStack(spacing: 2) {
            Text(app.text("pay.title"))
                .font(theme.font(.display, size: compact ? 28 : 33))
                .accessibilityAddTraits(.isHeader)
            Text(app.text("pay.sub"))
                .font(theme.font(.bodyBold, size: compact ? 15 : 17))
                .foregroundStyle(theme.color(.textSoft))
        }
        .foregroundStyle(theme.color(.text))
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 20)
    }

    private func benefits(compact: Bool) -> some View {
        let rows: [(String, String)] = [
            ("noads", "pay.b1"), ("hint", "pay.b2"), ("coin", "pay.b3"), ("crown", "pay.b4")
        ]
        return VStack(alignment: .leading, spacing: compact ? 5 : 8) {
            ForEach(rows.indices, id: \.self) { index in
                let icon = rows[index].0
                let key = rows[index].1
                HStack(spacing: 14) {
                    Image(icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: compact ? 24 : 28, height: compact ? 24 : 28)
                        .accessibilityHidden(true)
                    Text(app.text(key))
                        .font(theme.font(.bodyBold, size: compact ? 15 : 17))
                        .foregroundStyle(theme.color(.text))
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 24)
    }

    private func plans(compact: Bool) -> some View {
        HStack(spacing: 12) {
            if let yearly = store.products[.passYearly] {
                planCard(
                    .yearly,
                    title: app.text("pay.year"),
                    price: app.text("money.per.year", ["price": yearly.displayPrice]),
                    note: app.text("money.year.share", ["price": monthlyShare(yearly)]),
                    tag: trialDays.map { app.text("money.trial.tag", ["n": String($0)]) },
                    compact: compact
                )
            }
            if let monthly = store.products[.passMonthly] {
                planCard(
                    .monthly,
                    title: app.text("pay.month"),
                    price: app.text("money.per.month", ["price": monthly.displayPrice]),
                    note: app.text("pay.month.sub"),
                    tag: nil,
                    compact: compact
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    private func planCard(
        _ item: Plan, title: String, price: String, note: String, tag: String?, compact: Bool
    ) -> some View {
        let isSelected = plan == item
        let green = theme.color(.success)
        let edge = theme.color(path: "color.paperEdge") ?? theme.color(.card)
        return Button {
            guard plan != item else { return }
            SpikyFeedback.press()
            plan = item
            app.services.analytics.log(.custom(name: "paywall_plan", params: ["plan": item.kind.rawValue]))
        } label: {
            VStack(spacing: 2) {
                Text(title)
                    .font(theme.font(.display, size: compact ? 18 : 22))
                Text(price)
                    .font(theme.font(.display, size: compact ? 17 : 21))
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text(note)
                    .font(theme.font(.body, size: compact ? 13 : 14))
                    .foregroundStyle(theme.color(.textSoft))
                    .minimumScaleFactor(0.9)
                    .lineLimit(1)
            }
            .foregroundStyle(theme.color(.text))
            .padding(.horizontal, 8)
            .padding(.top, compact ? 14 : 18)
            .padding(.bottom, compact ? 10 : 14)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
                    .fill(isSelected ? SpikyShade.hex(0xF3FBE2) : SpikyShade.paperTop)
            )
            .overlay(
                RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
                    .strokeBorder(isSelected ? green : edge, lineWidth: 4)
            )
            .overlay(alignment: .top) {
                if let tag = tag {
                    Text(tag)
                        .font(theme.font(.display, size: compact ? 13 : 15))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(theme.color(.danger)))
                        .offset(y: -12)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func buyArea(compact: Bool) -> some View {
        VStack(spacing: 8) {
            Button {
                Task { await buy(plan.kind) }
            } label: {
                Group {
                    if store.isPurchasing {
                        ProgressView().tint(theme.color(.onAccent))
                    } else {
                        Text(buttonText).minimumScaleFactor(0.7).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SpikyButtonStyle(tone: .green, height: compact ? 54 : 62, fontSize: compact ? 24 : 27))
            .disabled(isBusy || store.isPurchasing || store.products[plan.kind] == nil)

            Text(termsText)
                .font(theme.font(.body, size: compact ? 13 : 14))
                .foregroundStyle(theme.color(.textSoft))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var removeAdsLine: some View {
        if store.hasRemoveAds {
            Text(app.text("money.once.owned"))
                .font(theme.font(.body, size: 14))
                .foregroundStyle(theme.color(.textSoft))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        } else if let price = store.displayPrice(.removeAds) {
            Button {
                Task { await buy(.removeAds) }
            } label: {
                Text(app.text("money.once", ["price": price]))
                    .font(theme.font(.bodyBold, size: 17))
                    .underline()
                    .foregroundStyle(theme.color(.text))
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(isBusy || store.isPurchasing)
            .accessibilityHint(app.text("money.once.note"))
        }
    }

    private var activePass: some View {
        VStack(spacing: 8) {
            Text(app.text("pay.active"))
                .font(theme.font(.display, size: 24))
                .foregroundStyle(theme.color(.success))
            Text(app.text("pay.optional"))
                .font(theme.font(.body, size: 15))
                .foregroundStyle(theme.color(.textSoft))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    /// Flight mode (QA P-14): a clear line and Try again, never empty buttons.
    private var unavailable: some View {
        VStack(spacing: 12) {
            if store.isLoadingProducts {
                ProgressView()
            } else {
                Text(app.text("store.offline"))
                    .font(theme.font(.bodyBold, size: 16))
                    .foregroundStyle(theme.color(.text))
                    .multilineTextAlignment(.center)
                Button(app.text("money.retry")) {
                    Task { await store.loadProducts() }
                }
                .buttonStyle(GlossyButtonStyle(theme: theme, height: 52))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 120)
        .padding(.horizontal, 20)
    }

    private var footer: some View {
        HStack(spacing: 24) {
            Button {
                Task { await restore() }
            } label: {
                footerText("pay.restore")
            }
            .disabled(isBusy)
            if let url = app.services.appConfig.termsURL {
                Link(destination: url) { footerText("pay.tos") }
            }
            if let url = app.services.appConfig.privacyURL {
                Link(destination: url) { footerText("pay.privacy") }
            }
        }
        .buttonStyle(.plain)
        .tint(theme.color(.textSoft))
        .frame(minHeight: 44)
        .padding(.top, 4)
    }

    private func footerText(_ key: String) -> some View {
        Text(app.text(key))
            .font(theme.font(.bodyBold, size: 17))
            .underline()
            .foregroundStyle(theme.color(.textSoft))
            .frame(minWidth: 44, minHeight: 44)
    }

    // MARK: Texts, all from StoreKit

    private var trialDays: Int? {
        guard MoneyRules.showsTrial(trialDays: store.trialDays, isEligible: store.isTrialAvailable) else { return nil }
        return store.trialDays
    }

    private func monthlyShare(_ yearly: Product) -> String {
        return MoneyRules.monthlyShare(ofYearly: yearly.price).formatted(yearly.priceFormatStyle)
    }

    private var buttonText: String {
        if plan == .yearly, let days = trialDays {
            return app.text("money.cta.trial", ["n": String(days)])
        }
        return app.text("money.cta.subscribe")
    }

    private var termsText: String {
        guard let product = store.products[plan.kind] else { return "" }
        let price = product.displayPrice
        switch plan {
        case .yearly:
            if let days = trialDays {
                return app.text("money.terms.year.trial", ["n": String(days), "price": price])
            }
            return app.text("money.terms.year", ["price": price])
        case .monthly:
            return app.text("money.terms.month", ["price": price])
        }
    }

    // MARK: Actions

    private func buy(_ kind: ProductKind) async {
        guard !isBusy else { return }
        isBusy = true
        let line = await app.buy(kind)
        isBusy = false
        if let line = line {
            closesAfterMessage = false
            message = line
        } else if (kind.isPass ? store.isPass : store.hasRemoveAds) && app.isPassOpen {
            // Bought: the banner is gone at once, forced ads stop loading. Back to where the player was.
            // Asked for this product, not for "no ads" in general: an owner of Remove Ads who cancels stays (B-043).
            app.back()
        }
    }

    private func restore() async {
        guard !isBusy else { return }
        isBusy = true
        let line = await app.restorePurchases()
        isBusy = false
        // Nil: the player closed Apple's sign-in window. Nothing to say, and nothing closes (R01 B-051).
        closesAfterMessage = store.isAdFree && line != nil
        message = line
    }
}
