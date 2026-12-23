import SwiftUI

/// Replaces App/GameApp.swift of the GameKitLite template.
/// Launch argument `-preview`: mock ads, no consent windows, a throw-away save file, no network.
@main
struct SpikyApp: App {
    @StateObject private var app = SpikyApp.makeModel()

    private static func makeModel() -> AppModel {
        #if DEBUG
        let isPreview = ProcessInfo.processInfo.arguments.contains("-preview")
        #else
        let isPreview = false
        #endif
        let services = GameServices(mode: isPreview ? .preview : .live, gameSounds: SoundName.spikySounds)
        let levels = loadLevels()
        let app = AppModel(services: services, levels: levels, start: playArgument(levels: levels) ?? .splash)
        #if DEBUG
        ReviewHelper.prepare(app)
        #endif
        return app
    }

    /// Launch argument `-play <level>`: opens that journey level directly, for QA screenshots (with `-preview`).
    private static func playArgument(levels: LevelStore<LevelRecord>) -> AppRoute? {
        #if !DEBUG
        return nil
        #else
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-play"), index + 1 < arguments.count,
              let level = Int(arguments[index + 1]), level >= 1, level <= max(1, levels.count) else { return nil }
        return .play(.journey(level: level))
        #endif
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
