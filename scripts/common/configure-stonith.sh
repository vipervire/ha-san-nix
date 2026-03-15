#!/usr/bin/env bash
set -euo pipefail

PCS_BIN="${PCS_BIN:-pcs}"
IPMI_PASS_FILE="/var/lib/ha-san/secrets/storage-a-ipmi-password"

if [[ ! -r "$IPMI_PASS_FILE" ]]; then
  echo "Missing IPMI password file: $IPMI_PASS_FILE" >&2
  exit 1
fi

IPMI_PASS="$(tr -d '\r\n' < "$IPMI_PASS_FILE")"

echo "Configuring STONITH resources"

"$PCS_BIN" stonith create fence-storage-a fence_ipmilan \
  ipaddr="10.20.20.101" \
  login="bmcadmin" \
  passwd="$IPMI_PASS" \
  lanplus=1 \
  pcmk_host_list="storage-a" \
  pcmk_reboot_timeout=30 \
  power_timeout=20 \
  op monitor interval=60s 2>/dev/null || \
  echo "  (fence-storage-a may already exist)"

"$PCS_BIN" stonith create fence-storage-b fence_kasa \
  ip="10.20.20.202" \
  pcmk_host_list="storage-b" \
  pcmk_reboot_action="off" \
  pcmk_off_timeout="30s" \
  pcmk_on_timeout="30s" \
  op monitor interval=60s 2>/dev/null || \
  echo "  (fence-storage-b may already exist)"

"$PCS_BIN" stonith create fence-verify-storage-a fence_check \
  fence_method="ipmi" \
  fence_ip="10.20.20.101" \
  fence_user="bmcadmin" \
  fence_pass="$IPMI_PASS" \
  target_mgmt_ip="10.20.20.1" \
  target_storage_ip="10.10.10.1" \
  target_client_ips="10.30.30.1,10.40.40.1" \
  verify_wait="10" \
  pcmk_host_list="storage-a" \
  op monitor interval=0 2>/dev/null || \
  echo "  (fence-verify-storage-a may already exist)"

"$PCS_BIN" stonith create fence-verify-storage-b fence_check \
  fence_method="kasa" \
  fence_ip="10.20.20.202" \
  target_mgmt_ip="10.20.20.2" \
  target_storage_ip="10.10.10.2" \
  target_client_ips="10.30.30.2,10.40.40.2" \
  verify_wait="10" \
  pcmk_host_list="storage-b" \
  op monitor interval=0 2>/dev/null || \
  echo "  (fence-verify-storage-b may already exist)"

"$PCS_BIN" constraint location fence-storage-a avoids quorum=INFINITY 2>/dev/null || true
"$PCS_BIN" constraint location fence-storage-b avoids quorum=INFINITY 2>/dev/null || true
"$PCS_BIN" constraint location fence-verify-storage-a avoids quorum=INFINITY 2>/dev/null || true
"$PCS_BIN" constraint location fence-verify-storage-b avoids quorum=INFINITY 2>/dev/null || true

"$PCS_BIN" stonith level add 1 storage-a fence-storage-a,fence-verify-storage-a \
  2>/dev/null || echo "  (fencing level for storage-a may already exist)"
"$PCS_BIN" stonith level add 1 storage-b fence-storage-b,fence-verify-storage-b \
  2>/dev/null || echo "  (fencing level for storage-b may already exist)"

echo
echo "STONITH configuration complete."
echo "Test carefully with: pcs stonith fence storage-b"
