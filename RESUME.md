# Resume point (2026-12-22 ~19:45 UTC, paused for a Claude restart)

Goal: build the hand-off package (`_handoff/SpikyNeighbors`, local only) into the iPhone app and get it to TestFlight.

## Done
- Repo + XcodeGen project from the starter, CI (`ios-ci.yml` every push, `testflight.yml` manual), repo secrets.
- ASC app 6850789291, bundle lv.spikyneighbors.app, internal TestFlight group + owner.
- Store setup (see `docs/STORE-SETUP.md`): AdMob app + 4 units + EU message, GitHub Pages site, 6 products READY_TO_SUBMIT, listing, age rating 9+, privacy label.
- main: first compile pass + screens skeleton (`app/Game/Screens/README.md` = contract). CI probe on `macos-15-intel` passed (run 15).

## In flight (each agent was told to commit + push WIP before the restart)
| Branch | Worktree | Owner scope |
|---|---|---|
| main | this checkout | foundation: compile, rules tests (M0/M1), skeleton |
| feat/board | ../sn-board | M2 play screen, board scene, hint, out-of-hints, resume |
| feat/loop | ../sn-loop | M3 splash, onboarding, home, garden path, win/fail/pause/how-to/twist, app/Game/UI components |
| feat/meta | ../sn-meta | M4 daily, quick game, run over, my garden, neighbor card, shop, gift, settings |
| feat/money | ../sn-money | M5 AdMob IDs in Config.plist/project.yml, consent, ad rules, rewards API, No-Ads Pass |

## Next
1. Read each branch's last commit + ISSUES.md; get main green (rules tests), switch CI runner if macos-26 arm64 stays unavailable (macos-15-intel works).
2. Rebase/merge branches into main one by one (board → loop → meta → money), green CI after each.
3. QA agent: UI-test screenshots of every screen on iPhone SE + Pro Max, compare with `_handoff/.../06_SCREENS`.
4. `gh workflow run testflight.yml` → first TestFlight build (test ads, ALLOW_TEST_ADS=YES).

## Lessons
- 6 agents polling `gh run watch` exhausted the GitHub API (5,000/h + secondary limit on Actions). Read CI from the public page instead:
  `curl -s "https://github.com/mortukans/spiky-neighbors/actions?query=branch%3A<branch>" | grep -oE 'aria-label="[^"]*Run [0-9]+ of iOS CI[^"]*"'`
- Every push cancels the branch's previous CI run; push in batches.

## Branch heads at the pause (all pushed, worktrees clean, no agents running)
- main `d9326e5` — foundation: compile fixes + skeleton + CI launch smoke test + Release compile check. NEVER compiled (no macOS runner got a job).
- feat/board `77e5d70` — M2 written; adds AppModel resume API (openBoardTarget, resumeOpenBoard, savedBoard(for:), saveOpenBoard), `-play/-autoplay/-openhint` args, CI play screenshots.
- feat/loop `f087442` — M3 written; shared UI in app/Game/UI; BoardModel.allowedCells hook (conflicts with board's sniff lock); `-shot` arg; rewards test.
- feat/meta `7b779ac` — M4 written; app/Game/Meta logic + MetaLogicTests; SpikyRulesTests compiles Game/Meta; BoardLoader daily weekday from seed.
- feat/money `13374b3` — M5 written; real AdMob IDs, ForceTestAds on, coins 600/1800/4500, MoneyRules + MoneyTests, API in Game/Money/README.md (`app.watchReward(...)`, `app.buy`, ...); not rebased on d9326e5.
- Every branch is uncompiled. First thing: get main green (expect a batch of compile errors), then merge branches one at a time.
- Open follow-ups: wire screens to the money API (SN-M5-002..006), keepGoingUsed across Quick Game gardens (SN-M4-001), ForceTestAds off before App Store (SN-M5-001).
