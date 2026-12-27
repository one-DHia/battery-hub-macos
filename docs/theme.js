(() => {
  const key = 'bh-theme';
  const root = document.documentElement;
  const saved = localStorage.getItem(key);
  if (saved === 'light' || saved === 'dark') {
    root.setAttribute('data-theme', saved);
  }
  window.toggleTheme = () => {
    const current =
      root.getAttribute('data-theme') ||
      (window.matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark');
    const next = current === 'dark' ? 'light' : 'dark';
    root.setAttribute('data-theme', next);
    localStorage.setItem(key, next);
  };
  window.copySha = (btn, text) => {
    navigator.clipboard?.writeText(text).then(() => {
      const prev = btn.getAttribute('data-label') || 'Copy';
      btn.textContent = 'Copied';
      setTimeout(() => { btn.textContent = prev; }, 1600);
    });
  };
})();
