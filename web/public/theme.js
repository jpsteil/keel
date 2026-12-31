// The page's colours. Loaded before anything is drawn, so that the page
// never shows in one theme and then changes to another.
(() => {
  const names = {
    keel: 'Keel', system: 'System', light: 'Light', dark: 'Dark', slate: 'Slate', lagoon: 'Lagoon', forest: 'Forest', plum: 'Plum', mocha: 'Mocha', graphite: 'Graphite',
  };
  const KEY = 'keel.theme';
  const night = matchMedia('(prefers-color-scheme: dark)');
  // A browser can refuse to keep anything. Then it lasts until the page is closed
  let now = 'keel';
  const read = () => { try { now = localStorage.getItem(KEY) || 'keel'; } catch { /* as it was */ } if (!Object.hasOwn(names, now)) now = 'keel'; };
  const put = () => { document.documentElement.dataset.theme = now === 'system' ? (night.matches ? 'dark' : 'light') : now; };
  read();
  put();
  night.addEventListener('change', put);
  // Chosen in another window
  addEventListener('storage', (e) => { if (e.key === KEY || e.key === null) { read(); put(); } });
  window.keelTheme = {
    names,
    chosen: () => now,
    wear: (id) => { now = id; try { localStorage.setItem(KEY, id); } catch { /* not kept */ } put(); },
  };
})();
