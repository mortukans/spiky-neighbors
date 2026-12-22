import SwiftUI

/// 25 Neighbor card. Large picture, name, line, Invite to front page / seeds needed / pass.
struct NeighborCardScreen: View {
    @EnvironmentObject private var app: AppModel
    let neighbor: Neighbor

    init(neighbor: Neighbor) {
        self.neighbor = neighbor
    }

    var body: some View {
        ScreenStub(app.text(neighbor.nameKey)) {
            Button(app.text("common.back")) { app.back() }
        }
    }
}
