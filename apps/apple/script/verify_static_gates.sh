#!/usr/bin/env bash
# Run before pushing and before cutting a build. The tier reads SwiftPM metadata
# and may build the MCP helper. See docs/development/VERIFICATION.md for isolation
# and the checks that require a separate machine.
#
# The tier is the region of verify_all.sh between its begin and end marker lines, so the
# list of gates has one source and the standalone run cannot fall behind the full gate.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/script/app_metadata.sh"
cd "$ROOT_DIR"

TIER="$(awk '
  $0 == "# --- static tier: begin ---" { inside = 1; next }
  $0 == "# --- static tier: end ---" { inside = 0 }
  inside
' script/verify_all.sh)"
if [[ -z "$TIER" ]]; then
  echo "verify_static_gates: script/verify_all.sh has no static tier between its markers" >&2
  exit 1
fi
eval "$TIER"
echo "verify_static_gates: every static gate passed"
