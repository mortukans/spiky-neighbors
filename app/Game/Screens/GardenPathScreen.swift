import SwiftUI

/// 06 Garden Path. 50 stepping stones of one chapter, stars, red stones for hard levels, arrows to other chapters.
struct GardenPathScreen: View {
    @EnvironmentObject private var app: AppModel
    /// 1 to 6.
    let chapter: Int

    init(chapter: Int) {
        self.chapter = chapter
    }

    var body: some View {
        ScreenStub(app.text("map.title") + " \(chapter)") {
            Button(app.text("home.level", ["n": String(app.nextLevel)])) {
                app.go(.play(.journey(level: app.nextLevel)))
            }
            Button(app.text("common.back")) { app.back() }
        }
    }
}
