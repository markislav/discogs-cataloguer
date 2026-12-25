// Her collection lives in the browser, so the crate opens at once and works with no signal.
const KEY = 'crate.library', TOKEN = 'crate.token';

export const savedToken = () => localStorage.getItem(TOKEN);
export const saveToken = t => localStorage.setItem(TOKEN, t);

export function savedLibrary() {
  try { return JSON.parse(localStorage.getItem(KEY)); } catch { return null; }
}
export function saveLibrary(lib) {
  try { localStorage.setItem(KEY, JSON.stringify(lib)); return true; } catch { return false; }
}
export function forget() {
  localStorage.removeItem(KEY);
  localStorage.removeItem(TOKEN);
}
/** Older than 12 hours: refresh quietly in the background. */
export const isStale = lib => !lib || Date.now() - Date.parse(lib.syncedAt) > 12 * 3600e3;
