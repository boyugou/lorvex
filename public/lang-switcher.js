/* Language switcher dropdown */
(function () {
  var switcher = document.querySelector('.lang-switcher');
  if (!switcher) return;

  var btn = switcher.querySelector('.lang-switcher-btn');
  var menu = switcher.querySelector('.lang-switcher-menu');
  if (!btn || !menu) return;

  function open() {
    btn.setAttribute('aria-expanded', 'true');
    menu.classList.add('is-open');
    var active = menu.querySelector('.lang-option.is-active');
    if (active) {
      active.focus({ preventScroll: true });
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
    if (e.key === 'Escape' && menu.classList.contains('is-open')) {
      close();
      btn.focus();
    }
  });

  switcher.addEventListener('focusout', function (event) {
    if (event.relatedTarget && !switcher.contains(event.relatedTarget)) close();
  });

  menu.addEventListener('keydown', function (event) {
    var links = Array.from(menu.querySelectorAll('.lang-option'));
    var current = links.indexOf(event.target);
    if (current < 0) return;
    var next = {
      ArrowDown: (current + 1) % links.length,
      ArrowUp: (current + links.length - 1) % links.length,
      Home: 0,
      End: links.length - 1
    }[event.key];
    if (typeof next === 'number') {
      event.preventDefault();
      links[next].focus();
    }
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
