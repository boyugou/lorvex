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
const galleries = new Map();

function gallery(language) {
  if (!galleries.has(language)) {
    const urls = [];
    for (const view of ['today', 'calendar', 'habits']) {
      for (const device of ['mac', 'phone']) {
        for (const suffix of ['', '-dark']) {
          urls.push(publishedUrl(`screens/${language}-${view}-${device}${suffix}.webp`));
        }
      }
    }
    const hashes = urls.map(url => url.split('?v=')[1]);
    assert.equal(new Set(hashes).size, urls.length, language + ' repeated a preview image');
    galleries.set(language, urls);
  }
  return galleries.get(language);
}

function checkPage(filename, page) {
  const html = fs.readFileSync(path.join('_site', filename), 'utf8');
  const links = [...html.matchAll(/<link rel="stylesheet" href="([^"]+)"\s*\/>/g)];
  assert.deepEqual(links.map(match => match[1]), [publishedUrl(styles.filename(page))], filename);
  assert.ok(html.includes(`src="${switcher}"`), filename);
  assert.ok(html.includes('aria-controls="languages"') && html.includes('id="languages"'), filename);
  if (page === 'mcp') {
    const code = filename.split('/')[0];
    const guide = require('../src/_data/mcp.json')[code];
    assert.ok(guide && html.includes(guide.lead), filename);
    for (const key of Object.keys(require('../src/_data/mcp.json').en)) {
      if (key !== 'check') assert.ok(guide[key], filename + ' missing ' + key);
    }
    assert.ok(html.includes(publishedUrl('mcp.js')), filename);
    const language = code.startsWith('zh-') ? code : 'en';
    for (const mode of ['tunnel', 'ssh']) {
      for (const theme of ['light', 'dark']) {
        assert.ok(html.includes(publishedUrl('mcp/' + language + '-' + mode + '-' + theme + '.png')), filename);
      }
    }
    for (const id of ['local', 'phone', 'openai-secure-mcp-tunnel', 'ssh-over-a-private-network']) {
      assert.ok(html.includes('href="#' + id + '" data-choice'), filename);
      assert.ok(html.includes('id="' + id + '" data-route'), filename);
    }
    assert.equal(html.match(/get_sync_status/g)?.length, 4, filename);
  }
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
  if (page === 'home') {
    const code = filename.split('/')[0];
    const sample = ['zh-Hans', 'zh-Hant'].includes(code) ? code : 'en';
    assert.ok(html.includes(`src="${demo}"`), filename);
    assert.ok(html.includes(`href="/${code}/mcp/"`), filename);
    for (const url of gallery(sample)) assert.ok(html.includes(`"${url}"`), filename + ' missing ' + url);
    for (const view of ['today', 'calendar', 'habits']) {
      const pressed = view === 'today';
      assert.ok(html.includes(`aria-controls="preview-${view}" aria-pressed="${pressed}"`), filename);
      assert.ok(html.includes(`aria-describedby="note-${view}" id="preview-${view}"`), filename);
      assert.ok(html.includes(`id="note-${view}"`), filename);
    }
  }
}

for (const {code} of languages) {
  for (const page of fs.readdirSync(`_site/${code}`, { recursive: true })) {
    if (path.basename(page) !== 'index.html') continue;
    checkPage(path.join(code, page), page === 'index.html' ? 'home' : path.dirname(page));
  }
}
checkPage('404.html', 'not_found');
for (const page of ['privacy','support']) checkPage(page + '/index.html', page);
