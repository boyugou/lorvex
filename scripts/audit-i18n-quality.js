#!/usr/bin/env node

const fs = require('fs');
const path = require('path');

const I18N_DIR = path.join(__dirname, '..', 'src', '_data', 'i18n');
const TARGET_KEYS = [
  'home.hero_title',
  'home.hero_subtitle',
  'home.window_briefing',
  'home.conversation_user_1',
  'vision.lead',
  'vision.intro_2',
  'vision.workflow_1',
  'home.trust_sync_desc',
  'trust.faq_3_a',
  'download.intro',
];

const NON_LATIN_LOCALES = new Set([
  'ar',
  'bn',
  'fa',
  'he',
  'hi',
  'ja',
  'ko',
  'ml',
  'mr',
  'ta',
  'te',
  'th',
  'ur',
  'zh',
  'zh-Hant',
]);

function get(obj, key) {
  return key.split('.').reduce((acc, part) => acc?.[part], obj);
}

function stripHtml(value) {
  return value
    .replace(/<[^>]+>/g, ' ')
    .replace(/https?:\/\/\S+/g, ' ')
    .replace(/&[a-z]+;/gi, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

const english = JSON.parse(fs.readFileSync(path.join(I18N_DIR, 'en.json'), 'utf8'));
const failures = [];

for (const file of fs.readdirSync(I18N_DIR).filter((name) => name.endsWith('.json')).sort()) {
  const code = path.basename(file, '.json');
  if (code === 'en') continue;

  const data = JSON.parse(fs.readFileSync(path.join(I18N_DIR, file), 'utf8'));

  for (const key of TARGET_KEYS) {
    const rawValue = String(get(data, key) || '');
    const value = stripHtml(rawValue);
    const englishValue = stripHtml(String(get(english, key) || ''));

    if (!value) {
      failures.push(`${code} ${key}: empty string`);
      continue;
    }

    if (value === englishValue) {
      failures.push(`${code} ${key}: unchanged from English`);
    }

    if (NON_LATIN_LOCALES.has(code) && /^[\x00-\x7F\s]+$/.test(value)) {
      failures.push(`${code} ${key}: contains only Latin-script copy`);
    }
  }
}

if (failures.length) {
  console.error('audit-i18n-quality: failures found');
  for (const failure of failures) {
    console.error(`- ${failure}`);
  }
  process.exit(1);
}

console.log('audit-i18n-quality: targeted copy passed');
