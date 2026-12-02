const toggles = document.querySelectorAll('.plan-demo-toggle');
const prefersReducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');

function syncRow(toggle) {
  const row = toggle.closest('.plan-demo-row');
  if (!row) return;
  row.classList.toggle('is-complete', toggle.checked);
}

function pulseWindow(windowEl) {
  if (!windowEl || prefersReducedMotion.matches) return;
  windowEl.classList.remove('is-toggling');
  void windowEl.offsetWidth;
  windowEl.classList.add('is-toggling');
}

for (const windowEl of document.querySelectorAll('.window')) {
  windowEl.addEventListener('animationend', () => {
    windowEl.classList.remove('is-toggling');
  });
}

for (const toggle of toggles) {
  syncRow(toggle);
  toggle.addEventListener('change', () => {
    syncRow(toggle);
    pulseWindow(toggle.closest('.window'));
  });
}
