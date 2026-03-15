#!/usr/bin/env bash
set -euo pipefail

TARGET_IQN="iqn.2025-01.lab.home:san-client-target"
PORTAL_IP="10.40.40.10"
DATASET_ROOT="/dev/zvol/san-pool/iscsi/hypervisor"
SAVE_CONFIG="${SAVE_CONFIG:-1}"

declare -a ACLS=(
  "iqn.2025-01.lab.home:proxmox-a"
  "iqn.2025-01.lab.home:proxmox-b"
)

if [[ ! -d "$DATASET_ROOT" ]]; then
  echo "No client-facing zvol directory at $DATASET_ROOT; nothing to sync"
  exit 0
fi

targetcli /iscsi create "$TARGET_IQN" >/dev/null 2>&1 || true
targetcli /iscsi/"$TARGET_IQN"/tpg1/portals delete 0.0.0.0 3260 >/dev/null 2>&1 || true
targetcli /iscsi/"$TARGET_IQN"/tpg1/portals create "$PORTAL_IP" 3260 >/dev/null 2>&1 || true

targetcli /iscsi/"$TARGET_IQN"/tpg1 set attribute authentication=0 >/dev/null 2>&1 || true
targetcli /iscsi/"$TARGET_IQN"/tpg1 set attribute generate_node_acls=0 >/dev/null 2>&1 || true
targetcli /iscsi/"$TARGET_IQN"/tpg1 set attribute demo_mode_write_protect=0 >/dev/null 2>&1 || true

for iqn in "${ACLS[@]}"; do
  targetcli /iscsi/"$TARGET_IQN"/tpg1/acls create "$iqn" >/dev/null 2>&1 || true
done

mapfile -t ZVOLS < <(find "$DATASET_ROOT" -type b | sort)

if [[ "${#ZVOLS[@]}" -eq 0 ]]; then
  echo "No zvol block devices found under $DATASET_ROOT"
  exit 0
fi

lun=0
for zvol in "${ZVOLS[@]}"; do
  rel="${zvol#${DATASET_ROOT}/}"
  if [[ "$rel" == "$zvol" ]]; then
    rel="$(basename "$zvol")"
  fi
  bs_name="hypervisor-$(echo "$rel" | tr '/: .' '----')"
  targetcli /backstores/block create "$bs_name" "$zvol" >/dev/null 2>&1 || true
  targetcli /iscsi/"$TARGET_IQN"/tpg1/luns create /backstores/block/"$bs_name" "lun${lun}" >/dev/null 2>&1 || true
  lun=$((lun + 1))
done

if [[ "$SAVE_CONFIG" = "1" ]]; then
  targetcli saveconfig
fi

echo "Client-facing iSCSI target synchronized."
