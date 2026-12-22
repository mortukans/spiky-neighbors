import SwiftUI

/// 23 and 24 My Garden: the neighbors who moved in, and decor for Coins.
struct MyGardenScreen: View {
    @EnvironmentObject private var app: AppModel
    let tab: GardenTab

    init(tab: GardenTab) {
        self.tab = tab
    }

    var body: some View {
        ScreenStub(app.text("garden.title")) {
            Button(app.text(tab == .neighbors ? "garden.decor" : "garden.neighbors")) {
                app.replace(with: .myGarden(tab == .neighbors ? .decor : .neighbors))
            }
            if tab == .neighbors {
                Button(app.text(Neighbor.bramble.nameKey)) { app.go(.neighborCard(.bramble)) }
            }
            Button(app.text("common.back")) { app.back() }
        }
    }
}
