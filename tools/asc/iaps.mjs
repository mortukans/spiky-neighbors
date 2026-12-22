// Creates the one-time purchases (Remove Ads forever + 3 Coin packs) in App Store Connect.
// Idempotent: re-running skips whatever already exists.   node tools/asc/iaps.mjs
// IDs, prices and contents from _handoff/.../02_DESIGN/MONETIZATION.md, display texts from 07_APP_STORE/listing.md.
// Base territory Latvia, Apple's equalised price elsewhere.
import { readFileSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import os from 'node:os';
import { createHash } from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { asc } from './client.mjs';

const APP = '6850789291';
const here = path.dirname(fileURLToPath(import.meta.url));
const SHOP_SHOT = path.join(here, 'review', 'review-shop.jpg');
const PASS_SHOT = path.join(here, 'review', 'review-pass.jpg');
const COIN_NOTE = 'Open the app, tap Shop on Home. Coins buy hints, sniffs, an extra heart and garden decorations. ' +
  'Every level can be finished without paying.';
const ADS_NOTE = 'Remove Ads forever removes banners and all ads between levels (optional reward videos stay available). ' +
  'Open it from the "No ads" sign on Home; Restore is on that screen and in Settings.';
const ITEMS = [
  { productId: 'lv.spikyneighbors.app.removeads.forever', name: 'Remove Ads Forever', type: 'NON_CONSUMABLE', price: '7.99',
    title: 'Remove Ads forever', desc: 'No banners and no ads between levels', note: ADS_NOTE, shot: PASS_SHOT },
  { productId: 'lv.spikyneighbors.app.coins.small', name: 'Coins 600 Pocketful', type: 'CONSUMABLE', price: '1.99',
    title: 'Pocketful of Coins', desc: '600 Coins for hints and decor', note: COIN_NOTE, shot: SHOP_SHOT },
  { productId: 'lv.spikyneighbors.app.coins.medium', name: 'Coins 1800 Basketful', type: 'CONSUMABLE', price: '4.99',
    title: 'Basketful of Coins', desc: '1,800 Coins for hints and decor', note: COIN_NOTE, shot: SHOP_SHOT },
  { productId: 'lv.spikyneighbors.app.coins.large', name: 'Coins 4500 Barrowful', type: 'CONSUMABLE', price: '9.99',
    title: 'Barrowful of Coins', desc: '4,500 Coins for hints and decor', note: COIN_NOTE, shot: SHOP_SHOT },
];

async function all(p) {
  const out = []; let next = p;
  while (next) {
    const r = await asc('GET', next);
    out.push(...r.data);
    next = r.links?.next ? r.links.next.replace('https://api.appstoreconnect.apple.com/v1', '').replace('https://api.appstoreconnect.apple.com', '') : null;
  }
  return out;
}
const territories = (await all('/territories?limit=200')).map(t => t.id);
const existing = await all(`/apps/${APP}/inAppPurchasesV2?limit=200`);

for (const it of ITEMS) {
  let iap = existing.find(x => x.attributes.productId === it.productId);
  if (!iap) {
    iap = (await asc('POST', '/v2/inAppPurchases', { data: { type: 'inAppPurchases',
      attributes: { name: it.name, productId: it.productId, inAppPurchaseType: it.type, reviewNote: it.note, familySharable: false },
      relationships: { app: { data: { type: 'apps', id: APP } } } } })).data;
    console.log(it.productId, 'created', iap.id);
  }
  const locs = await all(`/v2/inAppPurchases/${iap.id}/inAppPurchaseLocalizations`);
  if (!locs.some(l => l.attributes.locale === 'en-US')) {
    await asc('POST', '/inAppPurchaseLocalizations', { data: { type: 'inAppPurchaseLocalizations',
      attributes: { locale: 'en-US', name: it.title, description: it.desc }, relationships: { inAppPurchaseV2: { data: { type: 'inAppPurchases', id: iap.id } } } } });
    console.log(it.productId, 'localization added');
  }
  try {
    await asc('POST', '/inAppPurchaseAvailabilities', { data: { type: 'inAppPurchaseAvailabilities', attributes: { availableInNewTerritories: true },
      relationships: { inAppPurchase: { data: { type: 'inAppPurchases', id: iap.id } },
        availableTerritories: { data: territories.map(id => ({ type: 'territories', id })) } } } });
    console.log(it.productId, 'available in', territories.length, 'territories');
  } catch (e) { console.log(it.productId, 'availability:', e.message.slice(0, 160)); }
  let hasPrice = false;
  try { hasPrice = (await asc('GET', `/inAppPurchasePriceSchedules/${iap.id}/manualPrices?limit=1`)).data.length > 0; } catch { /* none */ }
  if (!hasPrice) {
    const points = await all(`/v2/inAppPurchases/${iap.id}/pricePoints?filter[territory]=LVA&limit=200`);
    const base = points.find(x => x.attributes.customerPrice === it.price);
    if (!base) throw new Error(`no LVA price point ${it.price}`);
    await asc('POST', '/inAppPurchasePriceSchedules', { data: { type: 'inAppPurchasePriceSchedules', relationships: {
        inAppPurchase: { data: { type: 'inAppPurchases', id: iap.id } },
        baseTerritory: { data: { type: 'territories', id: 'LVA' } },
        manualPrices: { data: [{ type: 'inAppPurchasePrices', id: '${p0}' }] } } },
      included: [{ type: 'inAppPurchasePrices', id: '${p0}', attributes: { startDate: null },
        relationships: { inAppPurchasePricePoint: { data: { type: 'inAppPurchasePricePoints', id: base.id } } } }] });
    console.log(it.productId, 'price €' + it.price, '(base Latvia, equalised elsewhere)');
  }
  let shot = null;
  try { shot = (await asc('GET', `/v2/inAppPurchases/${iap.id}/appStoreReviewScreenshot`)).data; } catch { /* none */ }
  if (shot && shot.attributes?.assetDeliveryState?.state !== 'COMPLETE') {
    console.log(it.productId, 'review screenshot state', shot.attributes?.assetDeliveryState?.state, '→ re-uploading');
    await asc('DELETE', `/inAppPurchaseAppStoreReviewScreenshots/${shot.id}`); shot = null;
  }
  if (!shot) {
    const bytes = readFileSync(it.shot);
    const res = (await asc('POST', '/inAppPurchaseAppStoreReviewScreenshots', { data: { type: 'inAppPurchaseAppStoreReviewScreenshots',
      attributes: { fileName: path.basename(it.shot), fileSize: bytes.length }, relationships: { inAppPurchaseV2: { data: { type: 'inAppPurchases', id: iap.id } } } } })).data;
    for (const op of res.attributes.uploadOperations) {
      const body = bytes.subarray(op.offset, op.offset + op.length);
      // Node's fetch stalls on Apple's object storage; curl does not.
      const tmp = path.join(os.tmpdir(), `asc-chunk-${process.pid}.bin`);
      writeFileSync(tmp, body);
      const hdrs = op.requestHeaders.flatMap(h => ['-H', `${h.name}: ${h.value}`]);
      const code = execFileSync('curl', ['-s', '-m', '300', '--retry', '3', '-o', os.devNull, '-w', '%{http_code}', '-X', op.method, ...hdrs, '--data-binary', '@' + tmp, op.url]).toString();
      if (code !== '200') throw new Error('upload ' + code);
    }
    await asc('PATCH', `/inAppPurchaseAppStoreReviewScreenshots/${res.id}`, { data: { type: 'inAppPurchaseAppStoreReviewScreenshots', id: res.id,
      attributes: { uploaded: true, sourceFileChecksum: createHash('md5').update(bytes).digest('hex') } } });
    console.log(it.productId, 'review screenshot uploaded');
  }
  console.log(it.productId, 'state', (await asc('GET', `/v2/inAppPurchases/${iap.id}`)).data.attributes.state);
}
