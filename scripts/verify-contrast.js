// Check normal-sized text on every solid surface in the published palette.
const fs = require('node:fs');
const css = fs.readFileSync('_site/styles.css', 'utf8');
const root = css.match(/:root\s*\{([^}]+)\}/)?.[1] ?? '';
const colors = new Map();
for (const [, name, value] of root.matchAll(/--((?:text|surface)-[\w-]+)\s*:\s*([^;]+);/g)) {
  const channels = value.trim().split(/\s+/).map(Number);
  if (channels.length !== 3 || channels.some(v => !Number.isInteger(v) || v < 0 || v > 255)) {
    throw new Error(`Expected three sRGB channels for --${name}, found ${value}`);
  }
  const [r, g, b] = channels.map(channel => {
    const s = channel / 255;
    return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });
  colors.set(name, 0.2126 * r + 0.7152 * g + 0.0722 * b);
}

for (const required of ['text-primary', 'text-secondary', 'text-muted', 'surface-0', 'surface-1', 'surface-2', 'surface-3']) {
  if (!colors.has(required)) throw new Error(`Missing palette token --${required}`);
}
for (const [text, foreground] of colors) {
  if (!text.startsWith('text-')) continue;
  for (const [surface, background] of colors) {
    if (!surface.startsWith('surface-')) continue;
    const ratio = (Math.max(foreground, background) + 0.05) / (Math.min(foreground, background) + 0.05);
    if (ratio < 4.5) {
      console.error(`--${text} on --${surface}: ${ratio.toFixed(2)}:1 (minimum 4.5:1)`);
      process.exitCode = 1;
    }
  }
}
