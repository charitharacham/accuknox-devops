#!/usr/bin/env bash
# =============================================================================
# Validation suite for Wisecow & Linux automation scripts
# =============================================================================
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

PASS=0
FAIL=0

assert_eq() {
  local label="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    echo "[PASS] ${label} (expected=${expected}, actual=${actual})"
    ((PASS++))
  else
    echo "[FAIL] ${label} (expected=${expected}, actual=${actual})"
    ((FAIL++))
  fi
}

echo "=== 1. Bash Syntax Checks (bash -n) ==="
for s in "$REPO_DIR/wisecow.sh" "$REPO_DIR/scripts/system_health.sh" "$REPO_DIR/scripts/app_health_check.sh"; do
  if bash -n "$s"; then
    echo "[PASS] syntax: $(basename "$s")"
    ((PASS++))
  else
    echo "[FAIL] syntax: $(basename "$s")"
    ((FAIL++))
  fi
done

echo ""
echo "=== 2. system_health.sh (Normal 80% thresholds) ==="
"$REPO_DIR/scripts/system_health.sh" -c 80 -m 80 -d 80 -n 5 -l "$TMP_DIR/sys_ok.log"
RC=$?
echo "Exit code: ${RC}"
test -s "$TMP_DIR/sys_ok.log" && echo "[PASS] log file created and non-empty" && ((PASS++)) || { echo "[FAIL] log file empty"; ((FAIL++)); }

echo ""
echo "=== 3. system_health.sh (Forced 1% threshold -> ALERT exit code 1) ==="
"$REPO_DIR/scripts/system_health.sh" -c 1 -m 1 -d 1 -n 3 -l "$TMP_DIR/sys_alert.log" >"$TMP_DIR/sys_alert.out" 2>&1
RC=$?
head -n 8 "$TMP_DIR/sys_alert.out"
assert_eq "system_health alert exit code" "1" "$RC"

echo ""
echo "=== 4. system_health.sh (Invalid threshold -> exit code 2) ==="
"$REPO_DIR/scripts/system_health.sh" -c 150 >/dev/null 2>&1
assert_eq "system_health invalid arg exit code" "2" "$?"

echo ""
echo "=== 5. app_health_check.sh (DNS failure -> exit code 1) ==="
"$REPO_DIR/scripts/app_health_check.sh" -u http://does-not-exist.invalid -t 3 -l "$TMP_DIR/app_dns.log"
assert_eq "app_health DNS failure exit code" "1" "$?"

echo ""
echo "=== 6. app_health_check.sh (Connection refused -> exit code 1) ==="
"$REPO_DIR/scripts/app_health_check.sh" -u http://127.0.0.1:49999 -t 3 -l "$TMP_DIR/app_ref.log"
assert_eq "app_health connection refused exit code" "1" "$?"

echo ""
echo "=== 7. app_health_check.sh (Invalid URL -> exit code 2) ==="
"$REPO_DIR/scripts/app_health_check.sh" -u "ftp://example.com" >/dev/null 2>&1
assert_eq "app_health invalid URL exit code" "2" "$?"

echo ""
echo "=== 8. app_health_check.sh (Repeated check count=2, interval=1) ==="
"$REPO_DIR/scripts/app_health_check.sh" -u http://127.0.0.1:49999 -t 2 -n 2 -i 1 -l "$TMP_DIR/app_rep.log"
assert_eq "app_health repeated failure exit code" "1" "$?"

echo ""
echo "=== 9. Optional live HTTP 200 check ==="
if [[ -n "${LIVE_TEST_URL:-}" ]]; then
  "$REPO_DIR/scripts/app_health_check.sh" -u "$LIVE_TEST_URL" -k -t 5 -n 2 -i 1 -l "$TMP_DIR/app_live.log"
  assert_eq "app_health live URL exit code" "0" "$?"
else
  echo "[SKIP] Set LIVE_TEST_URL to test a live HTTP/HTTPS endpoint."
fi

echo ""
echo "=== Summary: PASS=${PASS} FAIL=${FAIL} ==="
(( FAIL == 0 ))
