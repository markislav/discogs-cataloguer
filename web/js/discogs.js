// Talking to Discogs from the browser. The token goes in the query string (Discogs accepts that),
// which keeps each request a plain GET a browser will send without a pre-flight check.
import { libraryItem } from './core.js';

const API = 'https://api.discogs.com';
const sleep = ms => new Promise(r => setTimeout(r, ms));

export class DiscogsError extends Error {
  constructor(status, message) { super(message); this.status = status; }
}

// Discogs allows 60 requests a minute; one a second stays under it.
let last = 0;
async function get(path, token, params = {}) {
  const url = new URL(API + path);
  for (const [k, v] of Object.entries(params)) url.searchParams.set(k, v);
  if (token) url.searchParams.set('token', token);
  for (let attempt = 0; ; attempt++) {
    // Without a token (a friend viewing a shared shelf) Discogs allows 25 a minute.
    const wait = last + (token ? 1050 : 2500) - Date.now();
    if (wait > 0) await sleep(wait);
    last = Date.now();
    let r;
    try {
      r = await fetch(url);
    } catch {
      throw new DiscogsError(0, "Couldn't reach Discogs. Check your connection and try again.");
    }
    if (r.status === 429 && attempt < 4) { await sleep(3000 * (attempt + 1)); continue; }
    if (!token && (r.status === 401 || r.status === 403 || r.status === 404)) throw new DiscogsError(r.status, "This collection isn't public on Discogs, so it can't be shown here.");
    if (r.status === 401 || r.status === 403) throw new DiscogsError(r.status, "Discogs didn't accept that token. Copy it again from Discogs and paste it here.");
    if (!r.ok) throw new DiscogsError(r.status, `Discogs had a problem (error ${r.status}). Try again in a minute.`);
    return r.json();
  }
}

/** The username the token belongs to. */
export async function whoAmI(token) {
  const r = await get('/oauth/identity', token);
  return r.username;
}

/** Her whole collection and wantlist. progress(done, total) as pages arrive. */
export async function downloadLibrary(username, token, progress = () => {}) {
  const items = [];
  const parts = [
    [`/users/${encodeURIComponent(username)}/collection/folders/0/releases`, 'releases', 'collection'],
    [`/users/${encodeURIComponent(username)}/wants`, 'wants', 'wantlist'],
  ];
  let expected = 0;
  for (const [path, key, kind] of parts) {
    let page = 1, pages = 1;
    do {
      const r = await get(path, token, { per_page: 100, page });
      pages = r.pagination?.pages ?? 1;
      if (page === 1) expected += r.pagination?.items ?? 0;
      for (const raw of r[key] ?? []) { const i = libraryItem(raw, kind); if (i) items.push(i); }
      progress(items.length, Math.max(expected, items.length), kind);
      page++;
    } while (page <= pages);
  }
  return { username, items, syncedAt: new Date().toISOString(), version: 1 };
}

/** Discogs' estimate of what the collection is worth, or null. */
export async function collectionValue(username, token) {
  try { return await get(`/users/${encodeURIComponent(username)}/collection/value`, token); }
  catch { return null; }
}

/** The full release, for its details sheet. */
export function release(id, token) {
  return get(`/releases/${id}`, token);
}

/** Someone's public collection and wantlist, no token: what a shared shelf link shows. */
export async function publicLibrary(username, progress = () => {}) {
  return downloadLibrary(username, null, progress);
}
