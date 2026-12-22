import SwiftUI

/// 27 No-Ads Pass. Four benefits, yearly and monthly, trial tag, price, terms, Remove Ads forever, Restore, close.
/// GameKitLite's PaywallView has the StoreKit part; its close button uses `dismiss`, so call `app.back()` instead
/// when it is shown as this screen.
struct NoAdsPassScreen: View {
    @EnvironmentObject private var app: AppModel
    /// Where it was opened, for analytics: "home", "shop", "win" and so on.
    let from: String

    init(from: String) {
        self.from = from
    }

    var body: some View {
        ScreenStub(app.text("shop.pass.title")) {
            Button(app.text("common.close")) { app.back() }
        }
        .onAppear {
            app.services.analytics.log(.paywallShown(from: from))
        }
    }
}
