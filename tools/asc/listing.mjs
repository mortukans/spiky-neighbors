// App Store listing for Spiky Neighbors 1.0 (idempotent: PATCHes whatever exists).
//   node tools/asc/listing.mjs   → text, URLs, categories, age rating, content rights, review details
// Texts: _handoff/.../07_APP_STORE (listing.md, fastlane/metadata), with the OWNER-TO-FILL parts filled in
// tools/asc/listing/*.txt. Age rating per 07_APP_STORE/age-rating-and-privacy-answers.md (expected 9+).
// URLs are set only when the site answers, so a dead link never goes to review.
// Does NOT upload screenshots and does NOT submit anything.
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { asc } from './client.mjs';

const APP = '6850789291';
const CONTACT_FROM_APP = '6849672814'; // Flare & Frost: same owner, same review contact
const SITE = 'https://mortukans.github.io/spiky-neighbors';
const LOCALE = 'en-US';
const here = path.dirname(fileURLToPath(import.meta.url));

const NAME = 'Spiky Neighbors: Logic Puzzle';
const SUBTITLE = 'One per row, and never touch';
const PROMO = 'They are spiky. They need space. Find the one right spot for everybody: one per row, one per column, one per bed. 300 levels, a new board every day, no guessing.';
const KEYWORDS = 'hedgehog,brain,teaser,sudoku,grid,star,battle,daily,cozy,offline,relax,mind,thinking,cute,riddle,iq';
const DESCRIPTION = readFileSync(path.join(here, 'listing', 'description.txt'), 'utf8').trim();
const REVIEW_NOTES_BASE = readFileSync(path.join(here, 'listing', 'review-notes.txt'), 'utf8').trim();
const COPYRIGHT = '2026 Mārtiņš Mortukāns';

for (const [k, v, max] of [['name', NAME, 30], ['subtitle', SUBTITLE, 30], ['promo', PROMO, 170], ['keywords', KEYWORDS, 100], ['description', DESCRIPTION, 4000]])
  if (v.length > max) throw new Error(`${k} is ${v.length} chars (max ${max})`);
if (/OWNER-TO-FILL/.test(DESCRIPTION + REVIEW_NOTES_BASE)) throw new Error('placeholder left in texts');

const siteUp = await fetch(`${SITE}/privacy.html`).then(r => r.ok).catch(() => false) && await fetch(`${SITE}/`).then(r => r.ok).catch(() => false);
console.log('site reachable:', siteUp);

const ver = (await asc('GET', `/apps/${APP}/appStoreVersions?filter[platform]=IOS&limit=5`)).data.find(v => v.attributes.appStoreState === 'PREPARE_FOR_SUBMISSION');
if (!ver) throw new Error('no editable version');
console.log('version', ver.attributes.versionString, ver.id);
await asc('PATCH', `/appStoreVersions/${ver.id}`, { data: { type: 'appStoreVersions', id: ver.id,
  attributes: { copyright: COPYRIGHT, releaseType: 'MANUAL' } } });
console.log('copyright + manual release set');

const vl = (await asc('GET', `/appStoreVersions/${ver.id}/appStoreVersionLocalizations`)).data.find(l => l.attributes.locale === LOCALE);
const vAttrs = { description: DESCRIPTION, keywords: KEYWORDS, promotionalText: PROMO };
if (siteUp) { vAttrs.supportUrl = `${SITE}/`; vAttrs.marketingUrl = `${SITE}/`; }
await asc('PATCH', `/appStoreVersionLocalizations/${vl.id}`, { data: { type: 'appStoreVersionLocalizations', id: vl.id, attributes: vAttrs } });
console.log('version text set:', KEYWORDS.length, 'keyword chars,', DESCRIPTION.length, 'description chars', siteUp ? '+ support/marketing URL' : '(no URLs: site down)');
// whatsNew cannot be set on a first version (Apple rejects it), so it is left out.

const info = (await asc('GET', `/apps/${APP}/appInfos`)).data.find(i => (i.attributes.appStoreState ?? i.attributes.state) !== 'READY_FOR_DISTRIBUTION');
const il = (await asc('GET', `/appInfos/${info.id}/appInfoLocalizations`)).data.find(l => l.attributes.locale === LOCALE);
const iAttrs = { name: NAME, subtitle: SUBTITLE };
if (siteUp) iAttrs.privacyPolicyUrl = `${SITE}/privacy.html`;
await asc('PATCH', `/appInfoLocalizations/${il.id}`, { data: { type: 'appInfoLocalizations', id: il.id, attributes: iAttrs } });
await asc('PATCH', `/appInfos/${info.id}`, { data: { type: 'appInfos', id: info.id, relationships: {
  primaryCategory: { data: { type: 'appCategories', id: 'GAMES' } },
  primarySubcategoryOne: { data: { type: 'appCategories', id: 'GAMES_PUZZLE' } },
  primarySubcategoryTwo: { data: { type: 'appCategories', id: 'GAMES_BOARD' } } } } });
console.log('name, subtitle, privacy URL + categories set (Games › Puzzle, Board)');

// Age rating (07_APP_STORE/age-rating-and-privacy-answers.md): advertising YES, cartoon/fantasy violence
// INFREQUENT (the "Ouch!" puff-up; the careful answer → 9+), everything else NONE / false.
{
  const decl = (await asc('GET', `/appInfos/${info.id}/ageRatingDeclaration`)).data;
  const skip = ['kidsAgeBand', 'ageRatingOverride', 'ageRatingOverrideV2', 'koreaAgeRatingOverride', 'developerAgeRatingInfoUrl', 'gracRatingClassificationNumber'];
  const yes = new Set(['advertising']);
  const level = { violenceCartoonOrFantasy: 'INFREQUENT_OR_MILD' };
  const attrs = Object.fromEntries(Object.keys(decl.attributes).filter(k => !skip.includes(k))
    .map(k => [k, typeof decl.attributes[k] === 'boolean' ? yes.has(k) : (level[k] ?? 'NONE')]));
  for (const k of ['sharedLocation', 'datingAndRelationships']) if (!(k in attrs)) attrs[k] = false;
  for (let t = 0; t < 40; t++) {
    try {
      await asc('PATCH', `/ageRatingDeclarations/${decl.id}`, { data: { type: 'ageRatingDeclarations', id: decl.id, attributes: attrs } });
      console.log('age rating answered (advertising yes, infrequent cartoon violence)');
      break;
    } catch (e) {
      const bools = [...e.message.matchAll(/attribute '(\w+)'\. Expected a BOOLEAN/g)].map(m => m[1]);
      const unknown = [...e.message.matchAll(/'(\w+)' is not a valid|attribute '(\w+)' is not allowed|The attribute '(\w+)'/g)].map(m => m[1] ?? m[2] ?? m[3]).filter(k => k && !bools.includes(k));
      if (!bools.length && !unknown.length) { console.log('age rating:', e.message.slice(0, 400)); break; }
      for (const k of bools) attrs[k] = yes.has(k);
      for (const k of unknown) delete attrs[k];
    }
  }
  const after = (await asc('GET', `/appInfos/${info.id}/ageRatingDeclaration`)).data.attributes;
  const nulls = Object.entries(after).filter(([k, v]) => v === null && !skip.includes(k)).map(([k]) => k);
  console.log('age rating null fields:', nulls.length ? nulls.join(', ') : 'none');
}

try { await asc('PATCH', `/apps/${APP}`, { data: { type: 'apps', id: APP, attributes: { contentRightsDeclaration: 'DOES_NOT_USE_THIRD_PARTY_CONTENT' } } }); console.log('content rights set'); }
catch (e) { console.log('content rights:', e.message.slice(0, 200)); }

const src = (await asc('GET', `/apps/${CONTACT_FROM_APP}/appStoreVersions?limit=1`)).data[0];
const contact = (await asc('GET', `/appStoreVersions/${src.id}/appStoreReviewDetail`)).data.attributes;
const notes = REVIEW_NOTES_BASE.replace('Contact: see the App Review contact details.',
  `Contact: ${contact.contactFirstName} ${contact.contactLastName}, ${contact.contactEmail}, ${contact.contactPhone}`);
const rAttrs = { contactFirstName: contact.contactFirstName, contactLastName: contact.contactLastName, contactPhone: contact.contactPhone,
  contactEmail: contact.contactEmail, demoAccountRequired: false, notes };
let rd = null;
try { rd = (await asc('GET', `/appStoreVersions/${ver.id}/appStoreReviewDetail`)).data; } catch { /* none yet */ }
if (rd) await asc('PATCH', `/appStoreReviewDetails/${rd.id}`, { data: { type: 'appStoreReviewDetails', id: rd.id, attributes: rAttrs } });
else await asc('POST', '/appStoreReviewDetails', { data: { type: 'appStoreReviewDetails', attributes: rAttrs, relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: ver.id } } } } });
console.log('review contact + notes set (', notes.length, 'chars )');
