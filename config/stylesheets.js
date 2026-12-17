const fs = require('node:fs');
const path = require('node:path');

const styleDir = path.join(__dirname, '../src/styles');
const common = ['tokens', 'base', 'navigation', 'language-menu'];
const pageStyles = {
  home: ['home-demo', 'home', 'call-to-action'],
  vision: ['cards', 'links', 'vision', 'call-to-action'],
  trust: ['cards', 'links', 'trust'],
  download: ['cards'],
  changelog: ['changelog'],
  support: ['cards', 'links'],
  mcp: ['mcp'],
  privacy: [],
  not_found: [],
};

const bundles = Object.fromEntries(Object.entries(pageStyles).map(([page, names]) =>
  [page, [...common, ...names]]
));
// Previously published HTML may still request the original stylesheet URL.
bundles.legacy = [...new Set(Object.values(bundles).flat())];

function filename(page) {
  return page === 'legacy' ? 'styles.css' : `css/${page}.css`;
}

function stylesheet(page) {
  return bundles[page].map(name => fs.readFileSync(path.join(styleDir, name + '.css'), 'utf8')).join('\n');
}

module.exports = { bundles, filename, stylesheet, styleDir };
