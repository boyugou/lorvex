# App Store Listing Metadata (draft)

Draft copy for the Lorvex App Store Connect listing (macOS and iOS/iPadOS).
This is repo-side draft material the owner pastes
into App Store Connect; it is not itself submitted by any script. Keep it
factual — App Review reads the listing against the app's actual behavior, and
the product deliberately avoids promotional superlatives.

Product facts this copy must stay consistent with: Lorvex is an AI-first,
MCP-hosted task/calendar/habit/memory planner; it is local-first with optional
iCloud (CloudKit private database) sync; it contains no embedded AI model and
no analytics, tracking, ads, or accounts; public support routes through
`https://lorvex.app/support/` (no public email).
See `../../../PRIVACY.md`, `docs/vision/DESIGN_PHILOSOPHY.md`, and
`docs/reference/FEATURES.md`.

Companion release materials: `APP_STORE_PRIVACY_ANSWERS.md` (the exact App
Privacy questionnaire answers) and `APP_STORE_SCREENSHOTS.md` (the screenshot
sizes and shot list). The submission steps only the Apple Developer account
holder can take are listed in `DISTRIBUTION.md` under "App Store listing
metadata and account-only actions".

## Field length limits (App Store Connect)

| Field | Limit | Editable without a new binary? |
|---|---|---|
| App name | 30 chars | With a new version |
| Subtitle | 30 chars | With a new version |
| Promotional text | 170 chars | Yes, any time |
| Keywords | 100 chars total (comma-separated, spaces count) | With a new version |
| Description | 4000 chars | With a new version |
| What's New (release notes) | 4000 chars | With each version |
| Support URL / Marketing URL / Privacy Policy URL | standard URL | Yes (support/marketing) |

Verify the current limits in App Store Connect at submission — Apple changes
them independently of this repo.

## App name

```
Lorvex
```

## Subtitle (<=30 chars)

Primary (24 chars):

```
AI-first planner via MCP
```

Alternates, all within 30 chars:

- `Local-first, AI-run planner` (27)
- `Tasks, calendar, habits, AI` (27)

## Keywords (<=100 chars, comma-separated, no spaces)

```
task,todo,planner,calendar,habits,MCP,AI,GTD,focus,reminders,schedule,agenda,someday,tags
```

89 characters. Notes for tuning:

- Do not include the app name (`Lorvex`) or the category name
  (`Productivity`) — the store already indexes the app on both, so spending
  keyword budget on them is wasted.
- Roughly 11 characters of headroom remain for the owner to add a term.
- Singular/plural and comma-separated synonyms are indexed independently; no
  need to repeat both `task` and `tasks`.

## Promotional text and description

[Localized App Store copy](app-store-copy.json) contains the promotional text
and full description for the 15 existing storefront localizations on both
platforms. The English and Chinese versions use the same product positioning
as the other languages. Use the entry matching the App Store Connect locale.

The promotion appears above the description and can be updated independently.
The full description belongs to a platform version and takes effect when that
version is released.

## What's New (version 1.0.0, initial release)

```
First public release of Lorvex.

- AI-first planning through a built-in local MCP server, so an MCP-capable
  assistant you connect can manage your tasks, calendar, habits, and notes.
- Native macOS, iPhone, and iPad apps, with widgets, App Intents/Shortcuts,
  Spotlight, and an Apple Watch companion.
- Local-first storage with optional, encrypted iCloud sync across your own
  devices.
- No analytics, tracking, ads, or account.
```

For later versions, replace this with the actual change list for that build.

## URLs and other listing fields

- **Privacy Policy URL:** `https://lorvex.app/privacy/`
  (matches the in-app policy link in `PrivacyPolicySummary.swift`).
- **Support URL:** `https://lorvex.app/support/` — the public support/contact
  page.
- **Marketing URL (optional):** `https://lorvex.app/`, or omit.
- **Primary category:** Productivity. **Secondary category (optional):** Utilities
  is the closest honest fit for a task/calendar/habit manager; it is optional and
  can be left empty without affecting the listing.
- **Copyright:** e.g. `2026 Boyu Gou` (owner sets the legal string).
- **Age rating:** answer the current age-rating questionnaire in App Store
  Connect. Lorvex has no mature content; the expected outcome is the lowest
  rating, but the questionnaire is mandatory and must be completed per
  platform.

## App Review notes (paste into App Review Information)

App Review reads these to test the app. Draft:

```
Lorvex is a local, single-user planner. No account or sign-in is required;
launch the app and it works immediately against on-device storage.

Lorvex contains no embedded AI model. Its "AI-first" design means the app
hosts a local MCP (Model Context Protocol) server that an external,
user-configured MCP client (e.g. Claude Desktop) can connect to over an
on-device connection to read and modify the user's planner data. This
connection is off by default and requires the user to configure a client;
Lorvex itself transmits no user data to any third party. This satisfies the
third-party-AI disclosure expectation in Guideline 5.1.2 — the app does not
call any AI service on its own.

Optional iCloud sync uses the CloudKit private database and is off until the
user enables it. There is no analytics, tracking, or advertising.
```

Adjust to match the exact submitted build (for example, whether iCloud sync is
enabled in that binary's entitlements).
