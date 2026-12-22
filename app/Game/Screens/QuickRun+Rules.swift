import Foundation

// Quick Game run rules on the route payloads (GAME-DESIGN.md section 8). The numbers live in QuickRunRules
// (Game/Meta, unit tested). Win, Fail and Pause use these so the run behaves the same everywhere:
//
//   Win "Next":      app.replace(with: .play(.quick(run.nextGarden(heartsLeft: result.heartsLeft,
//                                                                  revivesThisGarden: session.revives, rules: app.rules))))
//   Fail:            show "Keep going" (1 more heart, ad or Coins) only if run.canKeepGoing(revivesThisGarden:limit:)
//   Fail, give up:   app.replace(with: .runOver(RunSummary(endOf: run, rules: app.rules)))
//   Pause, Start again: keep the hearts of this moment: app.replace(with: .play(.quick(run.restarted(hearts:))))

extension QuickRun {
    /// The first garden of a new run with these options.
    init(options: QuickOptions, seed: UInt32) {
        self.init()
        let clean = options.normalized
        size = clean.size
        difficulty = clean.difficulty
        twoPerRow = clean.twoPerRow
        garden = 1
        hearts = QuickRunRules.maxHearts
        self.seed = seed
        keepGoingUsed = 0
    }

    var options: QuickOptions {
        return QuickOptions(size: size, difficulty: difficulty, twoPerRow: twoPerRow)
    }

    /// The run after this garden is won: hearts carry over, every third garden gives one back (max 3),
    /// and a "Keep going" used in this garden stays used for the rest of the run.
    func nextGarden(heartsLeft: Int, revivesThisGarden: Int = 0, rules: SpikyRules) -> QuickRun {
        var next = self
        next.hearts = QuickRunRules.heartsForNextGarden(finished: garden, heartsLeft: heartsLeft, rules: rules)
        next.keepGoingUsed = keepGoingUsed + max(0, revivesThisGarden)
        next.garden = garden + 1
        return next
    }

    /// One "Keep going" per run (remote config ads.endlessContinuesPerRun).
    func canKeepGoing(revivesThisGarden: Int = 0, limit: Int) -> Bool {
        return QuickRunRules.canKeepGoing(used: keepGoingUsed + max(0, revivesThisGarden), limit: limit)
    }

    /// The same garden again with the hearts of this moment ("Start again" in Pause).
    func restarted(hearts: Int) -> QuickRun {
        var copy = self
        copy.hearts = min(QuickRunRules.maxHearts, max(1, hearts))
        return copy
    }
}

extension RunSummary {
    /// The run ended in garden `run.garden`, so `run.garden - 1` gardens were finished.
    init(endOf run: QuickRun, rules: SpikyRules) {
        self.init()
        gardens = max(0, run.garden - 1)
        coins = QuickRunRules.runCoins(gardens: gardens, rules: rules)
    }
}
