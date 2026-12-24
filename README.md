<div align="center">

<img src="apps/apple/Resources/AppIcon/master_1024.png" alt="Lorvex" width="128" height="128">

# Lorvex

**Plan your day on Mac or iPhone, on your own or with your AI assistant.**

[![License](https://img.shields.io/badge/license-Apache--2.0-blue?style=flat-square)](LICENSE)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white)](apps/apple)
[![Platforms](https://img.shields.io/badge/platforms-macOS%20·%20iOS%20·%20iPadOS%20·%20watchOS-black?style=flat-square&logo=apple&logoColor=white)](apps/apple)
[![MCP](https://img.shields.io/badge/MCP-126%20tools-6B57D2?style=flat-square)](https://lorvex.app/mcp/)

[Website](https://lorvex.app) · [Download for Mac](https://github.com/boyugou/lorvex/releases/latest) · [iPhone and iPad on the App Store](https://apps.apple.com/app/id6794125930) · [Getting started](#getting-started) · [MCP setup](#connect-an-ai-assistant) · [Documentation](#documentation) · [Privacy](PRIVACY.md)

<br>

<a href="docs/images/mac-today.png"><img src="docs/images/mac-today.png" alt="Today on Mac with a briefing, a suggested next task and the schedule alongside" width="880"></a>

<br><sub>Development preview with sample data · <a href="https://github.com/boyugou/lorvex/releases/latest">Latest release</a></sub><br><br>

<table>
  <tr>
    <td align="center" width="33%"><a href="docs/images/iphone-today.png"><img src="docs/images/iphone-today.png" alt="Today showing the next meeting, three tasks and a morning routine" width="250"></a></td>
    <td align="center" width="33%"><a href="docs/images/iphone-quick-add.png"><img src="docs/images/iphone-quick-add.png" alt="Capture recognizes a work task for tomorrow, a 20-minute estimate, a deadline and high priority" width="250"></a></td>
    <td align="center" width="33%"><a href="docs/images/iphone-calendar.png"><img src="docs/images/iphone-calendar.png" alt="A week with tasks and meetings on the same calendar" width="250"></a></td>
  </tr>
  <tr>
    <td align="center"><sub>See what fits before the next meeting</sub></td>
    <td align="center"><sub>Write a task in one sentence</sub></td>
    <td align="center"><sub>Plan around the week’s events</sub></td>
  </tr>
</table>

</div>

---

Ask your assistant to fit a writing session around your meetings. Open Today
after a meeting to pick up the next step on your checklist. If the afternoon
gets away from you, use Daily Review to pick another day. Your assistant sees the revised plan
the next time it reads Lorvex.

The Mac app gives a connected assistant 126 tools through the Model Context
Protocol (MCP), covering tasks, calendars, habits and reviews. You can plan
and edit directly on Mac, iPhone and iPad. With iCloud sync enabled, edits
you make on your phone reach the Mac and its connected assistant.

- **Local-first.** Everything lives in a SQLite database on your device. No
  accounts, no server of ours, fully usable offline.
- **Private sync.** Optional multi-device sync through your own iCloud
  (CloudKit private database) with encrypted payloads — multi-master,
  conflict-free (HLC clocks + last-writer-wins registers). We cannot read your
  data; there is nowhere for us to read it from.
- **No embedded AI, no tracking.** Lorvex ships no model, no analytics, no
  ads. Intelligence comes from *your* assistant, connected on *your* terms.
- **Native everywhere.** macOS, iPhone, iPad, Apple Watch, widgets,
  Shortcuts, Spotlight, and your system calendars through EventKit (events
  you create on the Mac are written back to Apple Calendar; iPhone and iPad
  read it).
- **Thirty languages.** The apps, widgets, and Shortcuts follow your system
  language, from Arabic to Vietnamese, right-to-left scripts included.

## How it works

```
┌──────────────┐   MCP (stdio)   ┌───────────────┐        ┌──────────────────┐
│ AI assistant │ ◄─────────────► │ LorvexMCPHost │ ◄────► │  Pure-Swift core │
│  (Claude, …) │    126 tools    │ (MCP server)  │        │  SQLite (GRDB)   │
└──────────────┘                 └───────────────┘        └────────┬─────────┘
                                                                   │ encrypted
┌──────────────┐   read / act    ┌───────────────────────┐         │ envelopes
│     You      │ ◄─────────────► │ Native apps & widgets │ ◄───────┴────────►  your iCloud
└──────────────┘                 └───────────────────────┘   (CloudKit private DB,
                                                              multi-master sync)
```

Every mutation — human or AI — flows through one audited write surface with
idempotency keys and a changelog, then syncs as an encrypted envelope in your
private CloudKit database. Other devices merge deterministically; no device is
"the server."

## Repository layout

The repository holds the Apple app plus the contracts it owns:

```
lorvex/
├── apps/
│   └── apple/     Apple-native app — Swift 6, SwiftUI/AppKit, SwiftPM.
├── schema/        SQLite schema (the Apple app's authority) + sync payload manifests.
├── cloudkit/      CloudKit record-type template and deploy tooling (Apple-owned).
├── spec/          Cross-implementation behavior contracts: docs + test-vector fixtures.
└── docs/          Project-level documentation (see docs/INDEX.md).
```

Lorvex began as a cross-platform Tauri app. That implementation was removed on
2026-09-17; this repository is the Apple-native app only.

## Supported systems

| Device | Minimum system |
| --- | --- |
| Mac with Apple silicon | macOS 15 |
| iPhone | iOS 18 |
| iPad | iPadOS 18 |
| Apple Watch | watchOS 26 |

## Install

On an Apple silicon Mac running macOS 15 or later, download
`Lorvex-macOS-arm64.dmg` from the [latest release](https://github.com/boyugou/lorvex/releases/latest).
Open the disk image and drag Lorvex to Applications. To update, download the latest image.

With Homebrew, install the same notarized app using
`brew install --cask boyugou/tap/lorvex`.
Use `brew upgrade --cask boyugou/tap/lorvex` to update it.

Lorvex works offline. Turn on iCloud sync to use the same workspace across your devices.

## Getting started

### Apple app (macOS)

Use Xcode 27.x; Xcode 26.x does not compile the source. For device requirements, see [Supported systems](#supported-systems).

```bash
cd apps/apple
./script/verify_swift.sh --core   # build, compile string catalogs, run app and core tests
./script/build_and_run.sh --verify   # build, verify, and launch the macOS app
```

iOS / watchOS build through the XcodeGen-generated project — see
[`apps/apple/CLAUDE.md`](apps/apple/CLAUDE.md) for the full developer manual
and [`apps/apple/docs/release.md`](apps/apple/docs/release.md) for packaging.

## Connect an AI assistant

[Open the illustrated setup guide](https://lorvex.app/mcp/) for
[Mac](https://lorvex.app/mcp/#local), [phone control](https://lorvex.app/mcp/#phone),
[OpenAI Secure MCP Tunnel](https://lorvex.app/mcp/#openai-secure-mcp-tunnel)
or [SSH over a private network](https://lorvex.app/mcp/#ssh-over-a-private-network).

On Mac, **Settings → Assistant** prepares a full-access connection.
Click **Add…** beside Claude for the Claude desktop app, or copy the setup prompt
to another assistant you trust. Manage individual tool approvals
in that client. [Verify the connection](apps/apple/docs/setup/ASSISTANT_MCP_SETUP.md#verification)
with a single preference read.

The Claude Code plugin sets up a full-access connection and adds skills for planning a day, capturing tasks, the weekly
review, and tidying the assistant's memory
([`plugins/lorvex`](plugins/lorvex/README.md)):

```
/plugin marketplace add boyugou/lorvex
/plugin install lorvex@lorvex
```

For full access from a source checkout, build the MCP host and point an MCP client at it.

```bash
cd apps/apple && swift build -c release --product LorvexMCPHost
```

```json
{
  "mcpServers": {
    "lorvex": {
      "type": "stdio",
      "command": "/path/to/lorvex/apps/apple/.build/release/LorvexMCPHost"
    }
  }
}
```

Full client-by-client instructions (Claude Desktop, Claude Code, and others):
[`apps/apple/docs/setup/ASSISTANT_MCP_SETUP.md`](apps/apple/docs/setup/ASSISTANT_MCP_SETUP.md).

## Documentation

| Topic | Where |
|---|---|
| Documentation index | [`docs/INDEX.md`](docs/INDEX.md) |
| Design philosophy & non-goals | [`docs/vision/DESIGN_PHILOSOPHY.md`](docs/vision/DESIGN_PHILOSOPHY.md) |
| Assistant operating model (instructions, skills, tool design) | [`docs/design/AI_OPERATING_MODEL.md`](docs/design/AI_OPERATING_MODEL.md) |
| Sync semantics (HLC, LWW, idempotency) | [`docs/design/SYNC_APPLY_SEMANTICS.md`](docs/design/SYNC_APPLY_SEMANTICS.md) |
| Schema & data-infrastructure invariants | [`docs/design/SCHEMA_OPTIMALITY.md`](docs/design/SCHEMA_OPTIMALITY.md) |
| Export / backup format | [`spec/EXPORT_FORMAT.md`](spec/EXPORT_FORMAT.md) |
| Feature inventory | [`apps/apple/docs/reference/FEATURES.md`](apps/apple/docs/reference/FEATURES.md) |
| User guide | [`apps/apple/docs/USER_GUIDE.md`](apps/apple/docs/USER_GUIDE.md) |
| Roadmap & status | [`ROADMAP.md`](ROADMAP.md) |

## Status

Mac and iOS updates reach internal testers through TestFlight. Find published
versions and signed, notarized Mac downloads on [GitHub Releases](https://github.com/boyugou/lorvex/releases).
The [build verification records](docs/releases/) document testing and distribution for individual builds. See the [roadmap](ROADMAP.md) for ongoing work.

## Privacy

Local data, your iCloud, our zero access — the full policy is in
[`PRIVACY.md`](PRIVACY.md). Lorvex collects nothing: no accounts, no
analytics, no telemetry, no third-party services.

## Contributing & support

- Contributions: see [`apps/apple/docs/CONTRIBUTING.md`](apps/apple/docs/CONTRIBUTING.md).
- Issues and feature requests: [GitHub Issues](https://github.com/boyugou/lorvex/issues).
- Support: [lorvex.app/support](https://lorvex.app/support/).
- Security issues: report them privately, as described in [`SECURITY.md`](SECURITY.md).

## License

[Apache-2.0](LICENSE)
