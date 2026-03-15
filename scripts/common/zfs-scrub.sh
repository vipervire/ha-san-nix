#!/usr/bin/env bash
set -euo pipefail

POOL="san-pool"
STATE_FILE="/var/lib/ha-san/state/zfs-scrub.last"
MIN_INTERVAL_DAYS=25
SKIP_ON_DEGRADED=1

if ! zpool list -H -o name | grep -qx "$POOL"; then
  echo "Pool $POOL is not imported on this node; skipping scrub"
  exit 0
fi

STATUS="$(zpool status "$POOL" 2>/dev/null || true)"

if echo "$STATUS" | grep -q "scan: scrub in progress"; then
  echo "Scrub already in progress; nothing to do"
  exit 0
fi

if echo "$STATUS" | grep -q "scan: resilver in progress"; then
  echo "Resilver in progress; skipping scrub"
  exit 0
fi

if [[ "$SKIP_ON_DEGRADED" = "1" ]] && echo "$STATUS" | grep -q "state: DEGRADED"; then
  echo "Pool is degraded; skipping scrub"
  exit 0
fi

now="$(date +%s)"
last="0"
if [[ -r "$STATE_FILE" ]]; then
  last="$(tr -d '\r\n' < "$STATE_FILE")"
fi

min_interval="$((MIN_INTERVAL_DAYS * 86400))"
if [[ "$last" =~ ^[0-9]+$ ]] && (( now - last < min_interval )); then
  echo "Last scrub was too recent; skipping"
  exit 0
fi

zpool scrub "$POOL"
echo "$now" > "$STATE_FILE"

echo "Scrub started on $POOL"
