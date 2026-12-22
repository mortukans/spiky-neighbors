// Creates the "No-Ads Pass" subscription group and its two auto-renewing products in App Store Connect.
// Idempotent: re-running skips whatever already exists.   node tools/asc/subscriptions.mjs
// Prices from _handoff/.../02_DESIGN/MONETIZATION.md: yearly €19.99 with a 1-week free trial, monthly €3.99.
// Base territory Latvia, Apple's equalised price everywhere else. Texts from 07_APP_STORE/listing.md.
import { readFileSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import os from 'node:os';
import { createHash } from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { asc, BUNDLE_ID } from './client.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const REVIEW_SHOT = path.join(here, 'review', 'review-pass.jpg');

const GROUP = { ref: 'No-Ads Pass', name: 'No-Ads Pass' };
const DESC = 'No forced ads, daily hints and Coins';
// Same content in both plans → same group level (switching is a crossgrade at the next renewal).
const PRODUCTS = [
  { productId: 'lv.spikyneighbors.app.pass.yearly', name: 'No-Ads Pass Yearly', period: 'ONE_YEAR', level: 1, price: '19.99',
    title: 'No-Ads Pass, yearly', desc: DESC, trial: true },
  { productId: 'lv.spikyneighbors.app.pass.monthly', name: 'No-Ads Pass Monthly', period: 'ONE_MONTH', level: 1, price: '3.99',
    title: 'No-Ads Pass, monthly', desc: DESC, trial: false },
];
const REVIEW_NOTE = 'The No-Ads Pass removes banners, ads between levels and app-open ads, and gives 3 free hints and 50 Coins every day ' +
  'plus two pass-only characters (Sprinkles and Sir Quillam). Open it from the "No ads" sign on Home, the Shop card, a locked pass ' +
  'skin in My Garden, or "Prefer no ads?" after an ad. Restore is on the pass screen and in Settings. Every level can be played without paying.';

async function all(p) {
  const out = []; let next = p;
  while (next) {
    const r = await asc('GET', next);
    out.push(...r.data);
    next = r.links?.next ? r.links.next.replace('https://api.appstoreconnect.apple.com/v1', '') : null;
  }
  return out;
}

const app = (await asc('GET', `/apps?filter[bundleId]=${BUNDLE_ID}`)).data[0];
console.log('app', app.id);

let group = (await all(`/apps/${app.id}/subscriptionGroups`)).find(g => g.attributes.referenceName === GROUP.ref);
if (!group) {
  group = (await asc('POST', '/subscriptionGroups', { data: { type: 'subscriptionGroups', attributes: { referenceName: GROUP.ref },
    relationships: { app: { data: { type: 'apps', id: app.id } } } } })).data;
  console.log('group created', group.id);
}
const gl = await all(`/subscriptionGroups/${group.id}/subscriptionGroupLocalizations`);
if (!gl.some(l => l.attributes.locale === 'en-US')) {
  await asc('POST', '/subscriptionGroupLocalizations', { data: { type: 'subscriptionGroupLocalizations',
    attributes: { locale: 'en-US', name: GROUP.name }, relationships: { subscriptionGroup: { data: { type: 'subscriptionGroups', id: group.id } } } } });
  console.log('group localization added');
}

const territories = (await all('/territories?limit=200')).map(t => t.id);

for (const p of PRODUCTS) {
  let sub = (await all(`/subscriptionGroups/${group.id}/subscriptions`)).find(s => s.attributes.productId === p.productId);
  if (!sub) {
    sub = (await asc('POST', '/subscriptions', { data: { type: 'subscriptions',
      attributes: { name: p.name, productId: p.productId, subscriptionPeriod: p.period, groupLevel: p.level, familySharable: false, reviewNote: REVIEW_NOTE },
      relationships: { group: { data: { type: 'subscriptionGroups', id: group.id } } } } })).data;
    console.log(p.productId, 'created', sub.id);
  }
  const locs = await all(`/subscriptions/${sub.id}/subscriptionLocalizations`);
  if (!locs.some(l => l.attributes.locale === 'en-US')) {
    await asc('POST', '/subscriptionLocalizations', { data: { type: 'subscriptionLocalizations',
      attributes: { locale: 'en-US', name: p.title, description: p.desc }, relationships: { subscription: { data: { type: 'subscriptions', id: sub.id } } } } });
    console.log(p.productId, 'localization added');
  }
  try {
    await asc('POST', '/subscriptionAvailabilities', { data: { type: 'subscriptionAvailabilities', attributes: { availableInNewTerritories: true },
      relationships: { subscription: { data: { type: 'subscriptions', id: sub.id } },
        availableTerritories: { data: territories.map(id => ({ type: 'territories', id })) } } } });
    console.log(p.productId, 'available in', territories.length, 'territories');
  } catch (e) { console.log(p.productId, 'availability:', e.message.slice(0, 160)); }
  const existing = await all(`/subscriptions/${sub.id}/prices?limit=200&include=territory`);
  if (existing.length < 2) {
    const points = await all(`/subscriptions/${sub.id}/pricePoints?filter[territory]=LVA&limit=200`);
    const base = points.find(x => x.attributes.customerPrice === p.price);
    if (!base) throw new Error(`no LVA price point ${p.price}`);
    const eq = await all(`/subscriptionPricePoints/${base.id}/equalizations?limit=200&include=territory`);
    const targets = [{ id: base.id, territory: 'LVA' }, ...eq.map(e => ({ id: e.id, territory: e.relationships.territory.data.id }))];
    let ok = 0;
    for (const t of targets) {
      try {
        await asc('POST', '/subscriptionPrices', { data: { type: 'subscriptionPrices', attributes: { preserveCurrentPrice: false },
          relationships: { subscription: { data: { type: 'subscriptions', id: sub.id } },
            subscriptionPricePoint: { data: { type: 'subscriptionPricePoints', id: t.id } },
            territory: { data: { type: 'territories', id: t.territory } } } } });
        ok++;
      } catch (e) { if (!/already|exists|409/i.test(e.message)) console.log(' price', t.territory, e.message.slice(0, 140)); }
    }
    console.log(p.productId, 'prices set in', ok, 'territories');
  }
  if (p.trial) {
    const offers = await all(`/subscriptions/${sub.id}/introductoryOffers?limit=200`);
    if (offers.length === 0) {
      let ok = 0;
      for (const t of territories) {
        try {
          await asc('POST', '/subscriptionIntroductoryOffers', { data: { type: 'subscriptionIntroductoryOffers',
            attributes: { duration: 'ONE_WEEK', offerMode: 'FREE_TRIAL', numberOfPeriods: 1 },
            relationships: { subscription: { data: { type: 'subscriptions', id: sub.id } }, territory: { data: { type: 'territories', id: t } } } } });
          ok++;
        } catch (e) { console.log(' trial', t, e.message.slice(0, 140)); }
      }
      console.log(p.productId, 'free trial in', ok, 'territories');
    }
  }
  let shot = null;
  try { shot = (await asc('GET', `/subscriptions/${sub.id}/appStoreReviewScreenshot`)).data; } catch { /* none yet */ }
  if (shot && shot.attributes?.assetDeliveryState?.state !== 'COMPLETE') {
    console.log(p.productId, 'review screenshot state', shot.attributes?.assetDeliveryState?.state, '→ re-uploading');
    await asc('DELETE', `/subscriptionAppStoreReviewScreenshots/${shot.id}`); shot = null;
  }
  if (!shot) {
    const bytes = readFileSync(REVIEW_SHOT);
    const res = (await asc('POST', '/subscriptionAppStoreReviewScreenshots', { data: { type: 'subscriptionAppStoreReviewScreenshots',
      attributes: { fileName: 'no-ads-pass.jpg', fileSize: bytes.length }, relationships: { subscription: { data: { type: 'subscriptions', id: sub.id } } } } })).data;
    for (const op of res.attributes.uploadOperations) {
      const body = bytes.subarray(op.offset, op.offset + op.length);
      // Node's fetch stalls on Apple's object storage; curl does not.
      const tmp = path.join(os.tmpdir(), `asc-chunk-${process.pid}.bin`);
      writeFileSync(tmp, body);
      const hdrs = op.requestHeaders.flatMap(h => ['-H', `${h.name}: ${h.value}`]);
      const code = execFileSync('curl', ['-s', '-m', '300', '--retry', '3', '-o', os.devNull, '-w', '%{http_code}', '-X', op.method, ...hdrs, '--data-binary', '@' + tmp, op.url]).toString();
      if (code !== '200') throw new Error('upload ' + code);
    }
    await asc('PATCH', `/subscriptionAppStoreReviewScreenshots/${res.id}`, { data: { type: 'subscriptionAppStoreReviewScreenshots', id: res.id,
      attributes: { uploaded: true, sourceFileChecksum: createHash('md5').update(bytes).digest('hex') } } });
    console.log(p.productId, 'review screenshot uploaded');
  }
  const now = (await asc('GET', `/subscriptions/${sub.id}`)).data.attributes;
  console.log(p.productId, 'state', now.state);
}
