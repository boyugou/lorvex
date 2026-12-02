# CLAUDE.md

## Project

Static multilingual marketing site for lorvex.app, built with Eleventy.

## Commands

- `npm install` — install dependencies
- `npm run build` — build site into `_site/`
- `npm run dev` — local dev server
- `npm run verify` — full multilingual verification
- `npm run audit:i18n-quality` — translation quality audit
- `npm run audit:i18n-style` — translation style audit

## Deployment

**No GitHub Actions.** Publish from this working tree:

1. Commit and push the `site` branch.
2. Run `scripts/deploy.sh` (`--dry-run` shows the commit and does not push). It builds, runs
   `npm run verify`, and commits the built files to `gh-pages`.

This is the orphan `site` branch of the Lorvex repository (`boyugou/lorvex`). The `main` branch holds the app
and no website file. GitHub Pages serves the `gh-pages` branch, which holds only the built output, at
`lorvex.app`.

## Structure

- `src/pages/` — Nunjucks page templates
- `src/_data/i18n/*.json` — translations for the supported app languages
- `src/_data/languages.json` — language registry
- `src/_includes/` — layout templates
- `public/` — static assets (passthrough copy)
- `_site/` — build output (gitignored)
- `scripts/` — verification and audit scripts
