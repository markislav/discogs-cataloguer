// The crate's logic, ported from the iPhone app's CatalogCore (DisplayName, DiscogsClient.libraryItem,
// VinylColour, CrateStats). Keep the two in step: the rules came from her real records.

/** Names as she'd write them: Discogs adds " (2)" to tell same-named artists apart, and "*" for variants. */
export function cleanName(s = '') {
  return s.replace(/\s*\(\d+\)(?=$|\s*[-–,&/]|\s)/g, '').replace(/\*(?=$|\s*[-–,&/]|\s)/g, '');
}

/** One collection or wantlist entry from Discogs, flattened like the app's DiscogsItem. */
export function libraryItem(r, kind) {
  const b = r.basic_information ?? r;
  const id = b.id ?? r.id;
  if (!id) return null;
  // The free text holds the vinyl colour ("Translucent 'Beer Bottle'").
  const formats = (b.formats ?? []).flatMap(f => [f.name, ...(f.descriptions ?? []), f.text].filter(Boolean));
  const cover = b.cover_image && !b.cover_image.includes('spacer.gif') ? b.cover_image : null;
  return {
    kind, releaseId: id,
    masterId: b.master_id > 0 ? b.master_id : null,
    artist: (b.artists ?? []).map(a => a.name).filter(Boolean).join(', '),
    title: b.title ?? '',
    year: b.year > 0 ? b.year : null,
    formats,
    catnos: (b.labels ?? []).map(l => l.catno).filter(c => c && c.toLowerCase() !== 'none'),
    labels: (b.labels ?? []).map(l => l.name).filter(Boolean),
    genres: b.genres ?? [], styles: b.styles ?? [],
    thumb: b.thumb || null, cover,
    added: r.date_added ?? null,
  };
}

export const displayArtist = i => cleanName(i.artist);
export const largeCover = i => i.cover ?? i.thumb;

// MARK: Coloured vinyl

const hues = new Set(('red blue green yellow orange purple violet pink white black gold silver grey brown cream bone beige ' +
  'teal turquoise aqua magenta maroon burgundy cyan lilac lavender mint olive navy tan peach coral ruby sapphire emerald ' +
  'amber jade indigo cobalt crimson scarlet rose sky ocean sea sand cherry lemon lime tangerine coke beer bottle milky ' +
  'ivory oxblood blood bubblegum caramel honey mustard rust copper bronze opal pearl seafoam forest glass clear ' +
  'translucent smoke smoky crystal glitter metallic neon').split(' '));
const patterns = new Set('splatter marble swirl galaxy haze sunburst starburst picture zoetrope glow opaque split colour coloured variant tie dye'.split(' '));
const swaps = { gray: 'grey', golden: 'gold', transparent: 'clear', marbled: 'marble', splattered: 'splatter', colours: 'colour' };

function words(text) {
  return text.toLowerCase()
    // A "White Label" is a promo pressing with a blank label, not white vinyl.
    .replace(/white[ -]?labels?/g, 'promo')
    .replace(/colored/g, 'coloured').replace(/color/g, 'colour')
    .split(/[^\p{L}]+/u).filter(Boolean).map(w => swaps[w] ?? w);
}

/** Discogs' colour text for a release ("Beer Bottle Translucent"), or null. */
export function colourName(formats) {
  const hit = formats.find(f => {
    const w = words(f);
    return w.some(x => hues.has(x) || (patterns.has(x) && x !== 'colour')) || (w.includes('coloured') && w.length <= 3);
  });
  return hit ? hit.trim().replace(/^\[|\]$/g, '') : null;
}

/** Anything but plain black (picture discs count). */
export function isColoured(formats) {
  const w = new Set(formats.flatMap(words));
  if (w.has('coloured')) return true;
  return [...w].some(x => (hues.has(x) || patterns.has(x)) && !['black', 'colour', 'variant'].includes(x));
}

/** The colour of a coloured pressing, for its caption and its disc; null for black. */
export function vinylColour(item) {
  const parts = item.formats.flatMap(f => f.split(', '));
  return isColoured(parts) ? colourName(parts) : null;
}

/** A paint colour for Discogs' colour words ("Red Translucent" → red). */
export function swatch(name) {
  const table = [
    [['red', 'ruby', 'crimson', 'scarlet', 'cherry', 'blood', 'oxblood', 'burgundy', 'maroon'], '#d8283a'],
    [['blue', 'cobalt', 'sapphire', 'navy', 'sky', 'ocean', 'sea', 'cyan', 'aqua', 'turquoise', 'teal'], '#2f6fe0'],
    [['green', 'emerald', 'jade', 'mint', 'lime', 'olive', 'forest', 'seafoam', 'coke'], '#2fa55a'],
    [['yellow', 'lemon', 'mustard', 'honey'], '#f2c81f'],
    [['gold', 'amber', 'beer', 'caramel', 'bronze', 'copper'], '#d9902a'],
    [['orange', 'tangerine', 'peach', 'coral', 'rust'], '#f07a1a'],
    [['purple', 'violet', 'lilac', 'lavender', 'indigo', 'magenta'], '#8a43c9'],
    [['pink', 'rose', 'bubblegum'], '#f25ea6'],
    [['white', 'cream', 'bone', 'ivory', 'milky', 'pearl', 'opal'], '#f3f1ec'],
    [['silver', 'grey', 'gray', 'smoke', 'smoky'], '#9a9a9f'],
    [['brown', 'tan', 'sand', 'beige'], '#8a5a34'],
    [['clear', 'transparent', 'crystal', 'glass'], 'rgba(220,220,230,.35)'],
    [['black'], '#111'],
  ];
  for (const w of (name ?? '').toLowerCase().split(/[^\p{L}]+/u)) {
    const hit = table.find(([ws]) => ws.includes(w));
    if (hit) return hit[1];
  }
  return null;
}

// MARK: Formats

/** Vinyl, CD, Cassette, DVD or Other, as My crate counts them. */
export function formatOf(formats) {
  const f = new Set(formats.map(x => x.toLowerCase()));
  if (f.has('vinyl') || f.has('lp') || f.has('shellac')) return 'Vinyl';
  if (f.has('cd') || f.has('cdr') || f.has('sacd')) return 'CD';
  if (f.has('cassette')) return 'Cassette';
  if (f.has('dvd') || f.has('blu-ray') || f.has('vhs') || f.has('dvdr')) return 'DVD';
  return 'Other';
}

/** How Cover Flow draws it: lp, single, cd, cassette, dvd or other. */
export function mediumOf(item) {
  const f = new Set(item.formats.flatMap(x => x.split(', ')).map(x => x.toLowerCase()));
  if (f.has('cassette')) return 'cassette';
  if (f.has('cd') || f.has('cdr') || f.has('sacd')) return 'cd';
  if (f.has('dvd') || f.has('blu-ray') || f.has('dvdr')) return 'dvd';
  if (f.has('vinyl') || f.has('lp')) return f.has('7"') || (f.has('10"') && !f.has('lp')) ? 'single' : 'lp';
  return 'other';
}

/** Artist without a leading "The", for A to Z. */
export function sortKey(item) {
  const a = displayArtist(item).toLowerCase();
  return a.startsWith('the ') ? a.slice(4) : a;
}

/** The A to Z letter it files under ("#" for numbers and symbols). */
export function letterOf(item) {
  const c = sortKey(item).normalize('NFD').replace(/[\u0300-\u036f]/g, '').charAt(0).toUpperCase();
  return /[A-Z]/.test(c) ? c : '#';
}

// MARK: Stats

function ranked(names) {
  const counts = new Map();
  for (const n of names) if (n) counts.set(n, (counts.get(n) ?? 0) + 1);
  // Map keeps first-seen order, and sort is stable, so ties stay in that order.
  return [...counts].sort((a, b) => b[1] - a[1]).map(([name, count]) => ({ name, count }));
}

const uniqueOwned = items => {
  const seen = new Set();
  return items.filter(i => i.kind === 'collection' && !seen.has(i.releaseId) && seen.add(i.releaseId));
};
const byArtistThenYear = (a, b) => {
  const aa = displayArtist(a).toLowerCase(), ba = displayArtist(b).toLowerCase();
  return aa !== ba ? (aa < ba ? -1 : 1) : (a.year ?? 0) - (b.year ?? 0);
};

/** Fun numbers about the collection, like the app's CrateStats. */
export function crateStats(items, now = new Date()) {
  const owned = items.filter(i => i.kind === 'collection');
  const unique = uniqueOwned(items);
  const artistNames = unique.map(displayArtist);
  const notVarious = artistNames.filter(n => n.toLowerCase() !== 'various');

  const decadeCounts = new Map();
  for (const y of unique.map(i => i.year).filter(y => y > 1800)) {
    const d = Math.floor(y / 10) * 10;
    decadeCounts.set(d, (decadeCounts.get(d) ?? 0) + 1);
  }

  const months = [];
  for (let back = 11; back >= 0; back--) {
    const d = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - back, 1));
    months.push(`${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`);
  }
  const addedMonths = unique.map(i => i.added?.slice(0, 7)).filter(Boolean);
  const perMonth = new Map();
  for (const m of addedMonths) perMonth.set(m, (perMonth.get(m) ?? 0) + 1);

  const cutoff = now.getTime() - 30 * 864e5;
  const copyCounts = new Map();
  for (const i of owned) copyCounts.set(i.releaseId, (copyCounts.get(i.releaseId) ?? 0) + 1);

  const records = unique.length;
  return {
    records,
    copies: owned.length,
    wanted: new Set(items.filter(i => i.kind === 'wantlist').map(i => i.releaseId)).size,
    artists: new Set(artistNames.map(n => n.toLowerCase())).size - (artistNames.some(n => n.toLowerCase() === 'various') ? 1 : 0),
    formats: ranked(unique.map(i => formatOf(i.formats))),
    decades: [...decadeCounts.keys()].sort((a, b) => a - b).map(d => ({ name: `${d}s`, decade: d, count: decadeCounts.get(d) })),
    topArtists: ranked(notVarious).slice(0, 10),
    topLabels: ranked(unique.map(i => i.labels[0] && cleanName(i.labels[0]))
      .filter(l => l && l.toLowerCase() !== 'not on label')).slice(0, 10),
    topStyles: ranked(unique.flatMap(i => (i.styles.length ? i.styles : i.genres))).slice(0, 10),
    addedByMonth: months.map(m => ({ name: m, count: perMonth.get(m) ?? 0 })),
    addedLast30Days: unique.filter(i => {
      const t = i.added ? Date.parse(i.added) : NaN;
      return t >= cutoff && t <= now.getTime() + 864e5;
    }).length,
    duplicates: unique.map(item => ({ item, copies: copyCounts.get(item.releaseId) ?? 1 }))
      .filter(d => d.copies > 1)
      .sort((a, b) => b.copies - a.copies || (a.item.title < b.item.title ? -1 : 1)),
    oldest: unique.filter(i => i.year > 1800).reduce((o, i) => (!o || i.year < o.year ? i : o), null),
    coloured: owned.filter(i => formatOf(i.formats) === 'Vinyl' && isColoured(i.formats)),
    milestone() {
      const step = records < 100 ? 25 : 100;
      const target = (Math.floor(records / step) + 1) * step;
      return { target, toGo: target - records, step };
    },
  };
}

/** Owned releases (each once) that a tapped stats row counts. */
export function itemsMatching(items, filter) {
  const pick = {
    artist: i => displayArtist(i).toLowerCase() === filter.value.toLowerCase(),
    style: i => (i.styles.length ? i.styles : i.genres).includes(filter.value),
    label: i => i.labels[0] && cleanName(i.labels[0]) === filter.value,
    decade: i => i.year > 1800 && Math.floor(i.year / 10) * 10 === filter.value,
    format: i => formatOf(i.formats) === filter.value,
    added: i => i.added?.startsWith(filter.value),
    coloured: i => formatOf(i.formats) === 'Vinyl' && isColoured(i.formats),
  }[filter.type];
  return uniqueOwned(items).filter(pick).sort(byArtistThenYear);
}
