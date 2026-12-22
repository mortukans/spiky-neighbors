# Store setup: Spiky Neighbors: Logic Puzzle

Done 22 December 2026 by the store-setup agent. Bundle id `lv.spikyneighbors.app`, App Store Connect app 6850789291.

## AdMob (publisher pub-8093231342012061)

| What | ID |
|---|---|
| App "Spiky Neighbors" (iOS, not listed on a store yet) | `ca-app-pub-8093231342012061~7615189452` |
| Banner "Play banner" (custom auto refresh 60 s) | `ca-app-pub-8093231342012061/2104017488` |
| Interstitial "Level end" | `ca-app-pub-8093231342012061/8303107670` |
| Rewarded "Rewarded" (amount 1, item `reward`) | `ca-app-pub-8093231342012061/3101229376` |
| App open "App open" | `ca-app-pub-8093231342012061/1358425377` |

- App ID goes into `GADApplicationIdentifier` (`app/project.yml`), the four unit IDs into `Resources/Config.plist`.
- Privacy & messaging: "European regulations message - Spiky Neighbors" is **Published** for this app only. Privacy policy URL is the one below, English plus 31 more languages (same as the other games), "Do not consent" button on in every country. No IDFA message was created (the app shows Apple's own ATT prompt).
- AdMob status is "Requires review / limited ad serving" until the app is live and the store is linked (Apps > Add shop).

## Website (GitHub Pages from `docs/` on main)

| URL | Status |
|---|---|
| https://mortukans.github.io/spiky-neighbors/ (support page, FAQ, contact) | 200 |
| https://mortukans.github.io/spiky-neighbors/privacy.html | 200 |
| https://mortukans.github.io/spiky-neighbors/app-ads.txt | 200 |
| https://mortukans.github.io/app-ads.txt (domain root, which AdMob crawls) | 200, already has the line |

The privacy policy is based on `07_APP_STORE/privacy-policy-TEMPLATE.md` with every OWNER-TO-FILL filled: names Google AdMob and Google UMP, Apple's tracking prompt, no account, local saves, StoreKit purchases, contact mortukans@gmail.com.

## In-app purchases (`node tools/asc/subscriptions.mjs`, `node tools/asc/iaps.mjs`)

Base territory Latvia (EUR), Apple's equalised prices in all 175 territories, en-US name and description from `07_APP_STORE/listing.md`, review note, review screenshot (`tools/asc/review/*.jpg`, prototype screens 26_shop / 27_no_ads_pass).

| Product ID | Type | Price | Name / description | State |
|---|---|---|---|---|
| lv.spikyneighbors.app.pass.yearly | Auto-renewable, group "No-Ads Pass", level 1 | €19.99 / year, 1-week free trial (all territories) | No-Ads Pass, yearly / No forced ads, daily hints and Coins | READY_TO_SUBMIT |
| lv.spikyneighbors.app.pass.monthly | Auto-renewable, group "No-Ads Pass", level 1 | €3.99 / month | No-Ads Pass, monthly / No forced ads, daily hints and Coins | READY_TO_SUBMIT |
| lv.spikyneighbors.app.removeads.forever | Non-consumable | €7.99 | Remove Ads forever / No banners and no ads between levels | READY_TO_SUBMIT |
| lv.spikyneighbors.app.coins.small | Consumable | €1.99 | Pocketful of Coins / 600 Coins for hints and decor | READY_TO_SUBMIT |
| lv.spikyneighbors.app.coins.medium | Consumable | €4.99 | Basketful of Coins / 1,800 Coins for hints and decor | READY_TO_SUBMIT |
| lv.spikyneighbors.app.coins.large | Consumable | €9.99 | Barrowful of Coins / 4,500 Coins for hints and decor | READY_TO_SUBMIT |

**Mismatch to fix in the app:** the product IDs and prices in `app/Products.storekit` match, but its display names and Coin amounts come from the template (Pouch / Bag / Chest of Coins with 1,000 / 3,000 / 8,000 Coins; "Remove Ads Forever"). MONETIZATION.md says Pocketful 600, Basketful 1,800, Barrowful 4,500, and that is what App Store Connect now says. The game must grant 600 / 1,800 / 4,500 Coins.

## Listing (`node tools/asc/listing.mjs`, version 1.0)

- Name "Spiky Neighbors: Logic Puzzle", subtitle "One per row, and never touch", promotional text, description (with privacy URL and contact filled in), keywords (99 chars), all from `07_APP_STORE/fastlane/metadata/en-US`.
- Support URL and marketing URL: https://mortukans.github.io/spiky-neighbors/ ; privacy policy URL: …/privacy.html.
- Copyright "2026 Mārtiņš Mortukāns"; release type: manual.
- Category Games, sub-categories Puzzle and Board.
- Age rating: advertising yes, cartoon/fantasy violence infrequent, everything else none / no; sharedLocation and datingAndRelationships set to false; no null fields. Result **9+** (set `MaxAdContentRating` = PG in Config.plist).
- Content rights: no third-party content.
- App Review: contact copied from Flare & Frost, no demo account, review notes from `fastlane/metadata/review_information/notes.txt` with the contact line filled.
- App Privacy (published in the web UI): data collected = yes. Device ID, Advertising Data, Product Interaction, Coarse Location: third-party advertising + analytics, linked, tracking. Performance Data: third-party advertising + analytics, linked, not tracking. Crash Data: analytics, not linked, not tracking.
- Not done on purpose: store screenshots (must show the finished app), "What's new" (not allowed on a first version), submission.

## Left for the owner

1. Upload store screenshots taken from the finished app (6.9-inch, 1320 x 2868). Re-take the IAP review screenshots from the real app too and re-run the scripts after deleting the old ones (they are prototype screens now).
2. The App Store version is "1.0" while `MARKETING_VERSION` in `app/project.yml` is 0.1.0: they must match when a build is attached (rename one of them).
3. At submission: attach all six products to version 1.0, add the build, write nothing new in "What's new", submit with manual release.
4. Check that the Paid Apps Agreement, bank and tax are active and the Small Business Program enrolment covers this app (account level, as for the other games), and that the DSA trader status is set.
5. Optional, from the GameKitLite README: an AdMob "US state regulations" message, and AdMob Blocking controls for sensitive categories (RELEASE-CHECKLIST 2.5.18). Not done here.
6. After the app is live: in AdMob add the App Store shop to the app so ad serving is no longer limited.
