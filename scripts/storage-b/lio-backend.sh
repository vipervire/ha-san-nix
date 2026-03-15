#!/usr/bin/env bash
  set -euo pipefail

  TARGET_IQN="iqn.2025-01.lab.home:storage-b"
  STORAGE_IP="10.10.10.2"
  PEER_INITIATOR="iqn.2025-01.lab.home:initiator-a"
  CHAP_USER="iscsi-repl-user"
  MUTUAL_USER="iscsi-target-user"
  CHAP_FILE="/var/lib/ha-san/secrets/backend-chap-password"
  MUTUAL_FILE="/var/lib/ha-san/secrets/backend-mutual-chap-password"

  BLOCKS=(
    "data-b-0:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_0"
"data-b-1:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_1"
"data-b-2:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_2"
"data-b-3:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_3"
"data-b-4:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_4"
"data-b-5:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_5"
"data-b-6:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_6"
"data-b-7:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_7"
"data-b-8:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_8"
"data-b-9:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_9"
"data-b-10:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_10"
"data-b-11:/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_11"
  )

  for spec in "${BLOCKS[@]}"; do
    label="${spec%%:*}"
    device="${spec#*:}"
    if [[ ! -e "$device" ]]; then
      echo "Missing backend device $device" >&2
      exit 1
    fi
    targetcli /backstores/block create "$label" "$device" >/dev/null 2>&1 || true
  done

  targetcli /iscsi create "$TARGET_IQN" >/dev/null 2>&1 || true
  targetcli /iscsi/"$TARGET_IQN"/tpg1/portals delete 0.0.0.0 3260 >/dev/null 2>&1 || true
  targetcli /iscsi/"$TARGET_IQN"/tpg1/portals create "$STORAGE_IP" 3260 >/dev/null 2>&1 || true

  lun=0
  for spec in "${BLOCKS[@]}"; do
    label="${spec%%:*}"
    targetcli /iscsi/"$TARGET_IQN"/tpg1/luns create /backstores/block/"$label" "lun${lun}" >/dev/null 2>&1 || true
    lun=$((lun + 1))
  done

  if [[ -r "$CHAP_FILE" && -r "$MUTUAL_FILE" ]]; then
    CHAP_PASS="$(tr -d '\r\n' < "$CHAP_FILE")"
    MUTUAL_PASS="$(tr -d '\r\n' < "$MUTUAL_FILE")"
    targetcli /iscsi/"$TARGET_IQN"/tpg1 set attribute authentication=1 >/dev/null 2>&1 || true
    targetcli /iscsi/"$TARGET_IQN"/tpg1 set attribute generate_node_acls=0 >/dev/null 2>&1 || true
    targetcli /iscsi/"$TARGET_IQN"/tpg1 set attribute demo_mode_write_protect=0 >/dev/null 2>&1 || true
    targetcli /iscsi/"$TARGET_IQN"/tpg1/acls create "$PEER_INITIATOR" >/dev/null 2>&1 || true
    targetcli /iscsi/"$TARGET_IQN"/tpg1/acls/"$PEER_INITIATOR" set auth userid="$CHAP_USER" password="$CHAP_PASS" >/dev/null 2>&1 || true
    targetcli /iscsi/"$TARGET_IQN"/tpg1/acls/"$PEER_INITIATOR" set auth mutual_userid="$MUTUAL_USER" mutual_password="$MUTUAL_PASS" >/dev/null 2>&1 || true
  else
    targetcli /iscsi/"$TARGET_IQN"/tpg1 set attribute authentication=0 >/dev/null 2>&1 || true
    targetcli /iscsi/"$TARGET_IQN"/tpg1 set attribute generate_node_acls=1 >/dev/null 2>&1 || true
    targetcli /iscsi/"$TARGET_IQN"/tpg1 set attribute demo_mode_write_protect=0 >/dev/null 2>&1 || true
  fi

  targetcli saveconfig
  echo "Backend LIO target configured for $TARGET_IQN"
