# Issues

Format of `_handoff/SpikyNeighbors/01_PROMPTS/00-START-HERE.md`. P1 = crash, lost progress or money, store rule, player stuck.
P2 = a normal player notices. P3 = only a designer notices.

| ID | P | Where | What is wrong | How to see it | Owner | State |
|---|---|---|---|---|---|---|
| SN-DEV-001 | P1 | app/Scripts/check-config.sh | Committed without the executable bit; the "Check config before release" build phase would stop every build with "Permission denied" | `git ls-files -s app/Scripts/check-config.sh` showed 100644 | DEV | Fixed R01 (now 100755) |
| SN-DEV-002 | P2 | Resources/Config.plist | `MaxAdContentRating` was `G`; 07_APP_STORE/age-rating-and-privacy-answers.md and the starter README ask for `PG` (9+ app) | Config.plist | DEV | Fixed R01 |
| SN-DEV-003 | P2 | GameKitLite Economy vs GAME-DESIGN.md section 9 | `Economy.recordJourneyWin` / `coinsForWin` pay 10 + 5 per new star, with no hard-level doubling and nothing for a replay; GAME-DESIGN (and `SpikyRewards`) pay double on hard levels and a third on a replay. GAME-DESIGN wins | Compare `SpikyRewards.journeyCoins` with `Economy.coinsForWin` | DEV | Fixed R01: `AppModel.recordWin` pays with `SpikyRewards`; Economy's journey methods are no longer called by the game |
| SN-DEV-004 | P2 | GameKitLite `Economy.useHint` | Pays 60 Coins on its own when no hint is left; GAME-DESIGN wants the "Out of hints" panel with both choices | Use all hints, tap Hint | DEV | Open: SpikyBoardView checks first (as the starter README says); keep it that way when the hint button is rebuilt |
| SN-DEV-005 | P3 | GameKitLite `RemoteConfigValues` | The kit test target (SpikyNeighborsTests) compiles only `Sources/Core`; with `var spiky = SpikyRules()` it also needs `Game/Rules` | project.yml | DEV | Fixed R01 (project.yml) |
| SN-DEV-006 | P3 | GameKitLite `AppShell` | Its screen names (SplashScreen, HomeScreen, PlayScreen, ShopScreen, SettingsScreen) clash with the game's own screens | Build with Game/Screens | DEV | Fixed R01: renamed Kit*, kept as the reference; the app uses SpikyRootView |
| SN-DEV-007 | P2 | Quick Game, Pause, Start again | GAME-DESIGN section 8: "Start again keeps the hearts you have at that moment". The stub restarts with the hearts the garden started with | Lose a heart in a Quick Game garden, Pause, Start again | UI | Open |
| SN-DEV-008 | P3 | Daily Garden coins | GAME-DESIGN pays 60 for the Daily Garden; nothing says what a second win on the same day pays. `AppModel.recordWin` pays it once per day | Win the daily twice | DESIGN | Open (question) |
