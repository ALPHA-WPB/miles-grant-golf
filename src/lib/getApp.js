// iPhone visitors to the website are offered the App Store app before the sign-in buttons (owner, 2026-12-23).
export const APP_STORE_URL = 'https://apps.apple.com/app/id6841231327';
const KEY = 'mgg_use_website';   // "Continue on the website" was tapped: don't ask again in this browser

/** iPhone browser only: not Android or computers (no app for them), not the site saved to the Home Screen, and not
    someone who already chose the website, here or with "Add on the website" on a friend's invite. */
export function offerApp() {
  if (!/iPhone/.test(navigator.userAgent)) return false;
  if (navigator.standalone || matchMedia('(display-mode: standalone)').matches) return false;
  try { return !localStorage.getItem(KEY) && !localStorage.getItem('mgg_pending_friend'); } catch { return true; }
}
export function chooseWebsite() {
  try { localStorage.setItem(KEY, '1'); } catch { /* private mode: asked again next time */ }
}
