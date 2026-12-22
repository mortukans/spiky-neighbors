import SwiftUI

/// Replaces App/GameApp.swift of the GameKitLite template. Delete GameApp.swift and ExampleBoard.swift.
@main
struct SpikyApp: App {
    @StateObject private var services = GameServices(
        mode: ProcessInfo.processInfo.arguments.contains("-preview") ? .preview : .live,
        gameSounds: SoundName.spikySounds
    )

    private let levels = SpikyApp.loadLevels()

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
            AppShell(services: services, title: "Spiky Neighbors", levelCount: levels.count) { session, isPaused in
                SpikyBoardView(session: session, isPaused: isPaused, levels: levels)
            }
            .preferredColorScheme(.light)
            .statusBarHidden()
            .task { giveStartHelpers() }
        }
    }

    /// 3 hints and 2 sniffs for a new player (GAME-DESIGN.md, section 9). Runs once.
    private func giveStartHelpers() {
        guard services.save.value(SpikyProgress.self, key: SpikyProgress.key) == nil else { return }
        services.save.setValue(SpikyProgress(), key: SpikyProgress.key)
        services.economy.addBooster(Economy.hintKey, count: SpikyRules().startHints)
    }
}
