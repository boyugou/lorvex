const popularityOrder = [
  'en',
  'zh-Hans',
  'zh-Hant',
  'es',
  'hi',
  'pt-BR',
  'id',
  'ja',
  'fr',
  'de',
  'ru',
  'bn',
  'ko',
  'vi',
  'tr',
  'th',
  'it',
  'pl',
  'nl',
  'ms',
  'el',
  'ro',
  'uk',
  'te',
  'mr',
  'ta',
  'ar',
  'ur',
  'fa',
  'he',
];

const featuredSeed = ['en', 'zh-Hans', 'zh-Hant', 'es', 'hi', 'ja', 'fr', 'pt-BR'];
const maxFeatured = 6;
const rank = new Map(popularityOrder.map((code, index) => [code, index]));

function sortByRank(items) {
  return items.slice().sort((a, b) => (
    (rank.get(a.code) ?? Number.MAX_SAFE_INTEGER) - (rank.get(b.code) ?? Number.MAX_SAFE_INTEGER)
  ));
}

function getSwitcherLanguageGroups(languages, currentCode) {
  const current = languages.find((language) => language.code === currentCode) || null;
  const currentList = current ? [current] : [];
  const remaining = languages.filter((language) => language.code !== currentCode);

  const rtl = sortByRank(remaining.filter((language) => language.dir === 'rtl'));
  const ltr = sortByRank(remaining.filter((language) => language.dir !== 'rtl'));
  const featured = [];
  const featuredSet = new Set();

  if (current) {
    featured.push(current);
    featuredSet.add(current.code);
  }

  for (const code of featuredSeed) {
    if (featured.length >= maxFeatured) break;
    if (featuredSet.has(code)) continue;
    const match = ltr.find((language) => language.code === code);
    if (!match) continue;
    featured.push(match);
    featuredSet.add(match.code);
  }

  const grid = ltr.filter((language) => !featuredSet.has(language.code));

  return { featured, grid, rtl };
}

function getSwitcherLanguages(languages, currentCode) {
  const groups = getSwitcherLanguageGroups(languages, currentCode);
  return [...groups.featured, ...groups.grid, ...groups.rtl];
}

module.exports = {
  featuredSeed,
  maxFeatured,
  popularityOrder,
  getSwitcherLanguageGroups,
  getSwitcherLanguages,
};
