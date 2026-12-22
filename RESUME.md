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
