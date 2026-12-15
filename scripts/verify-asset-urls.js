const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');
const languages = require('../src/_data/languages.json');
const styles = require('../config/stylesheets');

function publishedUrl(name) {
  const bytes = fs.readFileSync(path.join('_site', name));
  const digest = createHash('sha256').update(bytes).digest('hex');
  return `/${name}?v=${digest.slice(0, 12)}`;
}

const {iosAppStore} = require('../src/_data/distribution.json');
const facts = require('../src/_data/releaseFacts.json');
const qr = require('qrcode-generator')(0, 'M');
qr.addData(iosAppStore);
qr.make();
const scan = qr.createDataURL(4);
const switcher = publishedUrl('lang-switcher.js');
const demo = publishedUrl('site.js');
function checkPage(filename, page) {
  const html = fs.readFileSync(path.join('_site', filename), 'utf8');
  const links = [...html.matchAll(/<link rel="stylesheet" href="([^"]+)"\s*\/>/g)];
  assert.deepEqual(links.map(match => match[1]), [publishedUrl(styles.filename(page))], filename);
  assert.ok(html.includes(`src="${switcher}"`), filename);
  if (page === 'download') {
    for (const expected of [
      'src="' + publishedUrl('download.js') + '"',
      'src="' + publishedUrl('icon-192.png') + '"',
      'href="' + iosAppStore + '"', 'src="' + scan + '"',
      'href="' + facts.url + '"',
      'href="https://github.com/boyugou/lorvex/releases/latest/download/Lorvex-macOS-arm64.dmg"',
      'id="brew-command">brew install --cask boyugou/tap/lorvex</code>',
    ]) assert.ok(html.includes(expected), filename + ' missing ' + expected.slice(0, 85));
    assert.equal(html.match(/class="release-card"/g)?.length, 2, filename);
    assert.ok(!html.includes('aria-disabled="true"'), filename);
  }
  if (page === 'home') assert.ok(html.includes(`src="${demo}"`), filename);
}

for (const {code} of languages) {
  for (const page of fs.readdirSync(`_site/${code}`, { recursive: true })) {
    if (path.basename(page) !== 'index.html') continue;
    checkPage(path.join(code, page), page === 'index.html' ? 'home' : path.dirname(page));
  }
}
checkPage('404.html', 'not_found');
for (const page of ['privacy','support']) checkPage(page + '/index.html', page);
