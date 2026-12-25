#!/usr/bin/env bash
# =============================================================================
# Script Name : app_health_check.sh
# Description : Checks whether an HTTP/HTTPS application is UP or DOWN using
#               configurable timeouts, retry/repeat intervals, status code
#               validation, and structured logging (timestamp, URL, HTTP status,
#               response time, and application status).
# Author      : AccuKnox DevOps Engineer Trainee Assessment
# Exit Codes  : 0 = All health checks returned UP
#               1 = One or more health checks returned DOWN
#               2 = Usage / dependency error
# =============================================================================

set -uo pipefail

URL="${APP_URL:-}"
TIMEOUT="${TIMEOUT:-5}"
INTERVAL="${INTERVAL:-5}"
COUNT="${COUNT:-1}"            # 0 means run continuously until interrupted
EXPECTED_MIN=200
EXPECTED_MAX=399
INSECURE="false"
LOG_FILE="${LOG_FILE:-./app_health_check.log}"

# ANSI colors (disabled automatically when stdout is not a TTY)
if [[ -t 1 ]]; then
  RED='\033[0;31m'
  GREEN='\033[0;32m'
  YELLOW='\033[1;33m'
  NC='\033[0m'
else
  RED=''
  GREEN=''
  YELLOW=''
  NC=''
fi

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS] [URL]

Check HTTP/HTTPS application availability and log status, latency, and errors.

Options:
  -u, --url <url>        Target HTTP/HTTPS URL (or pass as positional argument)
  -t, --timeout <sec>    Connection & request timeout in seconds (default: ${TIMEOUT})
  -n, --count <num>      Number of checks to perform; 0 = infinite (default: ${COUNT})
  -i, --interval <sec>   Seconds between repeated checks (default: ${INTERVAL})
  -e, --expect <range>   Healthy HTTP status range, e.g. 200-399 or 200 (default: 200-399)
  -k, --insecure         Allow self-signed TLS certificates (for local testing)
  -l, --log <path>       Log file path (default: ${LOG_FILE})
  -h, --help             Show this help message and exit

Exit codes:
  0  All health checks reported UP
  1  One or more health checks reported DOWN
  2  Invalid arguments or missing required tool (curl)

Examples:
  $(basename "$0") http://localhost:4499
  $(basename "$0") -u https://wisecow.local -k -n 3 -i 2
  $(basename "$0") -u http://example.com -t 3 -e 200 -l /tmp/health.log
EOF
}

is_positive_int() {
  [[ "$1" =~ ^[0-9]+$ ]] && (( "$1" >= 1 ))
}

is_non_negative_int() {
  [[ "$1" =~ ^[0-9]+$ ]]
}

# Map curl exit codes to readable failure descriptions
describe_curl_error() {
  local rc="$1"
  case "$rc" in
    6)  echo "DNS resolution failed" ;;
    7)  echo "Connection refused / unreachable" ;;
    28) echo "Connection or request timed out (${TIMEOUT}s)" ;;
    35) echo "TLS/SSL handshake failed" ;;
    52) echo "Empty reply from server" ;;
    56) echo "Failure receiving network data" ;;
    60) echo "TLS certificate verification failed (use -k for self-signed certs)" ;;
    *)  echo "curl failed with exit code ${rc}" ;;
  esac
}

append_log() {
  local entry="$1"
  local log_dir
  log_dir="$(dirname "$LOG_FILE")"
  if [[ -n "$log_dir" && ! -d "$log_dir" ]]; then
    mkdir -p "$log_dir" 2>/dev/null || {
      echo "Error: cannot create log directory '${log_dir}'" >&2
      return 1
    }
  fi
  if ! printf '%s\n' "$entry" >> "$LOG_FILE" 2>/dev/null; then
    echo "Warning: unable to write to log file '${LOG_FILE}'" >&2
  fi
}

# Perform a single HTTP/HTTPS health check
run_single_check() {
  local ts
  ts="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

  local curl_args=(
    -sS
    -o /dev/null
    --connect-timeout "$TIMEOUT"
    --max-time "$TIMEOUT"
    -w '%{http_code}|%{time_total}'
  )
  if [[ "$INSECURE" == "true" ]]; then
    curl_args+=(-k)
  fi

  local output=""
  local curl_rc=0
  output="$(curl "${curl_args[@]}" "$URL" 2>/dev/null)" || curl_rc=$?

  local http_code="000"
  local resp_time="0.000"
  if [[ "$output" == *"|"* ]]; then
    http_code="${output%%|*}"
    resp_time="${output##*|}"
  fi

  local app_status="DOWN"
  local detail=""
  local color="$RED"

  if (( curl_rc != 0 )); then
    app_status="DOWN"
    detail="$(describe_curl_error "$curl_rc")"
    color="$RED"
  elif [[ "$http_code" =~ ^[0-9]{3}$ ]] && (( 10#$http_code >= EXPECTED_MIN && 10#$http_code <= EXPECTED_MAX )); then
    app_status="UP"
    detail="HTTP status in expected range (${EXPECTED_MIN}-${EXPECTED_MAX})"
    color="$GREEN"
  else
    app_status="DOWN"
    detail="Unexpected HTTP status (expected ${EXPECTED_MIN}-${EXPECTED_MAX})"
    color="$YELLOW"
  fi

  local line
  line="$(printf '%s | URL=%s | HTTP_STATUS=%s | RESPONSE_TIME=%ss | STATUS=%s | DETAIL=%s' \
    "$ts" "$URL" "$http_code" "$resp_time" "$app_status" "$detail")"

  append_log "$line"
  printf '%b%s%b\n' "$color" "$line" "$NC"

  [[ "$app_status" == "UP" ]]
}

# Parse arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    -u|--url)
      [[ $# -ge 2 ]] || { echo "Error: missing value for $1" >&2; exit 2; }
      URL="$2"; shift 2 ;;
    -t|--timeout)
      [[ $# -ge 2 ]] || { echo "Error: missing value for $1" >&2; exit 2; }
      TIMEOUT="$2"; shift 2 ;;
    -n|--count)
      [[ $# -ge 2 ]] || { echo "Error: missing value for $1" >&2; exit 2; }
      COUNT="$2"; shift 2 ;;
    -i|--interval)
      [[ $# -ge 2 ]] || { echo "Error: missing value for $1" >&2; exit 2; }
      INTERVAL="$2"; shift 2 ;;
    -e|--expect)
      [[ $# -ge 2 ]] || { echo "Error: missing value for $1" >&2; exit 2; }
      if [[ "$2" =~ ^([0-9]{3})-([0-9]{3})$ ]]; then
        EXPECTED_MIN="${BASH_REMATCH[1]}"
        EXPECTED_MAX="${BASH_REMATCH[2]}"
      elif [[ "$2" =~ ^([0-9]{3})$ ]]; then
        EXPECTED_MIN="${BASH_REMATCH[1]}"
        EXPECTED_MAX="${BASH_REMATCH[1]}"
      else
        echo "Error: invalid status range '$2' (use e.g. 200 or 200-399)" >&2
        exit 2
      fi
      shift 2 ;;
    -k|--insecure)
      INSECURE="true"; shift ;;
    -l|--log)
      [[ $# -ge 2 ]] || { echo "Error: missing value for $1" >&2; exit 2; }
      LOG_FILE="$2"; shift 2 ;;
    -h|--help)
      usage; exit 0 ;;
    --)
      shift; break ;;
    -*)
      echo "Error: unknown option '$1'" >&2
      usage >&2
      exit 2 ;;
    *)
      if [[ -z "$URL" ]]; then
        URL="$1"; shift
      else
        echo "Error: unexpected positional argument '$1'" >&2
        usage >&2
        exit 2
      fi ;;
  esac
done

# Validate inputs and dependencies
if ! command -v curl >/dev/null 2>&1; then
  echo "Error: 'curl' is required but not installed." >&2
  exit 2
fi

if [[ -z "$URL" ]]; then
  echo "Error: target URL is required." >&2
  usage >&2
  exit 2
fi

if [[ ! "$URL" =~ ^https?:// ]]; then
  echo "Error: URL must start with http:// or https:// (got '${URL}')" >&2
  exit 2
fi

is_positive_int "$TIMEOUT"      || { echo "Error: timeout must be a positive integer" >&2; exit 2; }
is_non_negative_int "$COUNT"    || { echo "Error: count must be >= 0" >&2; exit 2; }
is_non_negative_int "$INTERVAL" || { echo "Error: interval must be >= 0" >&2; exit 2; }

trap 'echo ""; echo "Interrupted by user."; exit 130' INT TERM

CHECK_NUM=0
UP_COUNT=0
DOWN_COUNT=0

while true; do
  ((CHECK_NUM++))
  if run_single_check; then
    ((UP_COUNT++))
  else
    ((DOWN_COUNT++))
  fi

  if (( COUNT > 0 && CHECK_NUM >= COUNT )); then
    break
  fi
  sleep "$INTERVAL"
done

# Print brief summary for multi-check runs
if (( CHECK_NUM > 1 )); then
  SUMMARY="Summary: total=${CHECK_NUM} UP=${UP_COUNT} DOWN=${DOWN_COUNT} (log: ${LOG_FILE})"
  append_log "$SUMMARY"
  echo "$SUMMARY"
fi

if (( DOWN_COUNT > 0 )); then
  exit 1
fi
exit 0
