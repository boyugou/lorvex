#!/usr/bin/env bash
set -euo pipefail

DOMAIN="${1:-lorvex.app}"
GITHUB_TARGET="${2:-boyugounlp.github.io}"

if ! command -v dig >/dev/null 2>&1; then
  echo "check-domain: dig is required."
  exit 1
fi

EXPECTED_A=(
  "185.199.108.153"
  "185.199.109.153"
  "185.199.110.153"
  "185.199.111.153"
)

failures=0

report_failure() {
  failures=$((failures + 1))
  echo "FAIL: $1"
}

report_ok() {
  echo "OK: $1"
}

normalize_lines() {
  sed '/^[[:space:]]*$/d' | sed 's/\.$//' | tr '[:upper:]' '[:lower:]' | sort -u
}

echo "check-domain: inspecting $DOMAIN"

a_records="$(dig +short A "$DOMAIN" | normalize_lines)"
echo "A records:"
if [ -z "$a_records" ]; then
  echo "(none)"
  report_failure "no apex A records found for $DOMAIN"
else
  echo "$a_records"
fi

for expected_ip in "${EXPECTED_A[@]}"; do
  if echo "$a_records" | rg -q "^${expected_ip}$"; then
    report_ok "apex includes expected GitHub Pages IP $expected_ip"
  else
    report_failure "apex missing expected GitHub Pages IP $expected_ip"
  fi
done

www_record="$(dig +short CNAME "www.$DOMAIN" | normalize_lines)"
echo "www CNAME:"
if [ -z "$www_record" ]; then
  echo "(none)"
  report_failure "no www CNAME found for www.$DOMAIN"
else
  echo "$www_record"
fi

normalized_target="$(printf "%s\n" "$GITHUB_TARGET" | normalize_lines)"
if [ -n "$www_record" ] && echo "$www_record" | rg -q "^${normalized_target}$"; then
  report_ok "www points to expected GitHub Pages target $normalized_target"
else
  report_failure "www does not point to expected target $normalized_target"
fi

ns_records="$(dig +short NS "$DOMAIN" | normalize_lines)"
echo "NS records:"
if [ -z "$ns_records" ]; then
  echo "(none)"
  report_failure "no nameserver records found for $DOMAIN"
else
  echo "$ns_records"
fi

if [ "$failures" -ne 0 ]; then
  echo "check-domain: completed with $failures failure(s)."
  exit 1
fi

echo "check-domain: all checks passed."
