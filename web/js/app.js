// Crate on the web: connect Discogs, keep her collection in the browser, show My crate.
import { crateStats, itemsMatching, displayArtist, largeCover, cleanName, vinylColour, formatOf, sortKey } from './core.js';
import { whoAmI, downloadLibrary, collectionValue, release, publicLibrary } from './discogs.js';
import { savedToken, saveToken, savedLibrary, saveLibrary, forget, isStale } from './store.js';
import { openFlow } from './flow.js';

const app = document.getElementById('app');
const sheet = document.getElementById('sheet');
const state = { library: savedLibrary(), token: savedToken(), value: null, syncing: null, error: null, guest: null };
/** The collection on screen: hers, or the shared one a friend is looking at. */
const lib = () => state.guest?.library ?? state.library;

export const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const n = x => x.toLocaleString('en-AU');

const icons = {
  // Three covers: one facing, two tilted away either side.
  flow: `<svg viewBox="0 0 28 18" aria-hidden="true"><path d="M0 4.5 L7 2 V16 L0 13.5Z" fill="var(--accent)" opacity=".5"/><path d="M28 4.5 L21 2 V16 L28 13.5Z" fill="var(--accent)" opacity=".5"/><rect x="8" y="1.5" width="12" height="15" rx="1.8" fill="var(--accent)"/></svg>`,
  gear: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="3.2"/><path d="M12 2v3M12 19v3M4.9 4.9l2.1 2.1M17 17l2.1 2.1M2 12h3M19 12h3M4.9 19.1L7 17M17 7l2.1-2.1"/></svg>`,
  chev: `<svg class="chev" width="8" height="14" viewBox="0 0 8 14" aria-hidden="true"><path d="M1 1l6 6-6 6" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>`,
  back: `<svg width="10" height="17" viewBox="0 0 10 17" aria-hidden="true"><path d="M8.5 1.5L2 8.5l6.5 7" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/></svg>`,
};

const cover = (item, cls = 'cover', large = false) => {
  const src = large ? largeCover(item) : item.thumb ?? item.cover;
  return src ? `<img class="${cls}" src="${esc(src)}" alt="" loading="lazy" decoding="async">`
             : `<div class="${cls}" aria-hidden="true"></div>`;
};

// MARK: Routing

function route() {
  const [, page, type, value] = location.hash.split('/');
  // A shared shelf (#/u/name, #/u/name/gifts) works for anyone, with no token.
  if (page === 'u' && type) return renderShelf(decodeURIComponent(type), value);
  state.guest = null;
  if (!state.token || !state.library) return renderConnect();
  if (page === 'list') return renderList(decodeURIComponent(type), decodeURIComponent(value ?? ''));
  if (page === 'settings') return renderSettings();
  renderCrate();
}
window.addEventListener('hashchange', () => { route(); window.scrollTo(0, 0); });

// MARK: Connect

function renderConnect() {
  const s = state.syncing;
  app.innerHTML = `
    <div class="page"><div class="connect">
      <img class="logo" src="icons/icon-192.png" alt="">
      <h1>Crate</h1>
      <p>Your Discogs collection as a crate you can flip through. It's kept on this device, so it opens fast and works with no signal.</p>
      ${s ? `
        <div class="progress">
          <p>${esc(s.label)}</p>
          <div class="bar"><i style="width:${s.total ? Math.round(100 * s.done / s.total) : 4}%"></i></div>
        </div>` : `
        <ol>
          <li>On Discogs, open <a href="https://www.discogs.com/settings/developers" target="_blank" rel="noopener">Settings → Developers</a>.</li>
          <li>Tap <b>Generate new token</b> and copy it.</li>
          <li>Paste it here. It stays on this device.</li>
        </ol>
        <form id="connect">
          <label class="sr" for="token" hidden>Discogs token</label>
          <input id="token" class="field" autocomplete="off" autocapitalize="off" spellcheck="false" placeholder="Paste your Discogs token" value="${esc(state.token ?? '')}">
          ${state.error ? `<p class="error" role="alert">${esc(state.error)}</p>` : ''}
          <button class="primary" type="submit">Connect Discogs</button>
        </form>`}
    </div></div>`;
  document.getElementById('connect')?.addEventListener('submit', e => {
    e.preventDefault();
    const token = document.getElementById('token').value.trim();
    if (token) sync(token);
  });
}

/** Download (or refresh) her collection. Quiet when there's already one to show. */
async function sync(token = state.token, quiet = false) {
  if (state.syncing) return;
  state.error = null;
  state.syncing = { label: 'Checking your token…', done: 0, total: 0 };
  if (!quiet) renderConnect();
  try {
    const username = await whoAmI(token);
    const lib = await downloadLibrary(username, token, (done, total, kind) => {
      state.syncing = { label: kind === 'collection' ? `Fetching your collection… ${n(done)} of ${n(total)}` : 'Fetching your wantlist…', done, total };
      if (!quiet) renderConnect();
    });
    state.token = token; saveToken(token);
    state.library = lib;
    if (!saveLibrary(lib)) console.warn('Collection too big to keep offline.');
    state.syncing = null;
    route();
    loadValue();
  } catch (err) {
    state.syncing = null;
    state.error = err.message;
    if (quiet && state.library) route(); else renderConnect();
  }
}

async function loadValue() {
  const v = await collectionValue(state.library.username, state.token);
  if (v?.median) { state.value = v; if (!location.hash) renderCrate(); }
}

// MARK: My crate

function renderCrate() {
  const items = state.library.items;
  const stats = crateStats(items);
  const m = stats.milestone();
  const wants = [...new Map(items.filter(i => i.kind === 'wantlist').map(i => [i.releaseId, i])).values()];
  const mostFormat = Math.max(1, ...stats.formats.map(f => f.count));
  const mostDecade = Math.max(1, ...stats.decades.map(d => d.count));
  const mostMonth = Math.max(1, ...stats.addedByMonth.map(x => x.count));
  const formatColour = { Vinyl: 'var(--accent)', CD: 'var(--teal)', Cassette: 'var(--wanted)', DVD: 'var(--owned)', Other: 'var(--muted)' };
  const monthLabel = s => new Date(`${s}-01T00:00:00Z`).toLocaleString('en-AU', { month: 'short', timeZone: 'UTC' });
  const extra = stats.copies - stats.records;

  const ranking = (title, list, type) => !list.length ? '' : `
    <section><h2 class="section-head">${title}</h2><div class="card flush rows">
      ${list.map((r, i) => `<a class="row-btn" href="#/list/${type}/${encodeURIComponent(r.name)}">
        <span class="rank">${i + 1}</span><span class="grow">${esc(r.name)}</span><span class="count">${n(r.count)}</span>${icons.chev}</a>`).join('')}
    </div></section>`;

  const strip = (list, badge) => `<div class="strip">${list.map(({ item, copies }) => `
    <button class="strip-item" data-release="${item.releaseId}">
      ${cover(item, 'cover', true)}${badge && copies ? `<span class="badge">×${copies}</span>` : ''}
      <div class="t">${esc(cleanName(item.title))}</div><div class="a">${esc(displayArtist(item))}</div>
    </button>`).join('')}</div>`;

  app.innerHTML = `
    <div class="page">
      <div class="topbar"><a class="icon-btn" href="#/settings" aria-label="Settings">${icons.gear}</a></div>
      <div class="title-row">
        <h1>My crate</h1>
        <button class="flow-btn" id="open-flow" aria-label="Cover Flow: flip through your crate">${icons.flow}</button>
      </div>

      <section class="card">
        <div class="tiles">
          <div class="tile"><div class="n">${n(stats.records)}</div><div class="l">records</div>${stats.copies > stats.records ? `<div class="d jcard">${n(stats.copies)} copies</div>` : ''}</div>
          <div class="tile"><div class="n">${n(stats.artists)}</div><div class="l">artists</div></div>
          <div class="tile"><div class="n">${n(stats.wanted)}</div><div class="l">on the wantlist</div></div>
          <div class="tile"><div class="n">${n(stats.addedLast30Days)}</div><div class="l">added in 30 days</div></div>
        </div>
        <div class="milestone">
          <div class="row"><span>Next stop: <b>${n(m.target)}</b></span><span class="muted">${n(m.toGo)} to go</span></div>
          <div class="bar" role="progressbar" aria-valuemin="0" aria-valuemax="${m.step}" aria-valuenow="${m.step - m.toGo}"><i style="width:${100 * (m.step - m.toGo) / m.step}%"></i></div>
        </div>
        ${state.value ? `<div class="value">Worth about <b>${esc(state.value.median)}</b><div class="jcard">Discogs estimate · ${esc(state.value.minimum)} to ${esc(state.value.maximum)}</div></div>` : ''}
      </section>

      ${wants.length ? `<section><h2 class="section-head">On your wantlist</h2>${strip(wants.map(item => ({ item })))}</section>` : ''}

      ${stats.formats.length ? `<section><h2 class="section-head">Formats</h2><div class="card flush rows">
        ${stats.formats.map(f => `<a class="row-btn" href="#/list/format/${encodeURIComponent(f.name)}"><span class="grow">
          <span style="display:flex;justify-content:space-between"><span>${esc(f.name)}</span><span class="count">${n(f.count)}</span></span>
          <div class="format-bar" style="width:${Math.max(3, 100 * f.count / mostFormat)}%;background:${formatColour[f.name]}"></div></span>${icons.chev}</a>`).join('')}
        ${stats.coloured.length ? `<a class="row-btn" href="#/list/coloured/"><span class="grow">Coloured vinyl</span><span class="count">${n(stats.coloured.length)}</span>${icons.chev}</a>` : ''}
      </div></section>` : ''}

      ${stats.decades.length ? `<section><h2 class="section-head">By decade</h2><div class="card">
        <div class="decades">${stats.decades.map(d => `<button data-href="#/list/decade/${d.decade}" aria-label="${d.name}: ${d.count} records">
          <span class="num">${d.count}</span><span class="col" style="height:${80 * d.count / mostDecade}%"></span><span class="lab">${d.name.slice(2)}</span></button>`).join('')}</div>
        ${stats.oldest ? `<button class="oldest" data-release="${stats.oldest.releaseId}">Oldest: <b>${esc(displayArtist(stats.oldest))} – ${esc(stats.oldest.title)}</b> (${stats.oldest.year})</button>` : ''}
      </div><p class="section-foot">Tap a bar to see those records.</p></section>` : ''}

      ${stats.addedByMonth.some(x => x.count) ? `<section><h2 class="section-head">Added in the last year</h2><div class="card">
        <div class="months">${stats.addedByMonth.map(x => `<button ${x.count ? `data-href="#/list/added/${x.name}"` : 'disabled'} aria-label="${monthLabel(x.name)}: ${x.count} added">
          <span class="col" style="height:${85 * x.count / mostMonth}%"></span><span class="lab">${monthLabel(x.name).slice(0, 1)}</span></button>`).join('')}</div>
      </div></section>` : ''}

      ${ranking('Most-owned artists', stats.topArtists, 'artist')}
      ${ranking('Favourite styles', stats.topStyles, 'style')}
      ${ranking('Top labels', stats.topLabels, 'label')}

      ${stats.duplicates.length ? `<section><h2 class="section-head">Doubles · ${stats.duplicates.length}</h2>${strip(stats.duplicates, true)}
        <p class="section-foot">${n(extra)} extra ${extra === 1 ? 'copy' : 'copies'}: swap or sell fodder.</p></section>` : ''}

      <p class="footnote">${state.syncing ? 'Refreshing from Discogs…' : `Updated ${ago(state.library.syncedAt)} · <button id="refresh">Refresh</button>`}</p>
    </div>`;

  document.getElementById('open-flow').onclick = () => openFlow(items, id => openRelease(id));
  document.getElementById('refresh')?.addEventListener('click', () => { sync(state.token, true); renderCrate(); });
}

function ago(iso) {
  const mins = Math.round((Date.now() - Date.parse(iso)) / 60000);
  if (mins < 2) return 'just now';
  if (mins < 60) return `${mins} minutes ago`;
  const h = Math.round(mins / 60);
  return h < 24 ? `${h} hour${h === 1 ? '' : 's'} ago` : new Date(iso).toLocaleDateString('en-AU', { day: 'numeric', month: 'short' });
}

// MARK: A list of records (a tapped stats row)

function renderList(type, value) {
  const filterValue = type === 'decade' ? Number(value) : value;
  const items = itemsMatching(state.library.items, { type, value: filterValue });
  const title = {
    decade: `The ${value}s`, coloured: 'Coloured vinyl',
    added: `Added in ${new Date(`${value}-01T00:00:00Z`).toLocaleString('en-AU', { month: 'long', year: 'numeric', timeZone: 'UTC' })}`,
  }[type] ?? value;
  app.innerHTML = `
    <div class="page">
      <a class="back-link" href="#">${icons.back} My crate</a>
      <div class="title-row"><h1>${esc(title)}</h1></div>
      <p class="section-foot" style="margin-top:-8px">${n(items.length)} record${items.length === 1 ? '' : 's'}</p>
      <div class="card flush rows" style="margin-top:12px">
        ${items.map(i => `<button class="record" data-release="${i.releaseId}">${cover(i, 'cover sm')}
          <span class="grow"><div class="t">${esc(cleanName(i.title))}</div><div class="a">${esc(displayArtist(i))}</div>
          <div class="jcard">${esc([formatOf(i.formats), i.year, vinylColour(i)].filter(Boolean).join(' · '))}</div></span></button>`).join('')}
      </div>
    </div>`;
}

// MARK: Settings

function renderSettings() {
  app.innerHTML = `
    <div class="page">
      <a class="back-link" href="#">${icons.back} My crate</a>
      <div class="title-row"><h1>Settings</h1></div>
      <section class="card">
        <p style="margin:0">Connected to Discogs as <b>${esc(state.library.username)}</b>.</p>
        <p class="muted" style="font-size:15px">Your collection was last fetched ${ago(state.library.syncedAt)}. It refreshes by itself every 12 hours.</p>
        <button class="primary" id="refresh-now">Refresh now</button>
      </section>
      <section class="card">
        <p style="margin:0 0 10px">Disconnecting removes your token and collection from this device. Nothing changes on Discogs.</p>
        <button class="link-btn" id="disconnect">Disconnect Discogs</button>
      </section>
      <p class="footnote">Add Crate to your home screen: Share → Add to Home Screen.</p>
    </div>`;
  document.getElementById('refresh-now').onclick = () => { location.hash = ''; sync(state.token, true); };
  document.getElementById('disconnect').onclick = () => {
    if (!confirm('Disconnect Discogs from this device?')) return;
    forget(); state.token = null; state.library = null; location.hash = ''; route();
  };
}

// MARK: Release details

async function openRelease(id) {
  const items = lib().items;
  const mine = items.filter(i => i.releaseId === id);
  const item = mine[0];
  if (!item) return;
  const owned = mine.filter(i => i.kind === 'collection').length;
  const wanted = mine.some(i => i.kind === 'wantlist');
  const colour = vinylColour(item);
  const fact = (k, v) => v ? `<div><span>${k}</span><span>${esc(v)}</span></div>` : '';
  const render = (full) => {
    sheet.innerHTML = `<div class="panel" role="dialog" aria-modal="true" aria-label="${esc(item.title)}">
      <div class="grab"></div>
      <button class="close link-btn" data-close>Done</button>
      ${cover(item, 'hero', true)}
      <h2>${esc(cleanName(item.title))}</h2>
      <div class="by">${esc(displayArtist(item))}</div>
      <div class="jcard">${esc([formatOf(item.formats), item.year, colour].filter(Boolean).join(' · '))}</div>
      ${state.guest ? '' : owned ? `<div class="owned-line">In your collection${owned > 1 ? ` (${owned} copies)` : ''}</div>`
              : wanted ? `<div class="owned-line" style="color:var(--wanted)">On your wantlist</div>` : ''}
      <div class="facts">
        ${fact('Label', item.labels[0] && [cleanName(item.labels[0]), item.catnos[0]].filter(Boolean).join(' · '))}
        ${fact('Format', item.formats.join(', '))}
        ${fact('Country', full?.country)}
        ${fact('Styles', (item.styles.length ? item.styles : item.genres).join(', '))}
        ${fact('Added', item.added && new Date(item.added).toLocaleDateString('en-AU', { day: 'numeric', month: 'long', year: 'numeric' }))}
      </div>
      ${full?.tracklist?.length ? `<div class="tracks">${full.tracklist.filter(t => t.type_ === 'track').map(t =>
        `<div><span class="pos">${esc(t.position)}</span><span>${esc(t.title)}</span><span class="dur">${esc(t.duration)}</span></div>`).join('')}</div>` : ''}
      <p class="footnote"><a href="https://www.discogs.com/release/${id}" target="_blank" rel="noopener">Open on Discogs</a></p>
    </div>`;
  };
  render(null);
  sheet.hidden = false;
  sheet.querySelector('[data-close]').focus();
  try { const full = await release(id, state.guest ? null : state.token); if (!sheet.hidden) render(full); } catch { /* offline: what we have is enough */ }
}
export { openRelease };

const closeSheet = () => { sheet.hidden = true; sheet.innerHTML = ''; };
sheet.addEventListener('click', e => { if (e.target === sheet || e.target.closest('[data-close]')) closeSheet(); });
document.addEventListener('keydown', e => { if (e.key === 'Escape' && !sheet.hidden) closeSheet(); });

// Taps on covers and bars anywhere on the page.
app.addEventListener('click', e => {
  const r = e.target.closest('[data-release]');
  if (r) return openRelease(Number(r.dataset.release));
  const h = e.target.closest('[data-href]');
  if (h) location.hash = h.dataset.href;
});

// MARK: A shared shelf (what friends see)

const guestKey = u => `crate.shelf.${u.toLowerCase()}`;

async function renderShelf(username, sub) {
  if (state.guest?.username !== username) {
    let saved = null;
    try { saved = JSON.parse(sessionStorage.getItem(guestKey(username))); } catch {}
    state.guest = { username, library: saved, error: null, loading: !saved };
    if (!saved) {
      app.innerHTML = `<div class="page"><div class="connect"><img class="logo" src="icons/icon-192.png" alt="">
        <h1>${esc(username)}'s crate</h1><div class="progress"><p id="shelf-progress">Fetching the collection from Discogs…</p></div></div></div>`;
      try {
        const library = await publicLibrary(username, (done, total, kind) => {
          const p = document.getElementById('shelf-progress');
          if (p) p.textContent = kind === 'collection' ? `Fetching the collection… ${n(done)} of ${n(total)}` : 'Fetching the wantlist…';
        });
        state.guest.library = library;
        try { sessionStorage.setItem(guestKey(username), JSON.stringify(library)); } catch {}
      } catch (err) {
        state.guest.error = err.message;
      }
      state.guest.loading = false;
      if (!location.hash.startsWith(`#/u/${encodeURIComponent(username)}`)) return;
    }
  }
  const g = state.guest;
  if (g.error || !g.library) {
    app.innerHTML = `<div class="page"><div class="connect"><img class="logo" src="icons/icon-192.png" alt="">
      <h1>${esc(username)}'s crate</h1><p class="error">${esc(g.error ?? "Couldn't load this collection.")}</p>
      <p>If it's yours: on Discogs, go to Settings → Privacy and make your collection and wantlist public.</p></div></div>`;
    return;
  }
  const base = `#/u/${encodeURIComponent(username)}`;
  const uniq = kind => [...new Map(g.library.items.filter(i => i.kind === kind).map(i => [i.releaseId, i])).values()];
  const owned = uniq('collection').sort((a, b) => sortKey(a).localeCompare(sortKey(b)));
  const wants = uniq('wantlist').sort((a, b) => sortKey(a).localeCompare(sortKey(b)));
  const gifts = sub === 'gifts';
  const row = (i, giftLine) => `<button class="record" data-release="${i.releaseId}">${cover(i, 'cover sm')}
    <span class="grow"><div class="t">${esc(cleanName(i.title))}</div><div class="a">${esc(displayArtist(i))}</div>
    <div class="jcard">${esc(giftLine ? [i.formats.join(', '), i.year, i.catnos[0]].filter(Boolean).join(' · ')
                                      : [formatOf(i.formats), i.year, vinylColour(i)].filter(Boolean).join(' · '))}</div></span></button>`;
  app.innerHTML = `
    <div class="page">
      <div class="title-row">
        <h1>${esc(username)}'s ${gifts ? 'wantlist' : 'crate'}</h1>
        ${gifts ? '' : `<button class="flow-btn" id="open-flow" aria-label="Cover Flow: flip through the crate">${icons.flow}</button>`}
      </div>
      <div class="tabs" role="tablist">
        <a role="tab" aria-selected="${!gifts}" href="${base}">Collection · ${n(owned.length)}</a>
        <a role="tab" aria-selected="${gifts}" href="${base}/gifts">Wantlist · ${n(wants.length)}</a>
      </div>
      ${gifts ? `<p class="section-foot">Thinking of a gift? These are the exact pressings wanted: the format line says which one (colour, catalogue number). Anything here isn't owned yet.</p>`
              : `<input class="field" id="shelf-search" type="search" placeholder="Search ${n(owned.length)} records" autocomplete="off">`}
      <div class="card flush rows" id="shelf-rows">${(gifts ? wants : owned).map(i => row(i, gifts)).join('') || '<p class="muted" style="padding:16px">Nothing here yet.</p>'}</div>
      <p class="footnote">From Discogs, updated ${ago(g.library.syncedAt)}. Made with Crate.</p>
    </div>`;
  document.getElementById('open-flow')?.addEventListener('click', () => openFlow(g.library.items, id => openRelease(id)));
  const search = document.getElementById('shelf-search');
  if (search) search.oninput = () => {
    const q = search.value.trim().toLowerCase();
    const hits = q ? owned.filter(i => `${i.artist} ${i.title} ${i.labels.join(' ')}`.toLowerCase().includes(q)) : owned;
    document.getElementById('shelf-rows').innerHTML = hits.slice(0, 300).map(i => row(i, false)).join('') || '<p class="muted" style="padding:16px">No matches.</p>';
  };
}

// MARK: Start

// The phone hands over her token in the fragment (#t=…), which never reaches a server.
// Keep it, take it out of the address bar, and download her collection.
if (location.hash.startsWith('#t=')) {
  const token = decodeURIComponent(location.hash.slice(3));
  history.replaceState(null, '', location.pathname);
  if (token && token !== state.token) { state.library = null; sync(token); }
}

if (!location.hash.startsWith('#/u/')) route();
if (state.token && state.library) {
  if (isStale(state.library)) sync(state.token, true);
  loadValue();
}
if ('serviceWorker' in navigator && location.protocol === 'https:') navigator.serviceWorker.register('sw.js');
