import XCTest

/// Not a check but a log for the review hand-off: the real ad rules (AdPacer, AdRules) asked at the end of levels 1 to
/// 20 played in a row, then level 2 once more. Every level is taken to last 45 s, the panel after it 8 s, an ad 15 s.
final class AdsLogTests: XCTestCase {
    func testLogLevels1To20() {
        let rules = AdRules()
        for seconds in [45.0, 25.0] {
            print("ADSLOG simulated, \(Int(seconds)) s per level. Columns: time, level, interstitial before the win panel, reason, banner during the level")
            var history = AdHistory()
            var clock: TimeInterval = 0
            var highest = 0
            var shown = 0
            for (index, level) in (Array(1...20) + [2]).enumerated() {
                let banner = AdPacer.banner(context: AdContext(progressLevel: max(level, highest), now: clock), rules: rules)
                history.recordPlay()
                history.recordLevelWon()
                clock += seconds
                let progress = max(level, highest)
                highest = progress
                let decision = AdPacer.interstitial(
                    trigger: .levelWon, context: AdContext(
                        progressLevel: progress, now: clock, levelsSinceAd: history.levelsWon ?? 0), history: history, rules: rules)
                let time = String(format: "%2d:%02d", Int(clock) / 60, Int(clock) % 60)
                let bannerText: String
                if case .skip(let reason) = banner { bannerText = "no (\(reason.rawValue))" } else { bannerText = "yes" }
                let name = index == 20 ? "level 2 replayed" : "level \(level)"
                switch decision {
                case .show:
                    shown += 1
                    clock += 15
                    history.recordInterstitial(at: clock)
                    print("ADSLOG \(time) | \(name) | SHOWN | - | \(bannerText)")
                case .skip(let reason):
                    print("ADSLOG \(time) | \(name) | skipped | \(reason.rawValue) | \(bannerText)")
                }
                clock += 8
            }
            print("ADSLOG \(shown) interstitials in \(Int(clock) / 60) min")
            XCTAssertGreaterThan(shown, 0)
        }
    }
}
