/* Language switcher dropdown */
(function () {
  var switcher = document.querySelector('.lang-switcher');
  if (!switcher) return;

  var btn = switcher.querySelector('.lang-switcher-btn');
  var menu = switcher.querySelector('.lang-switcher-menu');
  if (!btn || !menu) return;

  // Add close button for mobile fullscreen mode
  var titleEl = menu.querySelector('.lang-switcher-title');
  if (titleEl) {
    titleEl.style.display = 'flex';
    titleEl.style.justifyContent = 'space-between';
    titleEl.style.alignItems = 'center';
    var closeBtn = document.createElement('button');
    closeBtn.className = 'lang-switcher-close';
    closeBtn.setAttribute('aria-label', 'Close');
    closeBtn.textContent = '\u00d7';
    titleEl.appendChild(closeBtn);
    closeBtn.addEventListener('click', function (e) {
      e.stopPropagation();
      close();
    });
  }

  function open() {
    btn.setAttribute('aria-expanded', 'true');
    menu.classList.add('is-open');
    var active = menu.querySelector('.lang-option.is-active');
    if (active && active.scrollIntoView) {
      active.scrollIntoView({ block: 'nearest' });
    }
  }

  function close() {
    btn.setAttribute('aria-expanded', 'false');
    menu.classList.remove('is-open');
  }

  function toggle() {
    btn.getAttribute('aria-expanded') === 'true' ? close() : open();
  }

  btn.addEventListener('click', function (e) {
    e.stopPropagation();
    toggle();
  });

  // Close on outside click
  document.addEventListener('click', function (e) {
    if (!switcher.contains(e.target)) close();
  });

  // Close on Escape
  document.addEventListener('keydown', function (e) {
    if (e.key === 'Escape') close();
  });

  // Save language preference on click
  menu.addEventListener('click', function (e) {
    var link = e.target.closest('.lang-option');
    if (!link) return;
    var langCode = link.getAttribute('lang');
    if (langCode) {
      try { localStorage.setItem('lorvex-lang', langCode); } catch (ex) {}
    }
  });
})();
