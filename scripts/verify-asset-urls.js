const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');
const languages = require('../src/_data/languages.json');

function publishedUrl(name) {
  const bytes = fs.readFileSync(path.join('_site', name));
  const digest = createHash('sha256').update(bytes).digest('hex');
  return `/${name}?v=${digest.slice(0, 12)}`;
}

const stylesheet = publishedUrl('styles.css');
const switcher = publishedUrl('lang-switcher.js');
const demo = publishedUrl('site.js');
for (const {code} of languages) {
  for (const page of fs.readdirSync(`_site/${code}`, { recursive: true })) {
    if (path.basename(page) !== 'index.html') continue;
    const filename = path.join('_site', code, page);
    const html = fs.readFileSync(filename, 'utf8');
    const required = [`href="${stylesheet}"`, `src="${switcher}"`];
    if (page === 'index.html') required.push(`src="${demo}"`);
    for (const reference of required) {
      if (!html.includes(reference)) throw new Error(`Missing published asset ${reference} in ${filename}`);
    }
  }
}
