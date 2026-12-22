# Spiky Neighbors: Logic Puzzle

iPhone logic puzzle (SwiftUI + one SpriteKit board scene). Built from the designer hand-off
package (kept locally in `_handoff/`, not in git).

- `app/` — XcodeGen project (`xcodegen generate`), Swift 5 mode, iOS 17+
  - `Game/Rules` pure-Swift rules engine, solver, generator (ported from the JS prototype)
  - `Game/Board` board model, painter, SpriteKit scene
  - `Game/App` app, screens
  - `GameKitLite/` shared kit: ads (AdMob + UMP), StoreKit 2, saves, economy, sound, haptics
  - `GameTests/` rules tests against the prototype's test vectors (levels.json, test-vectors*.json)
- CI: `.github/workflows/ios-ci.yml` (every push: build + tests), `testflight.yml` (manual: signed build to TestFlight)
- `tools/asc/` App Store Connect API scripts

Bundle id `lv.spikyneighbors.app`.
