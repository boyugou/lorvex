// Check both published palettes, including text on accent buttons and status badges.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const css = fs.readFileSync('_site/styles.css', 'utf8');
const blocks = [...css.matchAll(/:root\s*\{([^}]+)\}/g)].map(match => {
  const colors = new Map();
  for (const [, name, channels] of match[1].matchAll(/--([\w-]+):\s*(\d+ \d+ \d+);/g)) {
    colors.set(name, channels.split(' ').map(Number));
  }
  return colors;
});
assert.equal(blocks.length, 2, 'Expected a light palette and a dark override');
assert.match(css, /@media\s*\(prefers-color-scheme:\s*dark\)\s*\{\s*:root/);

function luminance(channels) {
  return channels.reduce((sum, channel, i) => {
    assert.ok(channel >= 0 && channel <= 255);
    const s = channel / 255;
    return sum + [0.2126, 0.7152, 0.0722][i] * (s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4);
  }, 0);
}

for (const [appearance, palette] of [['light', blocks[0]], ['dark', new Map([...blocks[0], ...blocks[1]])]]) {
  function check(fg, bg) {
    assert.ok(palette.has(fg) && palette.has(bg), `Missing color: ${fg} or ${bg}`);
    const [darker, lighter] = [fg, bg].map(name => luminance(palette.get(name))).sort((a,b) => a-b);
    const ratio = (lighter + 0.05) / (darker + 0.05);
    assert.ok(ratio >= 4.5, `${appearance}: ${fg} on ${bg} is ${ratio.toFixed(2)}:1`);
    return ratio;
  }
  const ratios = [];
  for (const fg of ['text-primary','text-secondary','text-muted','text-success','accent','accent-hover','danger','warning']) {
    for (const bg of ['surface-0','surface-1','surface-2','surface-3','surface-card']) ratios.push(check(fg, bg));
  }
  for (const [fg,bg] of [['on-accent','accent'],['on-accent','accent-hover'],['on-positive','positive'],['on-toast','toast']]) {
    ratios.push(check(fg, bg));
  }
  console.log(`${appearance}: ${ratios.length} contrast pairs, minimum ${Math.min(...ratios).toFixed(2)}:1`);
}
