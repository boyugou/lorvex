# Connecting personal assistants from another device

Lorvex continues to expose one full-access stdio server per client. A remote connection
is an explicit choice by the Mac owner. Use an existing assistant's remote controls,
private SSH, or the official OpenAI Secure MCP Tunnel client. The Mac app generates
configuration locally. It does not open a port, provision accounts, handle keys,
install background jobs or accept a second transport in its sandbox.

## Failure boundaries

- A caller can omit a retry key. If it provides one, reject invalid keys before
  dispatch. The durable claim and original response stay in the managed store.
  Only the same intent, key, tool and arguments may be retried within retention.
  An uncertain unkeyed write requires inspection, never automatic resubmission.
- The main app alone owns CloudKit. Offer to start it in the background when
  connecting. Continue using the committed-change signal and main-app outbox
  processing. A helper may only report what the local queue and app report show.
- Sample sync health after dispatch, including on replay. Never cache that observation
  with the original receipt. Do not turn a committed mutation into an error if
  diagnostics fail. A healthy queue cannot prove another device applied a change.
- Evaluate assistants on disposable data and verify actual state, including changes
  they were not asked to make. A smaller tool list by itself is not a goal.

## Verification

From `apps/apple`, build the SwiftPM helper with `swift build --product LorvexMCPHost`.
Use only the development binary. The installed helper always opens the real workspace.

- With the official CLI on PATH, `uv run python script/mcp_tunnel_smoke.py --host .build/debug/LorvexMCPHost`
  uses a temporary home, a sample profile, and the official in-memory
  development proxy on loopback. It tests discovery, a keyed task creation,
  replay, an invalid key and a status read. It needs no cloud account.
- Seed one disposable fictional week. Give a fresh assistant the output of
  `brief` and let it operate only on the copy. Use a fresh copy per scenario.
  Run the last command after the assistant has finished.

```sh
work=$(mktemp -d)
uv run python script/mcp_assistant_session.py seed "$work/base"
uv run python script/mcp_assistant_session.py copy "$work/base" "$work/case"
uv run python script/mcp_assistant_session.py brief "$work/case" done-today
uv run python script/mcp_assistant_outcomes.py "$work/base" "$work/case" done-today
```

The score checks two completions, two habit counts, a deferral, preserved
deadlines and changes outside the request. The `week` scenario checks that
a forward-looking review gathered evidence without mutating the workspace.
Review the actual answer separately. Times measure calls inside the harness,
excluding host startup, model reasoning and network travel. Bytes measure
returned content, not tokens billed by a provider.

In a first run on a disposable week, an assistant used nine calls without
errors for `done-today`. The stored result passed, but the completion response
still marked a finished expense report as unhandled. A core regression test
now covers this across task states. Replaying the same calls on a fresh copy
verified both the outcome and the corrected response. This single run cannot
establish an aggregate improvement in assistant success rate.
