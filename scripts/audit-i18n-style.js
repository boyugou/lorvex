#!/usr/bin/env node

const fs = require('fs');
const path = require('path');

const I18N_DIR = path.join(__dirname, '..', 'src', '_data', 'i18n');
const ALLOWED_LATIN = new Set([
  'Lorvex',
  'AI',
  'MCP',
  'GitHub',
  'Codex',
  'Claude',
  'Code',
  'Claude Code',
  'macOS',
  'iOS',
  'Android',
  'Windows',
  'Linux',
  'App',
  'Store',
  'Google',
  'Play',
  'Mac',
  'Releases',
  'README',
  'PR',
  'Issue',
  'Issues',
  'Alpha',
  'URL',
  'URLs',
  'FAQ',
  'UI',
  'PRs',
]);

const NON_LATIN_LOCALES = new Set([
  'zh',
  'zh-Hant',
  'ar',
  'he',
  'hi',
  'ur',
  'mr',
  'te',
  'ta',
  'ml',
  'ja',
  'ko',
  'bn',
  'fa',
  'ru',
  'uk',
  'th',
  'el',
]);

const SAME_AS_EN_IGNORES = [
  /^common\.footer_/,
  /^home\.plan_time_/,
  /^home\.why_dur_2$/,
  /^vision\.link_/,
  /^trust\.link_/,
  /^trust\.panel_3_tag$/,
  /^trust\.faq_kicker$/,
  /^trust\.model_kicker$/,
  /^download\.[a-z]+_name$/,
  /^download\.[a-z]+_tag$/,
  /^download\.[a-z]+_btn_/,
  /^home\.device_[a-z]+_name$/,
  /^home\.devices_also_(widgets|spotlight)$/,
];

const SUSPICIOUS_LATIN_WORDS = new Set([
  'assistant',
  'capture',
  'chat',
  'chief',
  'coherent',
  'coding',
  'design',
  'destination',
  'edit',
  'endpoint',
  'explicit',
  'feedback',
  'interface',
  'issue',
  'issues',
  'keynote',
  'light',
  'live',
  'maintain',
  'native',
  'operator',
  'operations',
  'organize',
  'page',
  'prioritize',
  'productivity',
  'project',
  'prompt',
  'repeat',
  'review',
  'runtime',
  'schedule',
  'ship',
  'staff',
  'system',
  'text',
  'todo',
  'tools',
  'workflow',
  'write',
]);

function flatten(obj, prefix = '') {
  return Object.entries(obj).flatMap(([key, value]) => {
    const next = prefix ? `${prefix}.${key}` : key;
    return value && typeof value === 'object' && !Array.isArray(value)
      ? flatten(value, next)
      : [[next, String(value)]];
  });
}

function stripHtml(value) {
  return value
    .replace(/<[^>]+>/g, ' ')
    .replace(/https?:\/\/\S+/g, ' ')
    .replace(/&[a-z]+;/gi, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function isIgnoredSameAsEn(key) {
  return SAME_AS_EN_IGNORES.some((pattern) => pattern.test(key));
}

const english = JSON.parse(fs.readFileSync(path.join(I18N_DIR, 'en.json'), 'utf8'));
const englishMap = new Map(flatten(english));
let failures = 0;

for (const file of fs.readdirSync(I18N_DIR).filter((name) => name.endsWith('.json')).sort()) {
  const code = path.basename(file, '.json');
  if (code === 'en') continue;

  const data = JSON.parse(fs.readFileSync(path.join(I18N_DIR, file), 'utf8'));
  const sameAsEnglish = [];
  const latinCarryover = [];

  for (const [key, rawValue] of flatten(data)) {
    const value = stripHtml(rawValue);
    const englishValue = stripHtml(englishMap.get(key) || '');

    if (value && value === englishValue && !isIgnoredSameAsEn(key)) {
      sameAsEnglish.push(key);
    }

    if (!NON_LATIN_LOCALES.has(code)) {
      continue;
    }

    const words = [...new Set(value.match(/[A-Za-z][A-Za-z-]*/g) || [])]
      .map((word) => word.toLowerCase())
      .filter((word) => SUSPICIOUS_LATIN_WORDS.has(word))
      .filter((word) => !ALLOWED_LATIN.has(word));

    if (words.length) {
      latinCarryover.push(`${key}: ${words.slice(0, 4).join(', ')}`);
    }
  }

  if (!sameAsEnglish.length && !latinCarryover.length) continue;

  failures += 1;
  console.log(`\n[${code}]`);
  if (sameAsEnglish.length) {
    console.log(`same_as_en: ${sameAsEnglish.slice(0, 12).join(', ')}`);
  }
  if (latinCarryover.length) {
    console.log(`latin_carryover: ${latinCarryover.slice(0, 12).join(' | ')}`);
  }
}

if (!failures) {
  console.log('audit-i18n-style: no suspicious strings found');
}
