// Keep the URLs usable from Settings, shared bookmarks and browser history.
// Without JS all four routes remain visible and their anchors still work.
(() => {
  const routes = [...document.querySelectorAll('[data-route]')];
  const choices = [...document.querySelectorAll('[data-choice]')];
  const choose = (id) => {
    const route = routes.find(item => item.id === id) || routes[0];
    for (const item of routes) item.hidden = item !== route;
    for (const link of choices) {
      if (link.hash === '#' + route.id) link.setAttribute('aria-current', 'step');
      else link.removeAttribute('aria-current');
    }
    for (const link of document.querySelectorAll('.lang-option')) link.hash = route.id;
  };
  const theme = matchMedia('(prefers-color-scheme: dark)');
  function useMatchingScreenshots() {
    for (const link of document.querySelectorAll('.mcp-shot')) {
      link.href = theme.matches ? link.querySelector('source').srcset : link.querySelector('img').src;
    }
  }
  useMatchingScreenshots();
  theme.addEventListener('change', useMatchingScreenshots);
  function update() {
    choose(location.hash.slice(1));
  }
  for (const link of choices) {
    link.addEventListener('click', event => {
      if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey || event.button) return;
      event.preventDefault();
      if (location.hash !== link.hash) history.pushState(null, '', link.hash);
      update();
      const target = document.getElementById(link.hash.slice(1));
      if (matchMedia('(max-width: 760px)').matches || !link.closest('nav')) target.scrollIntoView();
      target.focus({preventScroll: true});
    });
  }
  update();
  window.addEventListener('hashchange', update);
  window.addEventListener('popstate', update);
  if (navigator.clipboard?.writeText) {
    for (const button of document.querySelectorAll('[data-copy]')) {
      const code = button.previousElementSibling;
      let timer;
      button.hidden = false;
      button.addEventListener('click', async () => {
        try {
          await navigator.clipboard.writeText(code.textContent);
          button.textContent = button.dataset.copied;
          clearTimeout(timer);
          timer = setTimeout(() => { button.textContent = button.dataset.copy; }, 2100);
        } catch {
          const range = document.createRange();
          range.selectNodeContents(code);
          getSelection().removeAllRanges();
          getSelection().addRange(range);
        }
      });
    }
  }
})();
