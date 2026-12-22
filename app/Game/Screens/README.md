# Screens: the contract

One file per screen, `<Route>Screen.swift`, one `struct <Route>Screen: View` in it. Each agent fills the body of
its own screens. Keep the struct name and the `init` of every screen as they are, because `SpikyRootView` calls
them. A screen may add private views, `@State` and helpers in its own file, or in a new file next to it named
after the screen (for example `HomeScreen+Tiles.swift`). Remove `ScreenStub` from a screen once it is built.

## Where things live

| File | What |
|---|---|
| `Game/App/AppRoute.swift` | `enum AppRoute`: every screen and overlay, with small payload structs (`PlayTarget`, `QuickRun`, `WinResult`, `RunSummary`, `TwistIntro`, `GardenTab`, `Helper`) |
| `Game/App/AppModel.swift` | The one shared state (`ObservableObject`): services, levels, progress, the screen stack, the overlay, the open `PlaySession`, win and fail endings |
| `Game/App/SpikyRootView.swift` | Draws the top screen and the overlay, injects the environment, starts the services |
| `Game/App/SpikyApp.swift` | `@main`. Launch argument `-preview`: mock ads, no consent, throw-away save, no network |
| `Game/App/SpikyBoardView.swift` | The board part of Play (hearts, board, rule line, tools, live hint card) |

## Getting services and progress

Every screen reads the shared model from the environment:

```swift
@EnvironmentObject private var app: AppModel
```

- `app.services`: `GameServices` (save, economy, store, director, consent, audio, haptics, notifications, analytics, theme, config).
- `app.text("key", ["n": "3"])`: words from `strings.en.json`. A missing key stops a Debug build (assertion), so check the key.
- `app.progress` / `app.updateProgress { $0.seeds += 5 }`: the game's own save (`SpikyProgress`: seeds, sniffs, decor, favourite, switches, open board).
- `app.rules`: the `spiky` block of remote_config.json (`SpikyRules`). Ad numbers: `app.services.config.values.ads`.
- `app.levels`, `app.record(level:)`, `app.nextLevel`, `app.stars(level:)`, `app.tutorialDone`, `app.finishTutorial()`.
- These are also in the environment, for views that only need one: `@EnvironmentObject` `GameServices`, `Economy`,
  `Store`, `AdDirector`, `ConsentManager`, `SaveStore`, and `@Environment(\.theme) var theme`.

Colours, radii and fonts come from `theme` (tokens.json), never literals in a finished screen.
Ads only through the money API (`app.watchReward(...)`, `app.buy`, ...: `Game/Money/README.md`) and
`app.services.director`. Never call the ad SDK or `services.watchRewarded` from a screen.

## Moving around

| Call | Effect |
|---|---|
| `app.go(.shop)` | Opens a screen on top. For an overlay route it opens the overlay instead |
| `app.replace(with: .play(.journey(level: 12)))` | Swaps the top screen (Next, Try again, next Quick Game garden) |
| `app.back()` | Closes the overlay if one is open, else the top screen |
| `app.goHome()` | Everything closes, Home stays |
| `app.reset(to: .home)` | New stack (splash and onboarding use it) |
| `app.go(.pause)` / `app.dismissOverlay()` | Show or close an overlay |

Screens are drawn one at a time: the top of `app.stack`. A screen is created fresh every time it opens
(`app.screenID`), so keep anything that must survive in `AppModel`, `SpikyProgress` or `SaveData`, not in `@State`.
Overlays are drawn over the open screen; the board keeps running and is paused while any overlay is open.

## Routes

| Route | Screen | Kind | Payload |
|---|---|---|---|
| `.splash` | SplashScreen | screen | |
| `.onboarding` | OnboardingScreen | screen | |
| `.home` | HomeScreen | screen | |
| `.gardenPath(chapter:)` | GardenPathScreen | screen | chapter 1 to 6 |
| `.play(PlayTarget)` | PlayScreen | screen | `.journey(level:)`, `.daily(seed:)`, `.quick(QuickRun)`; the session is `app.session` |
| `.daily` | DailyScreen | screen | |
| `.quickGame` | QuickGameScreen | screen | |
| `.runOver(RunSummary)` | RunOverScreen | screen | gardens, coins, best |
| `.myGarden(GardenTab)` | MyGardenScreen | screen | `.neighbors` or `.decor` |
| `.neighborCard(Neighbor)` | NeighborCardScreen | screen | |
| `.shop` | ShopScreen | screen | |
| `.noAdsPass(from:)` | NoAdsPassScreen | screen | analytics place |
| `.settings` | SettingsScreen | screen | |
| `.hint` | HintScreen | overlay | (the live hint card is in SpikyBoardView) |
| `.twist(TwistIntro)` | TwistScreen | overlay | opened by PlayScreen the first time a level has `intro` |
| `.pause` | PauseScreen | overlay | |
| `.win(WinResult)` | WinScreen | overlay | stars, coins, seeds, hearts left |
| `.fail` | FailScreen | overlay | |
| `.outOfHints(Helper)` | OutOfHintsScreen | overlay | `.hint` or `.sniff` |
| `.howToPlay` | HowToPlayScreen | overlay | |
| `.dailyGift` | DailyGiftScreen | overlay | |

Need more facts for a screen? Add a field with a default value to its payload struct in `AppRoute.swift`; do not
change the case. New shared state goes into `AppModel` as a small, clearly named addition.

## End of a board (do not change the order)

1. The board celebrates and reports the win to `PlaySession` (SpikyBoardView, 1.1 s).
2. PlayScreen waits 1.2 s, then `await app.finishWin(...)`: pays Coins and seeds with `SpikyRewards`, saves stars,
   runs the interstitial if `AdPacer` allows it (never between Quick Game gardens), then consent if due.
3. Only then `app.go(.win(result))` shows the buttons.

A lost board opens `.fail`. "1 more heart" is a reward ad and goes straight back to the board (`session.revive()`),
no other ad. Try again and Home first `await app.finishFail(target)` (interstitial if allowed, consent if due), then
navigate. A Quick Game fail ends the run (`.runOver`).

## Not built yet (owners fill these)

Onboarding board, Home art and tiles, Garden Path stones, twist demo boards, Daily calendar, Quick Game options and
"Keep going", My Garden scene, neighbor cards, shop, paywall (wrap GameKitLite's `PaywallView`; its close button uses
`dismiss`, so call `app.back()` instead), settings switches, gift, out-of-hints panel (SpikyBoardView still uses a
`confirmationDialog`), resume of `SpikyProgress.openBoard`, combos and sniff animation.
