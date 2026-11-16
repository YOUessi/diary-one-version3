/* Restore appearance before styles paint. Only this demo's isolated storage is read. */
(() => {
  'use strict';
  let appearance = 'light';
  try {
    const saved = JSON.parse(localStorage.getItem('nexleap-web1029-062-v1') || 'null');
    if (saved?.version === 62 && saved.appearance === 'dark') appearance = 'dark';
  } catch (_) { /* A blocked store keeps the accessible light default. */ }
  document.documentElement.dataset.theme = appearance;
  document.documentElement.style.colorScheme = appearance;
})();
