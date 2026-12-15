#!/bin/bash
# Keep Developer ID installs usable by other accounts on the same Mac.
# Prepare only the disposable staging copy, never an installed application.
set -euo pipefail
case "${1:-}" in
  --prepare|--check) ;;
  *) exit 64 ;;
esac
app="${2:?missing staged app}"
[[ "$app" == /*.app && -d "$app/Contents/MacOS" && ! -L "$app" ]] || exit 64
if [[ "$1" == --prepare ]]; then
  # A cached resource can retain a private mode even under a normal umask.
  # X grants traversal and preserves the executable/data distinction.
  chmod -R a+rX,go-w "$app"
fi
bad="$(find "$app" \( -type d ! -perm -0055 -o -type f ! -perm -0044 \
    -o -type f -perm -0100 ! -perm -0011 \) -print)"
if [[ -n "$bad" ]]; then
  echo "App contains files inaccessible to other local users: ${bad%%$'\n'*}" >&2
  exit 1
fi
