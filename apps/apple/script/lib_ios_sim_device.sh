#!/usr/bin/env bash
# Shared iOS-simulator device resolution for the headless QA scripts.
#
# resolve_ios_sim_udid <device name>
#   Prints the UDID to use. `LORVEX_SIM_UDID` wins when set; otherwise the
#   available device with that name on the NEWEST iOS runtime is chosen, so a
#   stale device from an older runtime (with an older app database) is never
#   picked by accident. Exits non-zero when no such device exists.
resolve_ios_sim_udid() {
  local name="$1"
  if [[ -n "${LORVEX_SIM_UDID:-}" ]]; then
    echo "$LORVEX_SIM_UDID"
    return 0
  fi
  xcrun simctl list devices available -j | python3 -c '
import json, re, sys
name = sys.argv[1]
best = None
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if ".iOS-" not in runtime:
        continue
    version = tuple(int(part) for part in re.findall(r"\d+", runtime.rsplit(".iOS-", 1)[1]))
    for device in devices:
        if device["name"] == name and device.get("isAvailable", True):
            if best is None or version > best[0]:
                best = (version, device["udid"], runtime)
if best is None:
    sys.exit(1)
print(best[1])
print("using simulator %s (%s, iOS %s)" % (name, best[1], ".".join(map(str, best[0]))), file=sys.stderr)
' "$name"
}

# clear_ios_sim_seeded_store <udid> <bundle id>
#   Deletes the app's store from the booted simulator's App Group container,
#   so the next launch with `-lorvexSeedSampleData` seeds today's sample day.
#   The seed only fills a store with no tasks in it, and the container
#   survives both a reinstall and `simctl uninstall`, so without this a run
#   shows whatever an earlier one seeded, however old. Refuses to delete
#   anything outside that simulator's device directory, and warns when the
#   app has no container yet (it was never installed on the device).
clear_ios_sim_seeded_store() {
  local udid="$1" bundle="$2" container
  # simctl returns ENOENT on a freshly created simulator. Let the empty
  # container reach the case below even when the caller enables pipefail.
  local groups
  groups="$(xcrun simctl get_app_container "$udid" "$bundle" groups 2>&1)" || {
    if [[ $? -ne 2 ]]; then echo "$groups" >&2; return 1; fi
    groups=""
  }
  container="$(printf '%s\n' "$groups" | awk '$1 == "group.com.lorvex.apple" { print $2 }')"
  case "$container" in
    */CoreSimulator/Devices/"$udid"/*) rm -rf "${container:?}/Lorvex" ;;
    "") echo "warning: no simulator App Group container; the run may show stale seed data" >&2 ;;
    *) echo "refusing to clear unexpected container path: $container" >&2; return 1 ;;
  esac
}

# require_ios_sim_launch <udid>
#   Fails when the booted simulator starts no app within 90 seconds. A Mac's
#   simulator service can get into a state where every launch waits for good, on
#   every device, until the service or the Mac restarts. A run would then hold the
#   Mac's one heavy place (script/heavy.sh) for nothing. A hosted runner is new
#   and may be slower than that, so it is not asked.
require_ios_sim_launch() {
  [[ "${CI:-}" != true ]] || return 0
  local launch waited=0 status=0
  xcrun simctl launch "$1" com.apple.Preferences >/dev/null 2>&1 &
  launch=$!
  while kill -0 "$launch" 2>/dev/null; do
    if (( (waited += 1) > 90 )); then
      kill "$launch" 2>/dev/null || true
      break
    fi
    sleep 1
  done
  wait "$launch" 2>/dev/null || status=$?
  if (( status != 0 )); then
    echo "the simulator starts no app, not even Settings: restart this Mac, or run on GitHub" >&2
    return 1
  fi
  xcrun simctl terminate "$1" com.apple.Preferences >/dev/null 2>&1 || true
}
