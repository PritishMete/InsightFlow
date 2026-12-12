(() => {
  'use strict';
  if (location.origin !== 'https://insightflow-3e8.pages.dev') return;

  // Best effort only. Never hold up Flutter or send workspace credentials.
  const key = 'insightflow.lastWarmup';
  const interval = 5 * 60 * 1000;
  let last = 0;
  let pending = false;
  async function warm() {
    if (pending || document.visibilityState !== 'visible' || navigator.onLine === false) return;
    const now = Date.now();
    try {
      const shared = Number(localStorage.getItem(key));
      if (shared > last && shared <= now) last = shared;
    } catch { /* Storage may be disabled. */ }
    if (last && now >= last && now - last < interval) return;
    last = now;
    pending = true;
    try { localStorage.setItem(key, String(now)); } catch {}
    try {
      await fetch('https://insightflow-api.jaiphotoshoot.workers.dev/health', {
        credentials: 'omit', referrerPolicy: 'no-referrer', cache: 'no-store',
        redirect: 'error',
      });
    } catch { /* Normal API requests handle connectivity errors. */ }
    finally { pending = false; }
  }
  document.addEventListener('visibilitychange', warm);
  window.addEventListener('pageshow', warm);
  window.addEventListener('online', warm);
  warm();
})();
