# Public Product Facts

This document is the baseline for claims published on `lorvex.app`. It is not
a roadmap. Public copy should describe only behavior that the current Apple
implementation supports, and unreleased apps must remain labeled as coming
soon.

Check the published GitHub release and US App Store listing before deployment.
The download and changelog templates read `src/_data/releaseFacts.json`.
Earlier feature audits covered storage, scheduling and calendar behavior.

## Homepage

The tour uses sample data from the public 1.0.8 build 256 source (`02972cd2`).
It switches between real screenshots of Today, Calendar and Habits.
The conversation illustrates an optional workflow in the user's own assistant.
Mention read, change and delete access and where the user sets approvals
before linking to the setup guide.

## Storage and sync

- Lorvex is local-first. Its app-owned planning data is stored in a managed
  SQLite database on the device.
- Cross-device sync is optional and uses the user's private CloudKit database.
- There is no user-facing external-database picker and no shared-folder,
  Dropbox, or other file-based sync mode. Import and export are portability
  features, not live sync.
- An unsandboxed development build may accept an internal database-path
  override. That is a development mechanism and must never be advertised as a
  product feature.

App sources: `apps/apple/docs/reference/FEATURES.md` (Managed App Group storage
and CloudKit sync), `apps/apple/core/Sources/LorvexRuntime/DbLocator.swift`, and
`apps/apple/Tests/LorvexAppleTests/ManagedStorageInvariantTests.swift`.

## Calendar boundary

- With permission, Lorvex reads selected system-calendar records through
  EventKit and keeps a device-local mirror for display and planning.
- Provider-owned calendar events remain read-only in Lorvex.
- On macOS, Lorvex-created events can be written to the system calendar. The
  iPhone and iPad apps do not write to Apple Calendar.
- The external EventKit mirror is not Lorvex-owned data and is not copied into
  Lorvex CloudKit. The calendar provider may independently sync its own events.
- The calendar has day, week, and month views, and tasks can be linked to
  calendar events.
- Today is one list: the tasks that are overdue, planned for today, or
  started, with the assistant's short briefing for the day when it wrote one.
  There is no separate focus list and no "current task" label.
- Suggest Times lays today's tasks into the free working time around calendar
  events within the user's working hours, each task at the earliest free time
  long enough to hold it; the user accepts or dismisses the suggestion, and an
  MCP assistant can propose and save the same times. It does not model energy
  or other personal patterns.

App sources: `apps/apple/docs/reference/FEATURES.md` (EventKit mirroring and
write-back rows) and `apps/apple/docs/SURFACE_DESIGN.md`.

## AI boundary

- Lorvex has no built-in or hosted AI model.
- A user may explicitly connect an external AI assistant through the local MCP
  host. That assistant can read and modify data through the exposed tools and
  is governed by its own provider's terms.
- AI-initiated writes are recorded in the AI activity log, which the app shows
  under Today ("The assistant changed N things today") and in Settings. The
  user chooses how long the log is kept (7, 30, or 90 days, a custom number of
  days, or a 10,000-entry maximum) or turns it off, which stops recording and
  clears retained entries. Do not claim that every change or every read is
  logged, or that every operation is reversible.
- The AI activity log stays on the device that recorded it. It is never synced.
- Each device keeps daily backups on that device: the last 7 days the app ran and
  one from each of the 4 weeks before. A deleted item can remain in them, in the
  activity log, and, encrypted, in iCloud until the user deletes Lorvex's iCloud
  data. Do not promise that a deletion removes every copy at once.
- Read the MCP tool count from `src/_data/releaseFacts.json`. It changes
  with the published build.

App sources: `PRIVACY.md`, `apps/apple/docs/reference/FEATURES.md`, and
`apps/apple/script/mcp_tool_manifest.json`.

## Platforms and release state

- The shipping line is Apple-native Swift: a Mac app, an iPhone and iPad app,
  and an Apple Watch app. The watch app ships inside the iPhone app and works
  through the paired iPhone.
- The site may also name these surfaces: widgets on the Home Screen, the Lock
  Screen, and the Mac desktop; a Control Center control; Siri and Shortcuts
  phrases; Spotlight; the Mac menu bar Today view; and keyboard control on Mac
  and iPad.
- The notarized Mac download requires Apple silicon and macOS 15 or later.
  Check the minimum OS for each platform in the generated release facts.
- The released build declares 30 localizations in its mobile Info.plist.

- Version 1.0.0 is the first public release. The Mac app is published as a
  Developer ID-signed, Apple-notarized `.dmg` on the GitHub releases page of
  `github.com/boyugou/lorvex`, under the constant asset name
  `Lorvex-macOS-arm64.dmg`, so
  `https://github.com/boyugou/lorvex/releases/latest/download/Lorvex-macOS-arm64.dmg`
  always serves the newest one. It runs on Apple silicon only and does not
  update itself; the download page says both.
- The iPhone and iPad App Store listing, with the Apple Watch app, went live
  on November 30, 2026. Download and Changelog link to the listing without
  hardcoding a storefront. Availability depends on the user's Apple Account
  region.
- Download offers one working route per device family. The QR code and
  mobile button use the same public App Store URL. Verify the code from
  a desktop screenshot and keep the button usable without JavaScript.
  The Mac card links to the signed download and the matching release notes.
  Homebrew users can copy the command manually if the clipboard is unavailable.
- iPhone and iPad are full native applications, not merely companion apps.

App sources: `apps/apple/Package.swift`, `apps/apple/Config/XcodeGen/project.yml`
(the iPhone app embeds the watch app), `apps/apple/docs/reference/FEATURES.md`,
and `apps/apple/docs/SURFACE_DESIGN.md`.

## Claims to avoid

- Shared-folder or user-selected-database sync.
- Tauri or React as the Apple app implementation.
- visionOS or Apple Vision Pro apps, a CarPlay app, or a Live Activity; none of
  them ships.
- Touch ID unless a verified user-facing implementation ships.
- Human-facing Scratchpad, Eisenhower, Kanban, or dependency-graph workspaces
  unless those surfaces are implemented and re-audited.
- An open-source website: the site's source is public, on the `site` branch
  of `boyugou/lorvex`, but that branch carries no license file. The app and
  its MCP server are the open-source parts.
- “Every AI operation is logged,” “every AI-initiated change is recorded,”
  “every change is reversible,” “data never leaves the device,” or “the app
  never phones home.” Each statement erases a real boundary such as reads, the
  activity-log retention setting, irreversible deletes, optional iCloud,
  export, or the external MCP client.

## Website release checklist

Before publishing changed product copy:

1. Compare the claim with the current app code or a current reference document.
2. Update all registered site locales, not only English.
3. Run `npm run verify`, `npm run audit:i18n-quality`, and
   `npm run audit:i18n-style`.
4. Inspect the generated English home, vision, trust, download, privacy, and
   support pages.
5. Update the audited app commit above when the implementation baseline moves.

After each GitHub release, run `python3 scripts/release-facts.py --write` in the
site checkout. It reads the tagged app source and public US App Store listing,
and retains the previous version for the changelog. For a new marketing version,
add its localized changelog summary to every language file. Build, verify, and
publish the site with `scripts/deploy.sh`.
