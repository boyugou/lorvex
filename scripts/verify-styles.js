const assert = require('node:assert/strict');
const fs = require('node:fs');
const cssTree = require('css-tree');
const path = require('node:path');
const { bundles, filename, styleDir, stylesheet } = require('../config/stylesheets');

// A direct color in a declaration, inline style, SVG stroke or demo script
// can silently fix a surface to one appearance. Use palette tokens instead.
const literal = /(?:#[\da-f]{3,8}\b|%23[\da-f]{3,8}\b|\b(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color)\(\s*(?!\s*var\()[^\s]|(?:color|background|stroke|fill|border[^:;{}]*)\s*[:=]\s*["']?(?:white|black|red|green|blue)\b|\bsolid\s+(?:white|black)\b)/i;

function verifyDeclarations(name, css) {
  const ast = cssTree.parse(css, { parseCustomProperty: true });
  cssTree.walk(ast, { visit: 'Declaration', enter(declaration) {
    cssTree.walk(declaration.value, node => {
      const raw = node.type === 'Hash' ||
        (node.type === 'Identifier' && cssTree.lexer.matchType('named-color', node.name).matched) ||
        (node.type === 'Function' && /^(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color)$/i.test(node.name) &&
          !/^rgb\(var\(--[\w-]+\)(?:\)|\s*\/)/i.test(cssTree.generate(node)));
      assert.ok(!raw, `${name}: use a palette token in ${declaration.property}: ${cssTree.generate(node)}`);
    });
  } });
}

const sources = fs.readdirSync(styleDir).filter(name => name.endsWith('.css'));
assert.deepEqual(sources.sort(), bundles.legacy.map(name => name + '.css').sort(), 'Unbundled or missing CSS source');
for (const name of sources) {
  const css = fs.readFileSync(path.join(styleDir, name), 'utf8');
  assert.ok(css.trimEnd().split('\n').length <= 800, name + ' exceeds the 800-line source limit');
  if (name !== 'tokens.css') {
    verifyDeclarations(name, css);
    assert.doesNotMatch(css, literal, name);
  }
}

for (const folder of ['src','public']) {
  for (const name of fs.readdirSync(folder, { recursive: true })) {
    if (!/\.(?:njk|js)$/.test(name)) continue;
    const source = fs.readFileSync(path.join(folder, name), 'utf8');
    // HTML entity references encode glyphs, not colors.
    assert.doesNotMatch(source.replace(/&#\d+;/g, ''), literal, name);
  }
}

for (const page of Object.keys(bundles)) {
  const bytes = fs.readFileSync(path.join('_site', filename(page)), 'utf8');
  assert.equal(bytes, stylesheet(page), 'Built CSS differs from source for ' + page);
  if (page !== 'home' && page !== 'legacy') {
    assert.doesNotMatch(bytes, /\.mockup-sidebar\b/, 'Home demo shipped to ' + page);
  }
}
