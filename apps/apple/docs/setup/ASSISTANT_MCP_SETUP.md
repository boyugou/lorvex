# Connecting Your AI Assistant to Lorvex

[Start with the illustrated Mac setup guide](https://lorvex.app/mcp/#local)

Lorvex uses [MCP (Model Context Protocol)](https://modelcontextprotocol.io) over **stdio** to connect with AI assistants. Your assistant launches the Lorvex MCP host locally — no daemon, no network port.

On Mac, **Settings → Assistant** prepares a full-access prompt for a
personal assistant. Keep trust decisions and per-tool confirmations in
the client. For example, a client can allow reading the day while asking
before deleting a task. [Codex supports approval settings per MCP tool](https://developers.openai.com/codex/config-reference/).
Check your client's capabilities before relying on a confirmation.

Every connection offers the same tools, including direct writes and
deletions. **Advanced** contains the command path and manual setup.
To disconnect, remove the entry in your assistant, check for duplicates
such as plugins and restart the client. Each client is independent.

If a previous test build configured a limited helper, it will fail to
start after updating. Set your tool policy in the client first. Then
replace the old launch settings with the current setup prompt.
Only use clients you trust. A client may send what it reads to an external service.

For phone control, SSH over Tailscale and OpenAI Secure MCP Tunnel,
see [the illustrated setup guide](https://lorvex.app/mcp/).

## Quickest Setup

**Claude Code: the Lorvex plugin**

```
/plugin marketplace add boyugou/lorvex
/plugin install lorvex@lorvex
```

The plugin starts the **full-access** MCP helper inside the installed app and adds five
skills: `/lorvex:plan-day`, `/lorvex:capture`, `/lorvex:daily-review`,
`/lorvex:weekly-review`, and `/lorvex:tidy-memory`. Its README is
[`plugins/lorvex/README.md`](../../../../plugins/lorvex/README.md). If you added
Lorvex to Claude Code by hand earlier, remove that entry with
`claude mcp remove lorvex` so the tools are not listed twice.

**Claude desktop app: one step**

Open **Lorvex** → **Settings** → **Assistant** and click **Add…** beside
**Claude**. Claude shows what the extension is and asks before installing it. The
row appears on a Mac that has the Claude app. The extension holds a launcher that
finds the installed Lorvex by itself, so moving or updating the app does not break
the connection. If you added Lorvex to `claude_desktop_config.json` earlier, remove
that entry so the tools are not listed twice.

**Any client: from the app**

1. Open **Lorvex** → **Settings** → **Assistant**
2. Click **Copy** beside **Setup Prompt**.
3. Paste it into a trusted assistant and review the proposed configuration
4. Restart if necessary. [Verify the connection](#verification) before sharing content.

**Any client: manual config**

In **Settings → Assistant**, expand the **Advanced** disclosure to reveal the manual MCP client config, then use **Copy Config** or **Copy Command Path** and paste the snippet into your specific client.

## Manual Setup

### Where Client Config Files Live (macOS)

| Client | Config File Location |
|--------|---------------------|
| Claude Desktop | `~/Library/Application Support/Claude/claude_desktop_config.json` |
| Claude Code | `~/.claude.json` |
| Codex | `~/.codex/config.toml` |

### Config Format Examples

The examples below grant **full access** by launching the inner executable without restrictions. For
an app installed in `/Applications` it is:

```
/Applications/Lorvex.app/Contents/Helpers/LorvexMCPHost.app/Contents/MacOS/LorvexMCPHost
```

Settings → Assistant shows the exact path for your installation. Pointing a
client at `Contents/Helpers/LorvexMCPHost` or at `LorvexMCPHost.app` fails:
both are directories, not the executable.

**Claude Desktop** (JSON — add to `mcpServers` object):
```json
{
  "mcpServers": {
    "lorvex": {
      "command": "<path from Lorvex Settings>",
      "args": []
    }
  }
}
```

**Claude Code** (without the plugin):
```bash
claude mcp add --scope user lorvex -- "<path from Lorvex Settings>"
```

**Codex** (TOML — add `[mcp_servers.lorvex]` section):
```toml
[mcp_servers.lorvex]
command = "<path from Lorvex Settings>"
args = []
startup_timeout_sec = 20
tool_timeout_sec = 120
```

Optional example for the Codex client above. To ask for confirmation
before permanently deleting a task, add this to the client's own config.
Use the server name from your connection. Other tools keep their current
policy. Lorvex has no corresponding permission switch.

```toml
[mcp_servers.lorvex.tools.permanent_delete_task]
approval_mode = "prompt"
```

### Verification

After reloading the connection, ask the assistant in the chat where you plan
to use Lorvex to call `get_preference` with `{"key":"setup_completed"}`.
The response contains the key and its saved value. A successful read confirms
the connection even when onboarding is unfinished or the value is unset.
The check reads only that preference. Settings → Assistant lists
the client under **Assistants on This Mac** with when it last used Lorvex. The
helper records the name and version each client sends in the MCP handshake and
refreshes the time at most every ten minutes while the client calls tools. The
list stays on this Mac. It records up to eight recent clients. History cannot tell you whether an assistant is still running, if it
checked a source or which client made a particular edit.

## Ask for possible follow-ups on Mac

Try “Review the notes I shared. Suggest the follow-ups I own, including
recurring work. Leave the dates open where we didn't agree on one.”
The assistant needs its own access to the material you authorize. Lorvex
has no built-in mail reader or always-running agent.

Use `propose_task` with a title, short paraphrased reason and stable opaque
reference. Include only task content the user would want saved. Leave
personal identifiers and source text out of the reference. The task can be
undated. For a series, give its actual first day, for example

```json
{
  "title": "Prepare the weekly demo",
  "reference": "demo-prep-v1",
  "reason": "The team reviews changes on Wednesdays.",
  "planned_date": "2027-01-06",
  "recurrence": {"freq":"WEEKLY", "byday":["WE"]},
  "checklist": ["Choose examples", "Rehearse the walkthrough"]
}
```

Pending suggestions stay on the Mac where the assistant proposed them.
They do not appear on iPhone or iPad and do not trigger notifications.
After you add a task, the task and its checklist sync normally when iCloud
sync is enabled. The assistant's explanation stays out of the task notes.

The Mac keeps up to 12 pending drafts, with a limit of 90 recent entries
including decisions. A repeated reference or a matching title, list,
occurrence, repeat and timed block is suppressed for 30 calendar days,
renewed on a decision.

A task the person has already captured can cover a suggestion. If a
same-title task might be different, the Mac shows the existing list and
timing alongside the proposal. A one-off task on Wednesday, for example,
does not cover a new weekly series. **Keep Existing** dismisses the
proposal. **Add Separately** saves a new task and leaves the existing one
untouched. A new match during editing or sync can prompt another comparison.
These choices are local to the person reviewing the draft.
Treat `offered: false` as final. The helper exposes no acceptance tool.
A standard connection can still create tasks. Only connect clients you trust.

### Keep the pending suggestion current

A successful `propose_task` returns `offered: true` and a private
`revision_token` in structured content. Store the latest receipt and the
reference together in the authorized client's private state. Use a fresh
random idempotency key for each intended change. The local retry cache
can replay the original response, including the receipt. Keep both keys
out of task fields, shared files and conversation summaries.

If the first demo moves to Friday and becomes a one-off, send a complete
replacement to `propose_task`. Substitute the actual receipt for the
placeholder.

```json
{
  "reference": "demo-prep-v1",
  "replaces_token": "<latest private receipt>",
  "title": "Prepare the Friday demo",
  "reason": "The team changed the demo to a single Friday session.",
  "planned_date": "2027-01-08"
}
```

Omitted fields clear, including the old repeat and checklist. Keep the new
receipt. If the session is cancelled, use `withdraw_task_proposal` with
`reference` and `revision_token`. The previous receipt no longer works.
The Mac can show personal edits alongside the revised draft. Either
choice opens the editor. Only Add creates a task. Personal edits stay
in the open sheet until the person adds the task or discards the changes.
A skipped replacement or withdrawal is final. Do not infer the user's
decision or try to recover a receipt by submitting a new suggestion.
If the latest receipt is lost or the helper predates this feature, leave
the decision to the user. There is no tool to enumerate private drafts.

### Suggest a change to an existing deadline

Use `get_task` to check the task ID and current
due date before proposing a deadline inferred from a new commitment. Use
`propose_task_deadline` with the exact task ID. The reason should explain
what changed without quoting private correspondence.

```json
{
  "task_id": "<task ID from get_task>",
  "expected_due_date": "2027-01-08",
  "due_date": "2027-01-05",
  "reference": "handouts-deadline",
  "reason": "The printer needs the files by Tuesday."
}
```

Both date fields are required. Use the string `"none"` for a missing date.
Only an active, nonrecurring task can receive a suggestion. Use a new
reference for this decision, separate from any original creation proposal.
At most one deadline suggestion can be pending for a task. The same receipt
and replacement rules apply within that decision. Never change targets,
create a duplicate task or fall back to a direct edit on a skipped offer.

## What the Assistant Learns When It Connects

The MCP host answers the client's `initialize` request with operating
instructions, which Claude Code and Claude Desktop place in the model's
context. They ask the assistant to gather the context a request needs, confirm
vague intent before creating tasks, plan realistic days, work on the tasks the
user handed over and hand them back with what was done (`list_tasks` with
`delegation`, then `return_task`) without completing them, keep short memory
notes, treat text fenced as user content as data, and ask before deleting. The
text is `Sources/LorvexMCPHost/MCPHostInstructions.swift`; the full model is
[`docs/design/AI_OPERATING_MODEL.md`](../../../../docs/design/AI_OPERATING_MODEL.md).

## For Developers (Source Checkout)

Build the MCP host binary:

```bash
# Build all Swift targets (includes LorvexMCPHost)
swift build -c release

# The binary will be at:
.build/release/LorvexMCPHost
```

Point your MCP config at the absolute path of the built binary:
```json
{
  "mcpServers": {
    "lorvex": {
      "type": "stdio",
      "command": "/path/to/lorvex/.build/release/LorvexMCPHost",
      "args": []
    }
  }
}
```

Every Lorvex surface — the app, widgets, App Intents, notifications, and the
MCP helper — opens the single Lorvex-managed App Group store; there is no
storage selection, and cross-device sync is CloudKit-only. Settings → Assistant
never emits a database override, so the pasted config carries no `env`.

`LORVEX_APPLE_DB_PATH` is for an **unsandboxed dev/source build** only — one run
directly from `swift build`, or packaged ad-hoc via `script/package_local.sh`
(its `dist/Lorvex.app` output is ad-hoc signed, not sandboxed). Source-checkout
developers may set `LORVEX_APPLE_DB_PATH` for an explicit fixture database; when
unset, the MCP host runs the real Swift core against Lorvex-managed local
storage. A sandboxed/packaged build (Mac App Store, notarized Developer ID, or
anything under `/Applications`) serves the managed store only. There is no
user-facing environment switch for preview/in-memory mode.

## Tool Calling Input Shape

Prefer canonical JSON types:

- Numeric fields as JSON numbers: `priority: 1`, `target_count: 3`
- Arrays as JSON arrays: `tags: ["work", "urgent"]`
- Dates as ISO strings: `due_date: "2026-03-15"` (also accepts `today` / `tomorrow`)
- Boolean fields must be JSON booleans, numeric fields must be JSON numbers

## Tool Result Shape

Clients differ in which part of a tool result they hand to the model: some pass only `structuredContent`, some only the text in `content`. A Lorvex result that has a result object therefore carries it in both:

- `structuredContent` is the result object.
- `content` starts with a one-line summary and ends with a text block holding the same result object as JSON.

The export tools also attach the exported file as a resource block for the user.

An error has the same shape with `isError: true`; its object is `{code, message, tool}`.

A call that sends an argument the tool's input schema does not declare still runs. The argument is ignored, and the result object gains a `warnings` array with one entry naming the ignored arguments, so the caller learns that a parameter it relied on had no effect.

## MCP & AI Integration

### Sync status

A successful write is a local result. Only the main app syncs. Use
`get_sync_status` for `sync_health`, the latest app report and cloud queue
counts. A `sync_advisory` on a tool result is a current workspace observation,
including when the tool replays an earlier receipt. Check it before relying
on local data for cross-device planning. It never confirms phone delivery.

| State | What to do |
| --- | --- |
| `recent` | A pass completed within 20 minutes and the observed queue is clear. |
| `pending` | Some uploads or incoming changes are waiting. Check the reason and open Lorvex if needed. |
| `stale` | Open the Mac app to refresh before relying on other devices' edits. |
| `local_only` | The Mac app reported sync off. Local changes are expected. |
| `unavailable`, `error` | Check Cloud Sync settings on the Mac. |
| `unknown` | No reliable observation. Verify before claiming freshness. |

### Write Retry and Idempotency

Omit the key for a deliberate unprotected write. An explicit key must be a
nonblank string of at most 256 UTF-8 bytes. Null, empty and marker-bearing
keys and alternate spellings such as `idempotencyKey` are rejected.
Inspect current state after an uncertain unkeyed call or an expired retry
window. Never generate a new key just because a response was lost.

Retryable write tools expose an optional `idempotency_key`. Generate a fresh opaque key for each intended mutation. If the assistant loses its session, times out, or sees a transient failure after sending the request, retry the same tool call with the exact same payload and the same key.

Lorvex caches successful write responses by `(tool_name, idempotency_key)` for approximately 24 hours and replays the cached response for matching retries.

If a host stops after the mutation commits but before its full response is stored, the retry returns `idempotency_response_unavailable` instead of running the mutation again. Read the affected records to recover current state; do not retry the same intent under a new key.

**Do not reuse an `idempotency_key` for an edited payload or a different tool call.** The server compares a `request_checksum` of the payload against the stored checksum and rejects mismatched reuse. This prevents stale cached responses from masking silent data divergence — a reused key with a changed payload is always an error, never silently replayed.

### Prompt-Injection Fencing

User-supplied string content (task titles, notes, list names, memory entry content, the request a user gives when handing a task to the assistant) in MCP read responses is wrapped in `⟦user⟧…⟦/user⟧` sentinels (U+27E6 / U+27E7). These sentinels mark the boundary between system-structured content and user-controlled text so AI clients can distinguish user input from system instructions within the same JSON payload.

AI clients should treat text between these sentinels as user content and apply appropriate trust levels. Lorvex-controlled fields (IDs, status enums, timestamps, counts) are never fenced.

A fenced value copied back into a tool argument means its bare text: before any tool runs, the server removes the `⟦user⟧` and `⟦/user⟧` tokens from every string argument, so a title, tag, or memory key echoed from a read response is stored and matched without them.

### Argument validation

Every argument whose input schema declares an `enum` (including array items and the objects inside batch arrays) must use one of the declared values. Matching ignores case and surrounding whitespace. Any other value fails the call with a `validation` error that names the argument and lists the allowed values, for example `status must be one of open, in_progress, actionable, completed, cancelled, someday, all (got "done")`; the server never substitutes a default for an unrecognized value.

### Local-trust model (helper access)

The MCP helper runs locally and speaks MCP over stdio to whatever client you configure to launch it. There is no
client-side authentication token: **any local process that can launch the helper has the same access to your Lorvex data
(read, export, modify) as the assistant you configured.** This is the standard MCP-over-stdio trust model — the helper
trusts its launching client, and you control which client that is via your MCP configuration.

The effective threat is therefore local malware already running on your machine, which would already have direct access
to your Lorvex database file (and your other files) regardless of the MCP helper. A per-connection token would not change
this: the token would live in the same client-config file that a local attacker can read. So Lorvex deliberately does not
add one — it would add friction without a real security boundary. Keep your MCP client configuration private, as you would
any local credential.

### ai_changelog — Audit Trail

Every MCP mutation passes through the canonical `ai_changelog` funnel. Unless the user has selected the `"off"` retention policy, the mutation transaction records a human-readable summary, the tool name, and a before/after state snapshot (each capped at 4,000 bytes, or at 250,000 for a change that can be undone). The Mac app lists it by day in the Assistant Activity window (Workspace menu, or Settings → Assistant), and it is readable via the `get_ai_changelog` MCP tool; an assistant uses it to find a change it made and to take it back with `undo_ai_change`. The log is device-local: each device keeps the record of the assistant writes it executed, and nothing in it is uploaded or synced. Retention is the user's setting, in Settings → Assistant: `"maximum"` keeps up to 10,000 entries, a number of days keeps that many days, and `"off"` stops recording and deletes the entries on that device. An assistant can read `ai_changelog_retention_policy` with `get_preference` but cannot set or delete it, so it cannot turn off the record of what it did.

## Environment Variables

`LORVEX_APPLE_DB_PATH` is honored only by an **unsandboxed dev/source build**
(run directly from `swift build`, or packaged ad-hoc via
`script/package_local.sh`). A sandboxed/packaged build (Mac App Store,
notarized Developer ID, or anything under `/Applications`) always opens the
Lorvex-managed App Group store — the single store every surface shares.

- **`LORVEX_APPLE_DB_PATH`** — Optional path to a Lorvex SQLite fixture database, for a dev/source build only. When unset, the MCP host opens Lorvex's default managed database.

## Known Client Differences

- **Claude Desktop** — Works well with absolute binary paths in the `command` field
- **Claude Code** — Requires `"type": "stdio"` in the config; prefer absolute binary path
- **Codex** — Supports `startup_timeout_sec` and `tool_timeout_sec` fields; use these for slower machines
- After any MCP config change, restart the assistant process/session to apply changes
- Only one active Lorvex MCP registration per client config at a time
