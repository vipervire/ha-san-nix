#!/usr/bin/env bash
set -euo pipefail

PASS_FILE="/var/lib/ha-san/secrets/hacluster-password"
PCS_BIN="${PCS_BIN:-pcs}"

if [[ ! -r "$PASS_FILE" ]]; then
  echo "Missing hacluster password file: $PASS_FILE" >&2
  exit 1
fi

PASS="$(tr -d '\r\n' < "$PASS_FILE")"

echo "Authenticating cluster nodes"
"$PCS_BIN" host auth \
  storage-a addr=10.20.20.1 \
  storage-b addr=10.20.20.2 \
  quorum addr=10.20.20.3 \
  -u hacluster -p "$PASS" || true

if ! "$PCS_BIN" cluster status >/dev/null 2>&1; then
  echo "Creating cluster san-cluster"
  "$PCS_BIN" cluster setup san-cluster \
    storage-a addr=10.20.20.1 \
    storage-b addr=10.20.20.2 \
    quorum addr=10.20.20.3
else
  echo "Cluster already exists; skipping setup"
fi

"$PCS_BIN" cluster start --all || true
"$PCS_BIN" cluster enable --all || true
"$PCS_BIN" property set stonith-enabled=true || true
"$PCS_BIN" property set no-quorum-policy=stop || true
"$PCS_BIN" resource defaults update resource-stickiness=200 || true

echo
echo "Cluster bootstrap complete."
echo "Next:"
echo "  1. ha-san-configure-stonith"
echo "  2. ha-san-create-pool   (preferred node only, then zpool export san-pool)"
echo "  3. ha-san-configure-resources"
