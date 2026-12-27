// Without JavaScript the first screenshot, its caption and both links still work.
const controls = document.querySelector('.tour-switch');
if (controls) {
  const screens = Array.from(controls.querySelectorAll('button'), button => {
    const picture = document.getElementById(button.getAttribute('aria-controls'));
    const caption = document.getElementById(picture.getAttribute('aria-describedby'));
    return { button, picture, caption };
  });
  for (const screen of screens) {
    screen.button.addEventListener('click', () => {
      for (const item of screens) {
        const selected = item === screen;
        item.button.setAttribute('aria-pressed', String(selected));
        item.picture.hidden = !selected;
        item.caption.hidden = !selected;
      }
    });
  }
  controls.hidden = false;
}
