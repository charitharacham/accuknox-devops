#!/usr/bin/env bash
# =============================================================================
# Script Name : system_health.sh
# Description : Monitors Linux system health — CPU, memory, disk usage, and
#               running processes. Emits console alerts and appends structured
#               logs when any configurable threshold is exceeded.
# Author      : AccuKnox DevOps Engineer Trainee Assessment
# Exit Codes  : 0 = All metrics healthy (below thresholds)
#               1 = One or more thresholds breached (ALERT)
#               2 = Usage / runtime erro
# =============================================================================

set -uo pipefail

# Default configurable thresholds (can be overridden via flags or env vars)
CPU_THRESHOLD="${CPU_THRESHOLD:-80}"
MEM_THRESHOLD="${MEM_THRESHOLD:-80}"
DISK_THRESHOLD="${DISK_THRESHOLD:-80}"
TOP_N="${TOP_N:-5}"
LOG_FILE="${LOG_FILE:-./system_health.log}"

# ANSI colors (disabled automatically when output is not a TTY)
if [[ -t 1 ]]; then
  RED='\033[0;31m'
  GREEN='\033[0;32m'
  YELLOW='\033[1;33m'
  BLUE='\033[0;34m'
  NC='\033[0m'
else
  RED=''
  GREEN=''
  YELLOW=''
  BLUE=''
  NC=''
fi

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Monitor CPU, memory, disk usage, and top resource-consuming processes.

Options:
  -c, --cpu <1-100>     CPU utilization alert threshold % (default: ${CPU_THRESHOLD})
  -m, --mem <1-100>     Memory utilization alert threshold % (default: ${MEM_THRESHOLD})
  -d, --disk <1-100>    Disk utilization alert threshold % (default: ${DISK_THRESHOLD})
  -n, --top <count>     Number of top processes to display (default: ${TOP_N})
  -l, --log <path>      Log file path (default: ${LOG_FILE})
  -h, --help            Show this help message and exit

Environment variables:
  CPU_THRESHOLD, MEM_THRESHOLD, DISK_THRESHOLD, TOP_N, LOG_FILE

Exit codes:
  0  All checked metrics are within thresholds
  1  One or more thresholds exceeded (ALERT)
  2  Invalid arguments or runtime erro
EOF
}

is_valid_percent() {
  [[ "$1" =~ ^[0-9]+$ ]] && (( "$1" >= 1 && "$1" <= 100 ))
}

is_positive_int() {
  [[ "$1" =~ ^[0-9]+$ ]] && (( "$1" >= 1 ))
}

log_msg() {
  local level="$1"
  local message="$2"
  local ts
  ts="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  local entry="[${ts}] [${level}] ${message}"

  # Append safely to log file (create parent directory if missing)
  local log_dir
  log_dir="$(dirname "$LOG_FILE")"
  if [[ -n "$log_dir" && ! -d "$log_dir" ]]; then
    mkdir -p "$log_dir" 2>/dev/null || {
      printf '%s\n' "[${ts}] [ERROR] Cannot create log directory: ${log_dir}" >&2
      return 1
    }
  fi

  if ! printf '%s\n' "$entry" >> "$LOG_FILE" 2>/dev/null; then
    printf '%s\n' "[${ts}] [ERROR] Cannot write to log file: ${LOG_FILE}" >&2
  fi

  case "$level" in
    ALERT) printf '%b%s%b\n' "$RED" "$entry" "$NC" ;;
    WARN)  printf '%b%s%b\n' "$YELLOW" "$entry" "$NC" ;;
    OK)    printf '%b%s%b\n' "$GREEN" "$entry" "$NC" ;;
    *)     printf '%b%s%b\n' "$BLUE" "$entry" "$NC" ;;
  esac
}

# Read aggregate CPU counters from /proc/stat over a 1-second sample window
get_cpu_usage() {
  if [[ ! -r /proc/stat ]]; then
    echo "ERR"
    return 1
  fi

  local _cpu user1 nice1 sys1 idle1 iowait1 irq1 softirq1 steal1
  local user2 nice2 sys2 idle2 iowait2 irq2 softirq2 steal2

  read -r _cpu user1 nice1 sys1 idle1 iowait1 irq1 softirq1 steal1 _ < /proc/stat
  sleep 1
  read -r _cpu user2 nice2 sys2 idle2 iowait2 irq2 softirq2 steal2 _ < /proc/stat

  local idle_all1=$((idle1 + iowait1))
  local idle_all2=$((idle2 + iowait2))
  local total1=$((user1 + nice1 + sys1 + idle1 + iowait1 + irq1 + softirq1 + steal1))
  local total2=$((user2 + nice2 + sys2 + idle2 + iowait2 + irq2 + softirq2 + steal2))

  local total_delta=$((total2 - total1))
  local idle_delta=$((idle_all2 - idle_all1))

  if (( total_delta <= 0 )); then
    echo "ERR"
    return 1
  fi

  awk -v t="$total_delta" -v i="$idle_delta" 'BEGIN { printf "%.1f", ((t - i) / t) * 100 }'
}

# Compute memory utilization % using /proc/meminfo MemAvailable (accurate on Linux)
get_mem_usage() {
  if [[ ! -r /proc/meminfo ]]; then
    echo "ERR"
    return 1
  fi

  local total_kb avail_kb
  total_kb="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"
  avail_kb="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"

  if [[ -z "$total_kb" || -z "$avail_kb" || "$total_kb" -le 0 ]]; then
    echo "ERR"
    return 1
  fi

  awk -v total="$total_kb" -v avail="$avail_kb" \
    'BEGIN { printf "%.1f", ((total - avail) / total) * 100 }'
}

# Check if floating-point usage > integer threshold
exceeds_threshold() {
  awk -v val="$1" -v thr="$2" 'BEGIN { exit !(val > thr) }'
}

# Parse command-line arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    -c|--cpu)
      [[ $# -ge 2 ]] || { echo "Error: missing value for $1" >&2; exit 2; }
      CPU_THRESHOLD="$2"; shift 2 ;;
    -m|--mem)
      [[ $# -ge 2 ]] || { echo "Error: missing value for $1" >&2; exit 2; }
      MEM_THRESHOLD="$2"; shift 2 ;;
    -d|--disk)
      [[ $# -ge 2 ]] || { echo "Error: missing value for $1" >&2; exit 2; }
      DISK_THRESHOLD="$2"; shift 2 ;;
    -n|--top)
      [[ $# -ge 2 ]] || { echo "Error: missing value for $1" >&2; exit 2; }
      TOP_N="$2"; shift 2 ;;
    -l|--log)
      [[ $# -ge 2 ]] || { echo "Error: missing value for $1" >&2; exit 2; }
      LOG_FILE="$2"; shift 2 ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      echo "Error: unknown option '$1'" >&2
      usage >&2
      exit 2 ;;
  esac
done

# Validate inputs
is_valid_percent "$CPU_THRESHOLD"  || { echo "Error: CPU threshold must be 1-100" >&2; exit 2; }
is_valid_percent "$MEM_THRESHOLD"  || { echo "Error: Memory threshold must be 1-100" >&2; exit 2; }
is_valid_percent "$DISK_THRESHOLD" || { echo "Error: Disk threshold must be 1-100" >&2; exit 2; }
is_positive_int "$TOP_N"           || { echo "Error: --top must be a positive integer" >&2; exit 2; }

# Verify required commands exist
for cmd in awk df ps date; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: required command '$cmd' not found." >&2
    exit 2
  fi
done

ALERT_COUNT=0
ERROR_COUNT=0

log_msg "INFO" "=== System Health Check started (host=$(hostname 2>/dev/null || echo unknown), thresholds: CPU>${CPU_THRESHOLD}%, MEM>${MEM_THRESHOLD}%, DISK>${DISK_THRESHOLD}%) ==="

# 1. CPU Utilization
CPU_PCT="$(get_cpu_usage || true)"
if [[ "$CPU_PCT" == "ERR" || -z "$CPU_PCT" ]]; then
  log_msg "WARN" "Unable to read CPU utilization from /proc/stat"
  ((ERROR_COUNT++))
elif exceeds_threshold "$CPU_PCT" "$CPU_THRESHOLD"; then
  log_msg "ALERT" "CPU utilization is ${CPU_PCT}% (exceeds threshold of ${CPU_THRESHOLD}%)"
  ((ALERT_COUNT++))
else
  log_msg "OK" "CPU utilization is ${CPU_PCT}% (threshold: ${CPU_THRESHOLD}%)"
fi

# 2. Memory Utilization
MEM_PCT="$(get_mem_usage || true)"
if [[ "$MEM_PCT" == "ERR" || -z "$MEM_PCT" ]]; then
  log_msg "WARN" "Unable to read memory utilization from /proc/meminfo"
  ((ERROR_COUNT++))
else
  MEM_DETAIL="$(awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2} END {printf "%.0f/%.0f MiB used", (t-a)/1024, t/1024}' /proc/meminfo)"
  if exceeds_threshold "$MEM_PCT" "$MEM_THRESHOLD"; then
    log_msg "ALERT" "Memory utilization is ${MEM_PCT}% (${MEM_DETAIL}, exceeds threshold of ${MEM_THRESHOLD}%)"
    ((ALERT_COUNT++))
  else
    log_msg "OK" "Memory utilization is ${MEM_PCT}% (${MEM_DETAIL}, threshold: ${MEM_THRESHOLD}%)"
  fi
fi

# 3. Disk Utilization (check all real local filesystems, skip pseudo/container overlays)
DISK_CHECKED=0
while read -r fs size used _avail usepct mount; do
  # Strip trailing '%' from Use%
  pct_num="${usepct%\%}"
  [[ "$pct_num" =~ ^[0-9]+$ ]] || continue
  ((DISK_CHECKED++))
  if (( pct_num > DISK_THRESHOLD )); then
    log_msg "ALERT" "Disk usage on ${mount} (${fs}) is ${pct_num}% (${used}/${size}, exceeds threshold of ${DISK_THRESHOLD}%)"
    ((ALERT_COUNT++))
  else
    log_msg "OK" "Disk usage on ${mount} (${fs}) is ${pct_num}% (${used}/${size}, threshold: ${DISK_THRESHOLD}%)"
  fi
done < <(df -Phl -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs -x erofs -x iso9660 -x 9p 2>/dev/null | awk 'NR>1 && $6 !~ "^/mnt/" && $6 !~ "^/usr/lib/wsl" && $6 !~ "^/usr/src/linux-headers"')

if (( DISK_CHECKED == 0 )); then
  # Fallback for minimal containers/environments where filesystem filters exclude everything
  while read -r fs size used _avail usepct mount; do
    pct_num="${usepct%\%}"
    [[ "$pct_num" =~ ^[0-9]+$ ]] || continue
    ((DISK_CHECKED++))
    if (( pct_num > DISK_THRESHOLD )); then
      log_msg "ALERT" "Disk usage on ${mount} (${fs}) is ${pct_num}% (${used}/${size}, exceeds threshold of ${DISK_THRESHOLD}%)"
      ((ALERT_COUNT++))
    else
      log_msg "OK" "Disk usage on ${mount} (${fs}) is ${pct_num}% (${used}/${size}, threshold: ${DISK_THRESHOLD}%)"
    fi
  done < <(df -Ph / 2>/dev/null | awk 'NR>1')
fi

# 4. Running Processes & Top Resource Consumers
PROC_COUNT="$(ps -e --no-headers 2>/dev/null | wc -l | tr -d ' ')"
log_msg "INFO" "Total running processes: ${PROC_COUNT}"

log_msg "INFO" "Top ${TOP_N} CPU-consuming processes:"
ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu 2>/dev/null | head -n "$((TOP_N + 1))" | while IFS= read -r line; do
  printf '  %s\n' "$line"
  printf '  %s\n' "$line" >> "$LOG_FILE" 2>/dev/null || true
done

log_msg "INFO" "Top ${TOP_N} Memory-consuming processes:"
ps -eo pid,user,%mem,%cpu,comm --sort=-%mem 2>/dev/null | head -n "$((TOP_N + 1))" | while IFS= read -r line; do
  printf '  %s\n' "$line"
  printf '  %s\n' "$line" >> "$LOG_FILE" 2>/dev/null || true
done

# Summary and meaningful exit code
if (( ALERT_COUNT > 0 )); then
  log_msg "ALERT" "=== System Health Check finished with ${ALERT_COUNT} alert(s) (log: ${LOG_FILE}) ==="
  exit 1
elif (( ERROR_COUNT > 0 )); then
  log_msg "WARN" "=== System Health Check finished with ${ERROR_COUNT} measurement error(s) (log: ${LOG_FILE}) ==="
  exit 2
else
  log_msg "OK" "=== System Health Check passed — all metrics healthy (log: ${LOG_FILE}) ==="
  exit 0
fi
