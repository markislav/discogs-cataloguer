// Cover Flow: flip through her collection one cover at a time. The middle cover faces her, the others
// tilt away, and each format looks like itself: LP and 7" sleeves whose record slides out (in its own
// colour for coloured vinyl), CD jewel cases with a silver disc, cassettes coming out of the open edge
// of a clear case, DVD cases. Tap the middle cover to turn it over. Only the cards near the middle are
// in the page at any time, so 1,000+ records stay smooth.
import { cleanName, displayArtist, largeCover, mediumOf, sortKey, letterOf, vinylColour, swatch } from './core.js';

const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const clamp = (x, a, b) => Math.max(a, Math.min(b, x));
const SHELVES = [['all', 'All'], ['vinyl', 'Vinyl'], ['cd', 'CD'], ['tape', 'Tape'], ['dvd', 'DVD']];
const holds = (shelf, m) => shelf === 'all' || (shelf === 'vinyl' ? m === 'lp' || m === 'single'
  : shelf === 'cd' ? m === 'cd' : shelf === 'tape' ? m === 'cassette' : m === 'dvd');
const SIZE = { lp: [240, 240], other: [240, 240], single: [168, 168], cd: [216, 192], cassette: [140, 216], dvd: [164, 230] };
const FORMAT = { lp: 'Vinyl', single: '7" single', cd: 'CD', cassette: 'Cassette', dvd: 'DVD', other: 'Other' };

export function openFlow(items, onDetails) {
  const root = document.getElementById('flow');
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;

  // One record per release, with how many copies she has, A to Z by artist.
  const byId = new Map();
  for (const item of items) {
    if (item.kind !== 'collection') continue;
    const r = byId.get(item.releaseId);
    if (r) r.copies++;
    else byId.set(item.releaseId, { item, copies: 1, medium: mediumOf(item), key: sortKey(item), letter: letterOf(item), colour: vinylColour(item) });
  }
  const all = [...byId.values()].sort((a, b) => a.key.localeCompare(b.key) || a.item.title.localeCompare(b.item.title));
  const newestOf = list => list.reduce((best, r) => (!best || (r.item.added ?? '') > (best.item.added ?? '') ? r : best), null);
  const newest = newestOf(all);
  const shelves = SHELVES.filter(([id]) => id === 'all' || all.some(r => holds(id, r.medium)));

  root.innerHTML = `
    <div class="flow-top">
      <span></span><h2>Cover Flow</h2><button class="done" data-done>Done</button>
    </div>
    ${shelves.length > 2 ? `<div class="segments" role="tablist">${shelves.map(([id, label]) =>
      `<button role="tab" data-shelf="${id}">${label}</button>`).join('')}</div>` : ''}
    <div class="stage" tabindex="0" aria-label="Covers. Use the arrow keys to flip through."></div>
    <button class="caption" data-caption></button>
    <div class="az" aria-label="A to Z"></div>`;
  root.hidden = false;
  document.body.style.overflow = 'hidden';

  const stage = root.querySelector('.stage');
  const caption = root.querySelector('[data-caption]');
  const az = root.querySelector('.az');

  let shown = [], pos = 0, target = 0, nodes = new Map(), centre = -1, flipped = false, raf = 0, settleTimer = 0;
  let slot = 250, k = 1;

  function measure() {
    slot = clamp(window.innerWidth * 0.6, 170, 280);
    k = slot / 250;
    stage.style.height = `${Math.round(slot * 1.2 + 34)}px`;
  }

  function fill(shelf, startId) {
    shown = all.filter(r => holds(shelf, r.medium));
    for (const el of nodes.values()) el.remove();
    nodes.clear();
    root.querySelectorAll('[data-shelf]').forEach(b => b.setAttribute('aria-selected', b.dataset.shelf === shelf));
    // Opens on her latest addition when it's on this tab, else the newest on the tab.
    const start = shown.findIndex(r => r.item.releaseId === startId);
    pos = target = start >= 0 ? start : Math.max(0, shown.indexOf(newestOf(shown)));
    centre = -1;
    const letters = [...new Set(shown.map(r => r.letter))];
    az.innerHTML = letters.length > 3 ? letters.map(l => `<span data-letter="${l}">${l}</span>`).join('') : '';
    layout();
    clearTimeout(settleTimer);
    settleTimer = setTimeout(() => { if (!reduce) nodes.get(centre)?.classList.add('settled'); }, 450);
  }

  // MARK: Cards

  function card(r) {
    const [w, h] = SIZE[r.medium].map(x => Math.round(x * k));
    const el = document.createElement('div');
    el.className = `fc m-${r.medium}`;
    el.style.width = `${w}px`; el.style.height = `${h}px`;
    el.style.marginLeft = `${-w / 2}px`;
    const thumb = r.item.thumb ?? r.item.cover;
    const back = [
      r.item.year && `Released ${r.item.year}`,
      r.item.labels[0] && [cleanName(r.item.labels[0]), r.item.catnos[0]].filter(Boolean).join(' · '),
      r.colour && `Colour: ${r.colour}`,
      r.copies > 1 && `You have ${r.copies} copies`,
    ].filter(Boolean);
    el.innerHTML = `
      <div class="floor"></div>
      <div class="spin">
        <div class="front">
          <div class="case">${thumb ? `<img class="art" src="${esc(thumb)}" alt="" draggable="false" decoding="async">` : '<div class="art blank"></div>'}</div>
        </div>
        <div class="back">
          <b>${esc(cleanName(r.item.title))}</b><span class="muted">${esc(displayArtist(r.item))}</span><hr>
          ${back.map(f => `<span class="fact">${esc(f)}</span>`).join('')}
          <button class="details" data-details>Details</button>
        </div>
      </div>`;
    return el;
  }

  /** The record, disc or tape that slides out: only ever drawn for the middle card. */
  function insert(r) {
    if (r.medium === 'dvd') return null;
    const el = document.createElement('div');
    if (r.medium === 'cd') el.className = 'disc cd';
    else if (r.medium === 'cassette') {
      el.className = 'shell';
      el.innerHTML = `<div class="label">${esc(cleanName(r.item.title))}</div><div class="window"><i></i><i></i></div>`;
    } else {
      const name = (r.colour ?? '').toLowerCase();
      el.className = 'disc vinyl';
      if (name.includes('picture')) {
        el.classList.add('picture');
        el.style.backgroundImage = `url("${largeCover(r.item)}")`;
      } else {
        if (r.colour) el.style.setProperty('--vinyl', swatch(r.colour) ?? '#111');
        if (/clear|transparent|crystal|translucent/.test(name)) el.classList.add('clear');
        if (/splatter|marble|swirl/.test(name)) el.classList.add('marble');
      }
    }
    return el;
  }

  /** x offset, tilt and size for a card d places from the middle. */
  function place(d) {
    if (reduce) return { x: d * slot * 0.75, rot: 0, scale: 1 };
    const a = Math.abs(d), s = Math.sign(d);
    const x = s * (Math.min(a, 1) * slot * 0.62 + Math.max(0, a - 1) * slot * 0.3);
    return { x, rot: clamp(d, -1, 1) * 58, scale: 1 - Math.min(a, 1) * 0.12 };
  }

  function layout() {
    const lo = Math.max(0, Math.floor(pos) - 7), hi = Math.min(shown.length - 1, Math.ceil(pos) + 7);
    for (const [i, el] of nodes) if (i < lo || i > hi) { el.remove(); nodes.delete(i); }
    for (let i = lo; i <= hi; i++) {
      let el = nodes.get(i);
      if (!el) { el = card(shown[i]); el.dataset.index = i; nodes.set(i, el); stage.appendChild(el); }
      const d = i - pos, p = place(d);
      el.style.transform = `translateX(${p.x}px) rotateY(${p.rot}deg) scale(${p.scale})`;
      el.style.zIndex = String(1000 - Math.round(Math.abs(d) * 10));
    }
    const c = clamp(Math.round(pos), 0, shown.length - 1);
    if (c !== centre && shown.length) setCentre(c);
  }

  /** Turn the middle card over: edge-on, swap faces, back to flat. */
  let turning = false;
  function turn(el) {
    if (!el || turning) return;
    flipped = !flipped;
    if (reduce) { el.classList.toggle('flipped', flipped); return; }
    turning = true;
    el.classList.add('turning');
    setTimeout(() => {
      el.classList.toggle('flipped', flipped);
      el.classList.remove('turning');
      setTimeout(() => { turning = false; }, 200);
    }, 180);
  }

  function setCentre(c) {
    const old = nodes.get(centre);
    if (old) { old.classList.remove('settled', 'centre', 'flipped', 'turning'); old.querySelector('.disc, .shell')?.remove(); }
    centre = c; flipped = false;
    const r = shown[c], el = nodes.get(c);
    if (el) {
      el.classList.add('centre');
      const extra = insert(r);
      if (extra) el.querySelector('.front').prepend(extra);
    }
    // Full-size covers for the middle and the two either side.
    for (let i = c - 2; i <= c + 2; i++) sharpen(i);
    caption.innerHTML = `
      ${r.item.releaseId === newest?.item.releaseId ? '<span class="latest">Your latest addition</span>' : ''}
      <span class="t">${esc(cleanName(r.item.title))}</span>
      <span class="a">${esc(displayArtist(r.item))}</span>
      <span class="jcard">${esc([FORMAT[r.medium], r.item.year, r.colour, r.copies > 1 && `${r.copies} copies`].filter(Boolean).join(' · '))}</span>`;
    az.querySelectorAll('span').forEach(s => s.classList.toggle('on', s.dataset.letter === r.letter));
    navigator.vibrate?.(4);
  }

  function sharpen(i) {
    const el = nodes.get(i), r = shown[i];
    if (!el || !r?.item.cover || el.dataset.sharp) return;
    el.dataset.sharp = '1';
    const img = new Image();
    img.onload = () => { const art = el.querySelector('img.art'); if (art) art.src = img.src; };
    img.src = r.item.cover;
  }

  // MARK: Motion

  function animate() {
    cancelAnimationFrame(raf);
    clearTimeout(settleTimer);
    nodes.get(centre)?.classList.remove('settled');
    const step = () => {
      const diff = target - pos;
      if (Math.abs(diff) < 0.002) {
        pos = target; layout();
        settleTimer = setTimeout(() => { if (!reduce) nodes.get(centre)?.classList.add('settled'); }, 300);
        return;
      }
      pos += diff * 0.2;
      layout();
      raf = requestAnimationFrame(step);
    };
    raf = requestAnimationFrame(step);
  }
  const go = i => { target = clamp(Math.round(i), 0, shown.length - 1); animate(); };

  // Drag and flick.
  let drag = null;
  stage.addEventListener('pointerdown', e => {
    if (e.target.closest('[data-details]')) return;
    drag = { x: e.clientX, pos, t: performance.now(), v: 0, lastX: e.clientX, moved: false };
    stage.setPointerCapture(e.pointerId);
  });
  stage.addEventListener('pointermove', e => {
    if (!drag) return;
    const dx = e.clientX - drag.x;
    if (Math.abs(dx) > 6) drag.moved = true;
    if (!drag.moved) return;
    const now = performance.now(), per = slot * 0.42;
    drag.v = 0.8 * drag.v + 0.2 * ((drag.lastX - e.clientX) / per) / Math.max(1, now - drag.t) * 1000;
    drag.t = now; drag.lastX = e.clientX;
    cancelAnimationFrame(raf);
    nodes.get(centre)?.classList.remove('settled');
    pos = clamp(drag.pos - dx / per, -0.4, shown.length - 0.6);
    target = pos;
    layout();
  });
  stage.addEventListener('pointerup', e => {
    if (!drag) return;
    const d = drag; drag = null;
    if (d.moved) return go(pos + clamp(d.v, -30, 30) * 0.18);
    const el = document.elementFromPoint(e.clientX, e.clientY)?.closest('.fc');
    if (!el) return;
    const i = Number(el.dataset.index);
    if (i === centre) turn(el);
    else go(i);
  });
  stage.addEventListener('pointercancel', () => { if (drag) { drag = null; go(pos); } });

  // Trackpads and mouse wheels.
  let wheelTimer = 0;
  stage.addEventListener('wheel', e => {
    e.preventDefault();
    const delta = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
    cancelAnimationFrame(raf);
    pos = clamp(pos + delta / (slot * 0.5), 0, shown.length - 1);
    target = pos; layout();
    clearTimeout(wheelTimer);
    wheelTimer = setTimeout(() => go(pos), 120);
  }, { passive: false });

  stage.addEventListener('click', e => {
    if (e.target.closest('[data-details]')) onDetails(shown[centre].item.releaseId);
  });

  function onKey(e) {
    if (!document.getElementById('sheet').hidden) return;
    if (e.key === 'ArrowRight') go(target + 1);
    else if (e.key === 'ArrowLeft') go(target - 1);
    else if (e.key === 'Escape') close();
    else if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); turn(nodes.get(centre)); }
  }
  document.addEventListener('keydown', onKey);

  // A to Z: slide a finger along the letters.
  const scrub = e => {
    const s = document.elementFromPoint(e.clientX, az.getBoundingClientRect().top + 10)?.closest('[data-letter]');
    if (!s) return;
    const i = shown.findIndex(r => r.letter === s.dataset.letter);
    if (i >= 0 && i !== centre) { cancelAnimationFrame(raf); pos = target = i; layout(); animate(); }
  };
  az.addEventListener('pointerdown', e => { az.setPointerCapture(e.pointerId); az.classList.add('scrubbing'); scrub(e); });
  az.addEventListener('pointermove', e => { if (az.classList.contains('scrubbing')) scrub(e); });
  az.addEventListener('pointerup', () => az.classList.remove('scrubbing'));

  caption.onclick = () => shown[centre] && onDetails(shown[centre].item.releaseId);
  root.querySelectorAll('[data-shelf]').forEach(b => b.onclick = () => fill(b.dataset.shelf, newest?.item.releaseId));
  const onResize = () => { measure(); for (const el of nodes.values()) el.remove(); nodes.clear(); centre = -1; layout(); };
  window.addEventListener('resize', onResize);

  function close() {
    root.hidden = true; root.innerHTML = '';
    document.body.style.overflow = '';
    document.removeEventListener('keydown', onKey);
    window.removeEventListener('resize', onResize);
    cancelAnimationFrame(raf); clearTimeout(settleTimer);
  }
  root.querySelector('[data-done]').onclick = close;

  measure();
  fill('all', newest?.item.releaseId);
  stage.focus({ preventScroll: true });
}
