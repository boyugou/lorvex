#!/usr/bin/env bash
# Shared notarytool authentication for the Developer ID distribution scripts.
# A configured profile selects that account. Otherwise use the team API key.

configure_notary_auth() {
  NOTARY_AUTH_ARGS=()
  if [[ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]]; then
    NOTARY_AUTH_ARGS=(--keychain-profile "$NOTARY_KEYCHAIN_PROFILE")
    return 0
  fi

  if [[ -z "${ASC_KEY_PATH:-}" || -z "${ASC_KEY_ID:-}" || -z "${ASC_ISSUER_ID:-}" ]]; then
    echo "Notarization requires NOTARY_KEYCHAIN_PROFILE or all of ASC_KEY_PATH, ASC_KEY_ID, and ASC_ISSUER_ID." >&2
    return 2
  fi
  if [[ ! -f "$ASC_KEY_PATH" || ! -r "$ASC_KEY_PATH" ]]; then
    echo "ASC_KEY_PATH must name a readable App Store Connect API key file." >&2
    return 2
  fi

  local key_directory
  key_directory="$(CDPATH= cd -- "$(dirname "$ASC_KEY_PATH")" && pwd)" || return 2
  NOTARY_AUTH_ARGS=(
    --key "$key_directory/$(basename "$ASC_KEY_PATH")"
    --key-id "$ASC_KEY_ID"
    --issuer "$ASC_ISSUER_ID"
  )
}
