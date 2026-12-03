# Lorvex Site

Static marketing website for `lorvex.app`, built with Eleventy and generated as a multilingual static site.

## Architecture

- Source templates live in `src/`
- Static passthrough assets live in `public/`
- Generated output is written to `_site/`
- Language registry lives in `src/_data/languages.json`
- Per-language translations live in `src/_data/i18n/*.json`
- Versioned support and privacy copy lives in `src/_data/publicInfo.json`
- Shared support and privacy markup lives in `src/_includes/*-content.njk`
- Audited public-claim boundaries live in `docs/PRODUCT_FACTS.md`

The site ships every language listed in `src/_data/languages.json` across 7 public pages:

- Home
- Vision
- Trust
- Download
- Changelog
- Support
- Privacy

The root URL uses the visitor's saved language or browser preferences.
Simplified and Traditional Chinese use `zh-Hans` and `zh-Hant`. Brazilian Portuguese
uses `pt-BR`. Old `/zh/`, `/pt/`, and `/ml/` links still open the corresponding
page in Simplified Chinese, Brazilian Portuguese, or English respectively.
The root `/support/` and `/privacy/` URLs render the authoritative English support and privacy pages directly for App Store metadata. Localized equivalents live at `/<lang>/support/` and `/<lang>/privacy/`.

## Commands

Install dependencies:

```bash
npm install
```

Build the generated site:

```bash
npm run build
```

Run the full multilingual verifier:

```bash
npm run verify
```

Optional DNS/domain check:

```bash
bash scripts/check-domain.sh lorvex.app <github-user>.github.io
```

## What Verification Covers

`scripts/verify-site.sh` rebuilds the site and verifies:

- website locales against the app’s declared localizations on the public `main` branch (requires network access)
- translation file parity against English keys
- support/privacy locale coverage and key parity against the authoritative English copy
- generated `_site/<lang>/...` page matrix for every language
- hreflang coverage and sitemap coverage
- language switcher presence and active-state markers
- navigation consistency and `aria-current="page"` correctness
- copied static assets in `_site/`
- RTL page markers for every RTL locale in the registry
- redirect-page language detection hooks
- placeholder links, placeholder wording, and secret-like token leakage
- retired product claims and required storage, sync, platform, and privacy boundaries
- removal of obsolete root-level legacy site files

## Where this lives

This is the `site` branch of the Lorvex repository. It is an orphan branch: it shares no file and no history
with `main`, where the app lives. The built pages are on the `gh-pages` branch of the same repository, which
GitHub Pages serves at `lorvex.app`.

Work on the site in a working tree of its own, so the app's checkout is untouched:

```bash
git worktree add ../lorvex-site site     # run in a checkout of the repository
```

## Deployment

```bash
scripts/deploy.sh            # build, verify, publish
scripts/deploy.sh --dry-run  # build, verify, prepare the commit, show it, and do not push
```

The script refuses to run unless the branch is `site`, the working tree is clean and the commit is already on
the remote. It then builds the site, runs the verifier, and commits the built files to `gh-pages` with a
message that names the source commit. No hosted workflow builds or publishes anything.

The `gh-pages` branch contains only the built output (`_site/`), not the source code. `public/CNAME` holds the
custom domain and is copied into every build.

The CSS sources live in `src/styles/`. Each page loads one fingerprinted stylesheet.
`config/stylesheets.js` lists its shared and page-specific parts; put appearance colors
in `tokens.css`. The verifier checks both palettes, bundle contents, and the 800-line source limit.

The web icons come from the app’s layered icon. Run
`uv run scripts/export-icons.py /path/to/lorvex/apps/apple/Resources/AppIcon/AppIcon.icon`
after changing the artwork. The 512-pixel export also serves as the social preview.
