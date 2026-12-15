(() => {
  const button = document.querySelector('[data-copy]');
  if (!button || !navigator.clipboard?.writeText) return;
  const label = button.querySelector('span');
  const original = label.textContent;
  const command = document.getElementById('brew-command');
  let timer;
  button.hidden = false;
  button.addEventListener('click', async () => {
    clearTimeout(timer);
    try {
      await navigator.clipboard.writeText(command.textContent);
      label.textContent = button.dataset.success;
      timer = setTimeout(() => { label.textContent = original; }, 2200);
    } catch {
      // A denied clipboard still lets someone copy the selected line manually.
      label.textContent = original;
      window.getSelection()?.selectAllChildren(command);
    }
  });
})();
