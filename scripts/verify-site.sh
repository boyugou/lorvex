#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if ! command -v rg >/dev/null 2>&1; then
  echo "verify-site: ripgrep (rg) is required."
  exit 1
fi

if ! command -v node >/dev/null 2>&1; then
  echo "verify-site: node is required."
  exit 1
fi

SITE_DIR="_site"
failures=0
build_log="$(mktemp)"
placeholder_out="$(mktemp)"
blocked_out="$(mktemp)"
trap 'rm -f "$build_log" "$placeholder_out" "$blocked_out"' EXIT

report_failure() {
  failures=$((failures + 1))
  echo "FAIL: $1"
}

assert_file_exists() {
  local file="$1"
  local description="$2"
  if [ ! -f "$file" ]; then
    report_failure "$description is missing: $file"
  fi
}

assert_contains_fixed() {
  local file="$1"
  local text="$2"
  local description="$3"
  if ! rg -F -q -- "$text" "$file"; then
    report_failure "$description in $file"
  fi
}

assert_switcher_order() {
  local file="$1"
  local current_lang="$2"
  if ! node - "$file" "$current_lang" <<'NODE'
const fs = require('fs');
const languages = require('./src/_data/languages.json');
const { getSwitcherLanguages } = require('./config/language-switcher-order');

const file = process.argv[2];
const currentLang = process.argv[3];
const html = fs.readFileSync(file, 'utf8');
const actual = [...html.matchAll(/<a class="lang-option(?: is-active)?".*?role="option" lang="([^"]+)"/g)].map((match) => match[1]);
const expected = getSwitcherLanguages(languages, currentLang).map((language) => language.code);
const directionByCode = new Map(languages.map((language) => [language.code, language.dir]));

if (actual.length !== expected.length) {
  console.error(`switcher option length mismatch for ${file}: expected ${expected.length}, got ${actual.length}`);
  process.exit(1);
}

if (actual[0] !== currentLang) {
  console.error(`current language is not first in ${file}: expected ${currentLang}, got ${actual[0]}`);
  process.exit(1);
}

const trailingCodes = actual.slice(1);
const firstRtlIndex = trailingCodes.findIndex((code) => directionByCode.get(code) === 'rtl');
if (firstRtlIndex !== -1) {
  const trailingLtr = trailingCodes.slice(firstRtlIndex).find((code) => directionByCode.get(code) !== 'rtl');
  if (trailingLtr) {
    console.error(`ltr language found after rtl block in ${file}: ${trailingLtr}`);
    process.exit(1);
  }
}

if (actual.join('|') !== expected.join('|')) {
  console.error(`switcher order mismatch in ${file}`);
  console.error(`expected: ${expected.join(', ')}`);
  console.error(`actual:   ${actual.join(', ')}`);
  process.exit(1);
}
NODE
  then
    report_failure "language switcher ordering is incorrect in $file"
  fi
}

check_translation_integrity() {
  if ! node <<'NODE'
const fs = require('fs');
const path = require('path');

const languages = JSON.parse(fs.readFileSync('src/_data/languages.json', 'utf8'));
const i18nDir = path.join('src', '_data', 'i18n');
const flatten = (obj, prefix = '') =>
  Object.entries(obj).flatMap(([key, value]) => {
    const next = prefix ? `${prefix}.${key}` : key;
    return value && typeof value === 'object' && !Array.isArray(value)
      ? flatten(value, next)
      : [next];
  });

const errors = [];
const seenCodes = new Set();
for (const language of languages) {
  if (seenCodes.has(language.code)) {
    errors.push(`duplicate language code in languages.json: ${language.code}`);
  }
  seenCodes.add(language.code);
  const file = path.join(i18nDir, `${language.code}.json`);
  if (!fs.existsSync(file)) {
    errors.push(`missing translation file for ${language.code}: ${file}`);
  }
}

const english = JSON.parse(fs.readFileSync(path.join(i18nDir, 'en.json'), 'utf8'));
const englishKeys = flatten(english).sort();

for (const file of fs.readdirSync(i18nDir).filter((name) => name.endsWith('.json')).sort()) {
  const code = path.basename(file, '.json');
  if (!seenCodes.has(code)) {
    errors.push(`translation file exists without language registry entry: ${file}`);
    continue;
  }
  const data = JSON.parse(fs.readFileSync(path.join(i18nDir, file), 'utf8'));
  const keys = flatten(data).sort();
  const missing = englishKeys.filter((key) => !keys.includes(key));
  const extra = keys.filter((key) => !englishKeys.includes(key));
  if (missing.length) {
    errors.push(`${file} missing keys: ${missing.slice(0, 10).join(', ')}${missing.length > 10 ? ` (+${missing.length - 10} more)` : ''}`);
  }
  if (extra.length) {
    errors.push(`${file} has extra keys: ${extra.slice(0, 10).join(', ')}${extra.length > 10 ? ` (+${extra.length - 10} more)` : ''}`);
  }
}

const publicInfoFile = path.join('src', '_data', 'publicInfo.json');
const publicInfo = JSON.parse(fs.readFileSync(publicInfoFile, 'utf8'));
const publicInfoCodes = Object.keys(publicInfo).sort();
const registeredCodes = [...seenCodes].sort();
const missingPublicInfo = registeredCodes.filter((code) => !publicInfoCodes.includes(code));
const extraPublicInfo = publicInfoCodes.filter((code) => !registeredCodes.includes(code));
if (missingPublicInfo.length) {
  errors.push(`publicInfo.json missing locales: ${missingPublicInfo.join(', ')}`);
}
if (extraPublicInfo.length) {
  errors.push(`publicInfo.json has unregistered locales: ${extraPublicInfo.join(', ')}`);
}

const englishPublicInfoKeys = flatten(publicInfo.en).sort();
for (const code of registeredCodes) {
  const data = publicInfo[code];
  if (!data) continue;
  const keys = flatten(data).sort();
  const missing = englishPublicInfoKeys.filter((key) => !keys.includes(key));
  const extra = keys.filter((key) => !englishPublicInfoKeys.includes(key));
  if (missing.length) {
    errors.push(`publicInfo.json ${code} missing keys: ${missing.slice(0, 10).join(', ')}${missing.length > 10 ? ` (+${missing.length - 10} more)` : ''}`);
  }
  if (extra.length) {
    errors.push(`publicInfo.json ${code} has extra keys: ${extra.slice(0, 10).join(', ')}${extra.length > 10 ? ` (+${extra.length - 10} more)` : ''}`);
  }
  for (const key of [
    'privacy.lead',
    'privacy.summary_body',
    'privacy.services_body',
    'privacy.ai_body',
    'support.lead',
  ]) {
    const value = key.split('.').reduce((acc, part) => acc?.[part], data);
    const englishValue = key.split('.').reduce((acc, part) => acc?.[part], publicInfo.en);
    if (!value || (code !== 'en' && value === englishValue)) {
      errors.push(`publicInfo.json ${code} has missing or untranslated ${key}`);
    }
  }
}

if (errors.length) {
  for (const error of errors) {
    console.error(error);
  }
  process.exit(1);
}
NODE
  then
    report_failure "translation integrity checks failed"
  fi
}

page_path() {
  local lang="$1"
  local suffix="$2"
  if [ -z "$suffix" ]; then
    printf '%s/%s/index.html' "$SITE_DIR" "$lang"
  else
    printf '%s/%s/%s/index.html' "$SITE_DIR" "$lang" "$suffix"
  fi
}

page_url() {
  local lang="$1"
  local suffix="$2"
  if [ -z "$suffix" ]; then
    printf 'https://lorvex.app/%s/' "$lang"
  else
    printf 'https://lorvex.app/%s/%s/' "$lang" "$suffix"
  fi
}

nav_href() {
  local lang="$1"
  local suffix="$2"
  if [ -z "$suffix" ]; then
    printf '/%s/' "$lang"
  else
    printf '/%s/%s/' "$lang" "$suffix"
  fi
}

echo "verify-site: building Eleventy output..."
if ! npx eleventy >"$build_log" 2>&1; then
  cat "$build_log"
  report_failure "Eleventy build failed"
fi

if [ -f "$build_log" ] && [ -s "$build_log" ]; then
  cat "$build_log"
fi

if [ ! -d "$SITE_DIR" ]; then
  report_failure "generated site directory is missing: $SITE_DIR"
fi

LANG_CODES=()
while IFS= read -r line; do
  LANG_CODES+=("$line")
done < <(node -e "const langs=require('./src/_data/languages.json'); for (const lang of langs) console.log(lang.code);")

RTL_CODES=()
while IFS= read -r line; do
  RTL_CODES+=("$line")
done < <(node -e "const langs=require('./src/_data/languages.json'); for (const lang of langs) if (lang.dir === 'rtl') console.log(lang.code);")

LANG_COUNT="${#LANG_CODES[@]}"
PAGE_SUFFIXES=("" "vision" "trust" "download" "changelog" "support" "privacy")
LEGACY_ROOT_FILES=(
  "index.html"
  "vision.html"
  "trust.html"
  "download.html"
  "changelog.html"
  "404.html"
  "styles.css"
  "home-demo.js"
  "favicon.svg"
  "robots.txt"
  "CNAME"
  "sitemap.xml"
)
STATIC_ASSETS=(
  "styles.css"
  "home-demo.js"
  "lang-switcher.js"
  "favicon.svg"
  "CNAME"
  "robots.txt"
  ".nojekyll"
)

echo "verify-site: checking repo cleanup..."
for file in "${LEGACY_ROOT_FILES[@]}"; do
  if [ -e "$file" ]; then
    report_failure "obsolete root file should be removed: $file"
  fi
done

echo "verify-site: checking translation integrity..."
check_translation_integrity

echo "verify-site: auditing translation quality..."
if ! node scripts/audit-i18n-quality.js >/dev/null; then
  report_failure "translation quality audit failed"
fi

echo "verify-site: checking generated page matrix..."
for lang in "${LANG_CODES[@]}"; do
  for suffix in "${PAGE_SUFFIXES[@]}"; do
    file="$(page_path "$lang" "$suffix")"
    url="$(page_url "$lang" "$suffix")"
    assert_file_exists "$file" "generated page"
    assert_contains_fixed "$file" "<meta name=\"robots\" content=\"index,follow\" />" "indexable robots meta missing"
    assert_contains_fixed "$file" "<link rel=\"alternate\" hreflang=\"x-default\" href=\"https://lorvex.app/en/${suffix:+$suffix/}\" />" "x-default hreflang missing"
    assert_contains_fixed "$file" "<div class=\"lang-switcher\">" "language switcher missing"
    assert_contains_fixed "$file" "<button class=\"lang-switcher-btn\"" "language switcher button missing"
    assert_contains_fixed "$file" "<div class=\"lang-switcher-menu\" role=\"listbox\"" "language switcher menu missing"
    assert_contains_fixed "$file" "<div class=\"lang-switcher-title\">" "language switcher panel title missing"
    assert_contains_fixed "$file" "<div class=\"lang-switcher-list\">" "language switcher scroll list missing"
    assert_contains_fixed "$file" "<section class=\"lang-switcher-section lang-switcher-featured\">" "language switcher featured section missing"
    assert_contains_fixed "$file" "<div class=\"lang-switcher-grid\">" "language switcher grid section missing"
    assert_contains_fixed "$file" "<section class=\"lang-switcher-section lang-switcher-rtl\">" "language switcher rtl section missing"
    assert_contains_fixed "$file" "<nav class=\"nav\">" "top navigation missing"
    assert_contains_fixed "$file" "https://openai.com/codex/" "OpenAI Codex attribution missing"

    if rg -F -q -- "<div class=\"lang-switcher-current\"" "$file"; then
      report_failure "language switcher should not render current-language summary card in $file"
    fi

    if rg -F -q -- "<span class=\"lang-option-code\">" "$file"; then
      report_failure "language switcher should not render visible locale codes in $file"
    fi

    checkmark_count="$( (rg -o '<span class=\"lang-option-check\"' "$file" || true) | wc -l | tr -d '[:space:]' )"
    if [ "$checkmark_count" -ne "$LANG_COUNT" ]; then
      report_failure "language switcher checkmark slot count mismatch in $file: expected $LANG_COUNT, found $checkmark_count"
    fi

    option_count="$( (rg -o '<a class=\"lang-option[^>]* role=\"option\"' "$file" || true) | wc -l | tr -d '[:space:]' )"
    if [ "$option_count" -ne "$LANG_COUNT" ]; then
      report_failure "language switcher option count mismatch in $file: expected $LANG_COUNT, found $option_count"
    fi

    selected_count="$( (rg -o 'aria-selected=\"true\"' "$file" || true) | wc -l | tr -d '[:space:]' )"
    if [ "$selected_count" -ne 1 ]; then
      report_failure "language switcher active selection mismatch in $file: expected 1, found $selected_count"
    fi

    assert_switcher_order "$file" "$lang"

    current_count="$( (rg -o 'aria-current=\"page\"' "$file" || true) | wc -l | tr -d '[:space:]' )"
    expected_current_count=1
    if [ "$suffix" = "support" ] || [ "$suffix" = "privacy" ]; then
      expected_current_count=0
    fi
    if [ "$current_count" -ne "$expected_current_count" ]; then
      report_failure "aria-current marker mismatch in $file: expected $expected_current_count, found $current_count"
    fi

    for alt_lang in "${LANG_CODES[@]}"; do
      alt_url="$(page_url "$alt_lang" "$suffix")"
      assert_contains_fixed "$file" "<link rel=\"alternate\" hreflang=\"$alt_lang\" href=\"$alt_url\" />" "hreflang $alt_lang missing"
    done

    assert_contains_fixed "$file" "<a href=\"$(nav_href "$lang" "")\"" "home nav link missing"
    assert_contains_fixed "$file" "<a href=\"$(nav_href "$lang" "vision")\"" "vision nav link missing"
    assert_contains_fixed "$file" "<a href=\"$(nav_href "$lang" "trust")\"" "trust nav link missing"
    assert_contains_fixed "$file" "<a href=\"$(nav_href "$lang" "download")\"" "download nav link missing"
    assert_contains_fixed "$file" "<a href=\"$(nav_href "$lang" "changelog")\"" "changelog nav link missing"

    if [ "$expected_current_count" -eq 1 ]; then
      current_href="$(nav_href "$lang" "$suffix")"
      assert_contains_fixed "$file" "href=\"$current_href\" class=\"current\" aria-current=\"page\"" "current nav link missing exact marker"
    fi

    if printf '%s\n' "${RTL_CODES[@]}" | rg -x -q "$lang"; then
      assert_contains_fixed "$file" "<html lang=\"$lang\" dir=\"rtl\">" "rtl html dir marker missing"
    fi
  done
done

echo "verify-site: checking root-generated files..."
assert_file_exists "$SITE_DIR/index.html" "language redirect page"
assert_file_exists "$SITE_DIR/404.html" "404 page"
assert_file_exists "$SITE_DIR/sitemap.xml" "sitemap"
assert_file_exists "$SITE_DIR/support/index.html" "root support page"
assert_file_exists "$SITE_DIR/privacy/index.html" "root privacy page"

assert_contains_fixed "$SITE_DIR/support/index.html" "https://github.com/boyugou/lorvex/issues" "root support issue tracker link missing"
assert_contains_fixed "$SITE_DIR/support/index.html" "https://github.com/boyugou/lorvex/security/advisories/new" "root private security link missing"
assert_contains_fixed "$SITE_DIR/privacy/index.html" "Permitted external calendar records are mirrored only on the device" "root privacy EventKit boundary missing"
assert_contains_fixed "$SITE_DIR/privacy/index.html" "are not copied to Lorvex CloudKit" "root privacy CloudKit boundary missing"
assert_contains_fixed "$SITE_DIR/privacy/index.html" "does not include behavioral analytics" "root privacy tracking disclosure missing"
assert_contains_fixed "$SITE_DIR/support/index.html" "<link rel=\"canonical\" href=\"https://lorvex.app/support/\" />" "root support canonical URL drifted"
assert_contains_fixed "$SITE_DIR/privacy/index.html" "<link rel=\"canonical\" href=\"https://lorvex.app/privacy/\" />" "root privacy canonical URL drifted"

for root_page in "$SITE_DIR/support/index.html" "$SITE_DIR/privacy/index.html"; do
  assert_contains_fixed "$root_page" "<div class=\"lang-switcher\">" "root page language switcher missing"
  assert_contains_fixed "$root_page" "<button class=\"lang-switcher-btn\"" "root page language switcher button missing"
  assert_contains_fixed "$root_page" "<div class=\"lang-switcher-menu\" role=\"listbox\"" "root page language switcher menu missing"
  assert_contains_fixed "$root_page" "https://openai.com/codex/" "root page OpenAI Codex attribution missing"
  assert_switcher_order "$root_page" "en"
done

assert_contains_fixed "$SITE_DIR/index.html" "<meta name=\"robots\" content=\"noindex,follow\" />" "redirect page robots meta missing"
assert_contains_fixed "$SITE_DIR/index.html" "localStorage.getItem('lorvex-lang')" "redirect page missing saved-language check"
assert_contains_fixed "$SITE_DIR/index.html" "navigator.languages" "redirect page missing browser-language detection"
assert_contains_fixed "$SITE_DIR/index.html" "var LEGACY_ALIASES = {" "redirect page missing legacy locale alias map"
assert_contains_fixed "$SITE_DIR/index.html" "in: 'id'" "redirect page missing Indonesian alias support"
assert_contains_fixed "$SITE_DIR/index.html" "iw: 'he'" "redirect page missing Hebrew alias support"
assert_contains_fixed "$SITE_DIR/index.html" "replace(/_/g, '-')" "redirect page missing locale normalization"
assert_contains_fixed "$SITE_DIR/index.html" "return 'zh-Hant';" "redirect page missing zh-Hant mapping"
assert_contains_fixed "$SITE_DIR/index.html" "return 'zh';" "redirect page missing zh mapping"
assert_contains_fixed "$SITE_DIR/index.html" "tag === 'zh-sg'" "redirect page missing zh-SG mapping"
assert_contains_fixed "$SITE_DIR/index.html" "tag === 'zh-hans'" "redirect page missing zh-Hans mapping"
assert_contains_fixed "$SITE_DIR/index.html" "tag === 'zh-hant'" "redirect page missing zh-Hant script mapping"
assert_contains_fixed "$SITE_DIR/index.html" "location.replace('/' + lang + '/');" "redirect page missing redirect call"
assert_contains_fixed "$SITE_DIR/index.html" "<meta http-equiv=\"refresh\" content=\"0;url=/en/\" />" "redirect page missing noscript fallback"

for alt_lang in "${LANG_CODES[@]}"; do
  assert_contains_fixed "$SITE_DIR/index.html" "<link rel=\"alternate\" hreflang=\"$alt_lang\" href=\"https://lorvex.app/$alt_lang/\" />" "redirect hreflang $alt_lang missing"
done
assert_contains_fixed "$SITE_DIR/index.html" "<link rel=\"alternate\" hreflang=\"x-default\" href=\"https://lorvex.app/en/\" />" "redirect x-default hreflang missing"

assert_contains_fixed "$SITE_DIR/404.html" "<html lang=\"en\" dir=\"ltr\">" "404 html lang marker missing"
assert_contains_fixed "$SITE_DIR/404.html" "<meta name=\"robots\" content=\"noindex,follow\" />" "404 robots meta missing"
assert_contains_fixed "$SITE_DIR/404.html" "<div class=\"lang-switcher\">" "404 language switcher missing"

current_404_count="$( (rg -o 'aria-current=\"page\"' "$SITE_DIR/404.html" || true) | wc -l | tr -d '[:space:]' )"
if [ "$current_404_count" -ne 0 ]; then
  report_failure "404 page should not expose aria-current markers, found $current_404_count"
fi

echo "verify-site: checking copied static assets..."
for asset in "${STATIC_ASSETS[@]}"; do
  assert_file_exists "$SITE_DIR/$asset" "copied static asset"
done

echo "verify-site: checking sitemap coverage..."
for lang in "${LANG_CODES[@]}"; do
  for suffix in "${PAGE_SUFFIXES[@]}"; do
    assert_contains_fixed "$SITE_DIR/sitemap.xml" "<loc>$(page_url "$lang" "$suffix")</loc>" "sitemap loc missing"
  done
done

xdefault_count="$( (rg -o 'hreflang=\"x-default\"' "$SITE_DIR/sitemap.xml" || true) | wc -l | tr -d '[:space:]' )"
expected_page_count=$((LANG_COUNT * ${#PAGE_SUFFIXES[@]}))
if [ "$xdefault_count" -ne "$expected_page_count" ]; then
  report_failure "sitemap x-default count mismatch: expected $expected_page_count, found $xdefault_count"
fi

echo "verify-site: checking placeholder regressions..."
if rg -n 'href=\"#\"' "$SITE_DIR" >"$placeholder_out"; then
  cat "$placeholder_out"
  report_failure "hash placeholder links are not allowed in generated output"
fi

if rg -n -i '>[^<]*(placeholder|pending)[^<]*<' "$SITE_DIR" --glob '*.html' >"$placeholder_out"; then
  cat "$placeholder_out"
  report_failure "placeholder or pending wording detected in generated output"
fi

echo "verify-site: checking sensitive-token leakage..."
blocked_pattern='geminigby|@gmail\.com|api[_-]?key|(^|[^A-Za-z0-9])sk-[A-Za-z0-9]{12,}'
if rg -n -i "$blocked_pattern" "$SITE_DIR" public src >"$blocked_out"; then
  cat "$blocked_out"
  report_failure "blocked personal or secret-like tokens found"
fi

echo "verify-site: checking retired and incorrect public links..."
if rg -n 'github\.com/boyugou/lorvex-app|file bridge sync|scratchpad notes' "$SITE_DIR" src LINK_TARGETS.md >"$blocked_out"; then
  cat "$blocked_out"
  report_failure "retired product wording or repository links found"
fi

if rg -n -i 'available now on macOS|native Windows app|AppImage and \.deb|Android support is on the roadmap|works on macOS, Windows, and Linux|visionOS|Apple Vision Pro|CarPlay' "$SITE_DIR" --glob '*.html' >"$blocked_out"; then
  cat "$blocked_out"
  report_failure "unreleased platform availability claims found"
fi

if rg -n -i 'iCloud or shared folder|shared-folder sync|Tauri \+ React|Touch ID|companion app|Full-screen immersion|Eisenhower matrix|dependency graph, scratchpad|every AI operation is logged|every AI-initiated change|every change is reversible|data never touches an AI provider|the app does not phone home' "$SITE_DIR" --glob '*.html' >"$blocked_out"; then
  cat "$blocked_out"
  report_failure "retired implementation or overbroad privacy claims found"
fi

if rg -n '\.features-secondary[^{]*\{[^}]*repeat\(4' public/styles.css >"$blocked_out"; then
  cat "$blocked_out"
  report_failure "secondary feature cards must not regress to an empty four-column desktop grid"
fi

assert_contains_fixed "$SITE_DIR/en/index.html" "Optional iCloud sync between your Apple devices." "English home iCloud-only sync boundary missing"
if ! node scripts/verify-contrast.js; then
  report_failure "text contrast on published surfaces"
fi
if rg -n -F '?v=' src --glob '*.njk'; then
  report_failure "use the assetUrl filter for versioned template assets"
fi
if ! node scripts/verify-asset-urls.js; then
  report_failure "published stylesheet or script hash does not match generated HTML"
fi
for lang in "${LANG_CODES[@]}"; do
  for page in download changelog; do
    assert_contains_fixed "$SITE_DIR/$lang/$page/index.html" 'href="https://apps.apple.com/app/id6794125930"' "iOS App Store link missing ($lang/$page)"
  done
done
assert_contains_fixed "$SITE_DIR/en/download/index.html" "Apple-native apps for Mac, iPhone, iPad, and Apple Watch." "English download platform statement missing"
assert_contains_fixed "$SITE_DIR/en/trust/index.html" "optional iCloud sync, manual export, or an external AI assistant connected through MCP" "English trust data-egress boundary missing"
assert_contains_fixed "$SITE_DIR/en/trust/index.html" "You choose how long it is kept, or turn it off." "English trust activity-log retention boundary missing"
assert_contains_fixed "$SITE_DIR/en/privacy/index.html" "Permitted external calendar records are mirrored only on the device" "English privacy EventKit local-mirror boundary missing"
assert_contains_fixed "$SITE_DIR/en/privacy/index.html" "are not copied to Lorvex CloudKit" "English privacy EventKit CloudKit boundary missing"

if [ "$failures" -ne 0 ]; then
  echo "verify-site: completed with $failures failure(s)."
  exit 1
fi

echo "verify-site: all checks passed."
