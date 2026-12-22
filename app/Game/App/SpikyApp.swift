import SwiftUI

/// Replaces App/GameApp.swift of the GameKitLite template.
/// Launch argument `-preview`: mock ads, no consent windows, a throw-away save file, no network.
@main
struct SpikyApp: App {
    @StateObject private var app = SpikyApp.makeModel()

    private static func makeModel() -> AppModel {
        let isPreview = ProcessInfo.processInfo.arguments.contains("-preview")
        let services = GameServices(mode: isPreview ? .preview : .live, gameSounds: SoundName.spikySounds)
        return AppModel(services: services, levels: loadLevels())
    }

    private static func loadLevels() -> LevelStore<LevelRecord> {
        do {
            return try LevelStore<LevelRecord>(resource: "levels")
        } catch {
            assertionFailure("levels.json: \(error)")
            return LevelStore<LevelRecord>(levels: [])
        }
    }

    var body: some Scene {
        WindowGroup {
            SpikyRootView(app: app)
                .preferredColorScheme(.light)
                .statusBarHidden()
        }
    }
}
