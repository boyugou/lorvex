const paths = require('./pagePaths.json');
const replacements = {zh: 'zh-Hans', pt: 'pt-BR', ml: 'en'};

module.exports = Object.entries(replacements).flatMap(([oldCode, newCode]) =>
  paths.map(page => ({
    oldPath: oldCode + '/' + page,
    target: '/' + newCode + '/' + page,
    language: newCode,
  }))
);
