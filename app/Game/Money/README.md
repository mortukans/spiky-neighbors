# Money: the calls other screens use (M5)

Ads, consent, purchases and the pass. Owner: the money agent. Rules: `_handoff/.../02_DESIGN/MONETIZATION.md`.
Everything below is on `app` (`@EnvironmentObject private var app: AppModel`), in `Game/Money/AppModel+Money.swift`.
Never call the ad SDK or `Store` purchase methods from a screen; use these.

## Reward ads (MONETIZATION.md section 3)

```swift
let result = await app.watchReward(.hint)
if result.isEarned { /* already paid: +1 hint */ } else { note = result.message }   // keep the button
```

| Place | Call | Paid by `watchReward` | The screen does | Limit (check before showing the button) |
|---|---|---|---|---|
| Fail panel, "1 more heart" | `.extraHeart` | nothing | `session.revive()`, `app.dismissOverlay()`. No other ad | `app.canOfferExtraHeart` (once per board) |
| Out of hints, "Get 1 free" | `.hint` | +1 hint (Economy inventory) | close the panel, use the hint | none |
| Out of sniffs, "Get 1 free" | `.sniff` | +1 sniff (`SpikyProgress.sniffs`) | close the panel | none |
| Win panel, "Double Coins" | `.doubleCoins(result.coins)` | the Coins of this win once more | hide the button | once per win: keep a `@State` flag |
| Daily gift, "Take it twice" | `.dailyGiftDouble` | `giftCoins` + `giftHints` once more (30 + 1) | first pay the normal gift (`economy.claimDailyGift()` + hints) when earned | `app.canOfferDailyGiftDouble` (once a day) |
| Shop, "Free Coins" | `.shopCoins` | 40 Coins (`spiky.rewardedCoins`) | | none |
| My Garden, "Try for one level" | `.skinTryOut` | nothing | set `SpikyProgress.tryOut` | none |
| Quick Game, "Keep going" | `.keepGoing` | nothing | continue the run, `keepGoingUsed += 1` | `app.canOfferKeepGoing(run)` |

- Only the SDK's reward callback pays. Closed early: nothing, `result.message` = "The ad closed early, so there is
  no reward this time." No ad (flight mode, no fill): returns at once, "No ad is available right now."
- Disable the button while the call runs (it can take a few seconds the very first time: see consent).
- The consent questions (Google UMP, then Apple's tracking question) come before the first reward ad if the player
  taps one before level 3 is finished (QA C-04).
- Music fades out before every full-screen ad and back in over 600 ms; `director.isShowingAd` pauses the board
  (PlayScreen already does this).

## Interstitials and the end of a level

Already wired by the foundation: `AppModel.recordWin` pays and saves in the moment of the last hedgehog,
`showAdAfterWin` / `finishFail` call `director.levelEnded(...)`. `services.askConsentIfDue(...)` comes when the player
leaves the win panel (`askConsentAfterWin`) or after the ad of a lost board. `PlayScreen` calls `director.notePlay()` on start and every move. Keep that order.

- Never between Quick Game gardens (showAdAfterWin skips it), never after "1 more heart" (the board goes on).
- `app.showsPreferNoAds(after: result)`: show the "Prefer no ads?" (`ad.buy`) button under the win panel only
  then; it opens `app.openNoAdsPass(from: "after_ad")`.

## Banner

`BannerSlot(level:width:height:)` under the board with `director.reservedBannerHeight(width:)` read once when the
level opens (PlayScreen does it). The space is kept from level 1; the banner shows from level 6. A purchase removes
the banner at once and the space stays until the level ends.

## Purchases (MONETIZATION.md section 4)

| Call | What |
|---|---|
| `app.openNoAdsPass(from: "home")` | The No-Ads Pass screen (27). Only from: home "No ads" sign, shop card, locked pass skin, "Prefer no ads?" |
| `app.coinPackOffers` | `[CoinPackOffer]`: Pocketful 600, Basketful 1,800, Barrowful 4,500, `name`, `coins`, `price` (StoreKit only; nil offline: show `app.text("money.offline")` and disable) |
| `await app.buy(.coinsSmall)` | Any product. Returns the line to show, or nil (success or a cancel; a cancel shows nothing). Coins are paid once per transaction, also after a crash |
| `await app.restorePurchases()` | Returns the line to show, or nil when the player closed Apple's sign-in window |
| `app.entitlements` | `.hasNoForcedAds` (pass or Remove Ads), `.hasDailyExtras` (pass only: 3 hints + 50 Coins a day), `.hasPassSkins` (pass only) |
| `app.services.store.displayPrice(.removeAds)` | A price for a shop card, nil while the App Store has not answered |
| `app.services.economy.unseenPassGift` / `passGiftShown()` | Home: show `app.text("money.pass.gift", ["n": ...])` once, then call `passGiftShown()` |
| `app.showsPrivacyChoicesRow` / `await app.showPrivacyChoices()` | Settings: the "Privacy choices" row, only when true |

Pass free hints: pass `store.isPass` (never `isAdFree`) to `economy.freeHintsLeft(isPass:)` / `useHint`.
Remove Ads forever has no daily hints and no Coins.

## Config

- `Resources/Config.plist`: real AdMob unit IDs, `ForceTestAds` true for now (TestFlight builds set `ALLOW_TEST_ADS=YES`).
  Debug builds always use Google's test units. Before the App Store build: `ForceTestAds` false.
- `project.yml`: `GADApplicationIdentifier` is this game's AdMob app ID; SKAdNetwork list of 22 December 2026.
- `Resources/remote_config.json`: section 2 numbers under `ads`, coin packs and pass gifts under `economy`.
- `Products.storekit`: local StoreKit testing in Xcode (scheme Run uses it). Same IDs and prices as App Store Connect.

## Tests

`GameKitLite/Tests/MoneyTests.swift`, one test per pure QA line (run on CI). They need a phone:

| QA line | Why |
|---|---|
| A-02 position (after the celebration, before the buttons) | timing on screen |
| A-13 "then the same screen as before" | real app-open ad |
| A-14 the board does not move by a pixel | layout, compare screenshots of level 5 and 6 |
| A-15, A-16 flight mode | real network; the code paths return at once (no load = `notAvailable`) |
| A-18 silence during the ad, music back within 1 s | audio |
| P-01, P-02 | StoreKit sandbox account with and without the used trial |
| P-03 banner disappears, layout stays | purchase mid-level |
| P-06, P-07 skins | My Garden (meta agent) + sandbox expiry |
| P-09 kill the app before the thank-you | crash timing (the once-only rule itself is tested) |
| P-10 delete, install, Restore | sandbox |
| P-13 Ask to Buy | sandbox family account / Xcode StoreKit "Ask to Buy" |
| P-14 paywall in flight mode | real network |
| C-01 to C-04 consent | EEA debug geography or a VPN; see ConsentManager.updateInfo |
