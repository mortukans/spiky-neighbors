import SwiftUI

/// 17 Fail. Worried Bramble, empty hearts, how many are still without a home.
/// 1 more heart (reward ad) goes back to the board with no other ad. Try again and Home run the interstitial first.
struct FailScreen: View {
    @EnvironmentObject private var app: AppModel
    @State private var note: String?
    @State private var isBusy = false

    var body: some View {
        ScreenStub(app.text("fail.title"), isOverlay: true) {
            Button(app.text("fail.revive")) { Task { await revive() } }
            Button(app.text("fail.retry")) { Task { await leave(again: true) } }
            Button(app.text("fail.home")) { Task { await leave(again: false) } }
            if let note = note {
                Text(note)
            }
        }
        .disabled(isBusy)
    }

    private var target: PlayTarget? {
        if case .play(let target) = app.current { return target }
        return nil
    }

    private func revive() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        switch await app.services.watchRewarded(.revive) {
        case .earned:
            if let session = app.session {
                app.services.analytics.log(.levelRevived(mode: session.mode.rawValue, level: session.level))
                session.revive()
            }
            app.dismissOverlay()
        case .closedEarly:
            note = "The ad was closed early, so there is no reward."
        case .notAvailable:
            note = "No ad is available right now."
        }
    }

    private func leave(again: Bool) async {
        guard !isBusy, let target = target else { return }
        isBusy = true
        await app.finishFail(target)
        isBusy = false
        if case .quick(let run) = target {
            app.replace(with: .runOver(RunSummary(gardens: run.garden - 1)))
        } else if again {
            app.replace(with: .play(target))
        } else {
            app.goHome()
        }
    }
}
