const fs = require('fs');
const styles = require('./config/stylesheets');
const { createHash } = require('node:crypto');
const path = require('path');
const { getSwitcherLanguages, getSwitcherLanguageGroups } = require('./config/language-switcher-order');

module.exports = function (eleventyConfig) {
  // Load all translation files
  const i18nDir = path.join(__dirname, 'src', '_data', 'i18n');
  const translations = {};
  for (const file of fs.readdirSync(i18nDir)) {
    if (file.endsWith('.json')) {
      const langCode = path.basename(file, '.json');
      translations[langCode] = JSON.parse(
        fs.readFileSync(path.join(i18nDir, file), 'utf8')
      );
    }
  }

  // t(key, langCode) — look up translation, fall back to English, then to key
  eleventyConfig.addFilter('t', function (key, langCode) {
    const lookup = (obj, keyPath) =>
      keyPath.split('.').reduce((acc, part) => acc?.[part], obj);
    return (
      lookup(translations[langCode], key) ??
      lookup(translations['en'], key) ??
      key
    );
  });

  // Encode the same storefront-neutral link used by the button. No scan service.
  eleventyConfig.addFilter('appStoreQR', function (url) {
    const qr = require('qrcode-generator')(0, 'M');
    qr.addData(url);
    qr.make();
    return qr.createDataURL(4);
  });

  // Build a same-page URL for a different language
  // e.g. {{ "/vision/" | langUrl("zh-Hans") }} → "/zh-Hans/vision/"
  eleventyConfig.addFilter('langUrl', function (pagePath, langCode) {
    return '/' + langCode + pagePath;
  });

  eleventyConfig.addFilter('switcherLanguages', function (languages, currentCode) {
    return getSwitcherLanguages(languages, currentCode);
  });

  eleventyConfig.addFilter('switcherLanguageGroups', function (languages, currentCode) {
    return getSwitcherLanguageGroups(languages, currentCode);
  });

  eleventyConfig.addFilter('regionName', (language, country) =>
    new Intl.DisplayNames([language], { type: 'region' }).of(country)
  );

  const assetUrls = new Map();
  eleventyConfig.on('eleventy.before', () => assetUrls.clear());
  eleventyConfig.addFilter('assetUrl', function (name) {
    if (!assetUrls.has(name)) {
      const bytes = fs.readFileSync(path.join(__dirname, 'public', name));
      const hash = createHash('sha256').update(bytes).digest('hex').slice(0, 12);
      assetUrls.set(name, `/${name}?v=${hash}`);
    }
    return assetUrls.get(name);
  });

  eleventyConfig.addWatchTarget(styles.styleDir);
  eleventyConfig.addFilter('stylesheetUrl', function (page) {
    const name = styles.filename(page);
    if (!assetUrls.has(name)) {
      const hash = createHash('sha256').update(styles.stylesheet(page)).digest('hex').slice(0, 12);
      assetUrls.set(name, `/${name}?v=${hash}`);
    }
    return assetUrls.get(name);
  });

  // Passthrough copy — static assets go to site root
  eleventyConfig.addPassthroughCopy({ public: '/' });

  return {
    dir: {
      input: 'src',
      output: '_site',
      includes: '_includes',
      data: '_data',
    },
    htmlTemplateEngine: 'njk',
    markdownTemplateEngine: 'njk',
  };
};
