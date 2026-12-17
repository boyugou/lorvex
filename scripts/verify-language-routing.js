const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const paths = require('../src/_data/pagePaths.json');
const sitemap = fs.readFileSync('_site/sitemap.xml', 'utf8');

function script(html) {
  return html.match(/<script>([\s\S]*?)<\/script>/)[1];
}
const root = script(fs.readFileSync('_site/index.html', 'utf8'));
const setup = script(fs.readFileSync('_site/mcp/index.html', 'utf8'));
for (const [saved, languages, expected] of [
  ['zh', ['en'], 'zh-Hans'], ['pt', ['en'], 'pt-BR'], ['zh-Hant', ['en'], 'zh-Hant'],
  [null, ['zh_HK'], 'zh-Hant'], [null, ['zh-Hans-TW'], 'zh-Hans'], [null, ['zh-TW-u-nu-hanidec'], 'zh-Hant'],
  [null, ['zh-SG'], 'zh-Hans'], [null, ['pt-PT'], 'pt-BR'], [null, ['in-ID'], 'id'],
  [null, ['iw'], 'he'], ['ml', ['ml-IN', 'ta'], 'ta'], [null, ['bad!', 'fr-CA'], 'fr'],
  [null, ['ml'], 'en'],
]) {
  let target, preference;
  vm.runInNewContext(root, {
    navigator: { languages },
    localStorage: { getItem: () => saved, setItem: (_, code) => { preference = code; } },
    location: { replace: url => { target = url; } },
  });
  assert.equal(target, '/' + expected + '/', JSON.stringify([saved, languages]));
  assert.equal(preference, expected);
  vm.runInNewContext(setup, {
    navigator: { languages },
    localStorage: { getItem: () => saved },
    location: { hash: '#openai-secure-mcp-tunnel', replace: url => { target = url; } },
  });
  assert.equal(target, '/' + expected + '/mcp/#openai-secure-mcp-tunnel');
}

for (const [oldCode, newCode] of Object.entries({zh: 'zh-Hans', pt: 'pt-BR', ml: 'en'})) {
  for (const path of paths) {
    const html = fs.readFileSync(`_site/${oldCode}/${path}index.html`, 'utf8');
    const canonical = `/${newCode}/${path}`;
    let target;
    vm.runInNewContext(script(html), {
      location: { search: '?ref=shared', hash: '#details', replace: url => { target = url; } },
    });
    assert.equal(target, canonical + '?ref=shared#details');
    assert.ok(html.includes(`content="0;url=${canonical}"`));
    assert.ok(html.includes(`rel="canonical" href="https://lorvex.app${canonical}"`));
    assert.ok(fs.existsSync('_site' + canonical + 'index.html'));
    assert.ok(!sitemap.includes(`https://lorvex.app/${oldCode}/`));
  }
}
