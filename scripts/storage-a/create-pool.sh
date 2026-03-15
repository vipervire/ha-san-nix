#!/usr/bin/env bash
    set -euo pipefail

    POOL="san-pool"
    PEER_IP="10.10.10.2"

    RAW_LOCAL_DISKS=(
      "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_0"
  "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_1"
  "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_2"
  "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_3"
  "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_4"
  "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_5"
  "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_6"
  "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_7"
  "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_8"
  "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_9"
  "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_10"
  "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_11"
    )

    LOCAL_PARTS=(
      "/dev/disk/by-partlabel/data-a-0"
  "/dev/disk/by-partlabel/data-a-1"
  "/dev/disk/by-partlabel/data-a-2"
  "/dev/disk/by-partlabel/data-a-3"
  "/dev/disk/by-partlabel/data-a-4"
  "/dev/disk/by-partlabel/data-a-5"
  "/dev/disk/by-partlabel/data-a-6"
  "/dev/disk/by-partlabel/data-a-7"
  "/dev/disk/by-partlabel/data-a-8"
  "/dev/disk/by-partlabel/data-a-9"
  "/dev/disk/by-partlabel/data-a-10"
  "/dev/disk/by-partlabel/data-a-11"
    )

    echo "=== Verifying raw local disks ==="
    for disk in "${RAW_LOCAL_DISKS[@]}"; do
      if [[ ! -e "$disk" ]]; then
        echo "ERROR: Local disk not found: $disk" >&2
        exit 1
      fi
    done

    echo "=== Attempting auto-discovery of remote iSCSI paths by LUN number ==="
    REMOTE_DISKS=()
    discovery_ok=true

    if ! iscsiadm -m session &>/dev/null; then
      echo "WARNING: No active iSCSI sessions. Cannot auto-discover remote paths." >&2
      discovery_ok=false
    fi

    if [[ "$discovery_ok" == "true" ]]; then
      for i in "${!LOCAL_PARTS[@]}"; do
        lun_entry="$(ls /dev/disk/by-path/ 2>/dev/null | grep "ip-${PEER_IP}:3260" | grep -- "-lun-${i}$" | head -1 || true)"
        if [[ -n "$lun_entry" ]]; then
          REMOTE_DISKS+=("/dev/disk/by-path/${lun_entry}")
          echo "  LUN $i -> /dev/disk/by-path/${lun_entry}"
        else
          echo "  LUN $i -> NOT FOUND" >&2
          REMOTE_DISKS+=("MISSING")
          discovery_ok=false
        fi
      done
    fi

    if [[ "$discovery_ok" != "true" ]]; then
      echo "ERROR: Could not discover all peer LUNs. Check iscsiadm -m session and /dev/disk/by-path." >&2
      exit 1
    fi

    for disk in "${REMOTE_DISKS[@]}"; do
      if [[ ! -e "$disk" ]]; then
        echo "ERROR: Remote disk not found: $disk" >&2
        exit 1
      fi
    done

    echo "=== Labeling local disks with GPT partition labels ==="
    echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_0 as data-a-0"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_0 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-0" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_0
echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_1 as data-a-1"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_1 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-1" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_1
echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_2 as data-a-2"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_2 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-2" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_2
echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_3 as data-a-3"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_3 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-3" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_3
echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_4 as data-a-4"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_4 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-4" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_4
echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_5 as data-a-5"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_5 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-5" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_5
echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_6 as data-a-6"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_6 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-6" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_6
echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_7 as data-a-7"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_7 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-7" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_7
echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_8 as data-a-8"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_8 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-8" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_8
echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_9 as data-a-9"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_9 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-9" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_9
echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_10 as data-a-10"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_10 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-10" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_10
echo "Labeling /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_11 as data-a-11"
sgdisk -Z /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_11 2>/dev/null || true
sgdisk -n1:0:0 -t1:bf01 -c1:"data-a-11" /dev/disk/by-id/ata-PLACEHOLDER_DISK_A_11

    udevadm settle

    for part in "${LOCAL_PARTS[@]}"; do
      if [[ ! -e "$part" ]]; then
        echo "ERROR: Expected local partition label not found after labeling: $part" >&2
        exit 1
      fi
    done

    echo "=== Creating pool $POOL ==="
    MIRROR_ARGS=()
    for i in "${!LOCAL_PARTS[@]}"; do
      MIRROR_ARGS+=(mirror "${LOCAL_PARTS[$i]}" "${REMOTE_DISKS[$i]}")
    done

    zpool create       -o cachefile=none       -o multihost=on       -o ashift=12       -o autotrim=on       -o autoreplace=on       -O acltype=posixacl       -O compression=lz4       -O dnodesize=auto       -O xattr=sa       -O atime=off       "$POOL"       "${MIRROR_ARGS[@]}"

    echo "=== Creating datasets ==="
    zfs create -p -o sharenfs=off -o recordsize=128k san-pool/nfs
zfs create -p -o sharesmb=off -o recordsize=128k -o snapdir=visible san-pool/smb
zfs create -p -o primarycache=metadata san-pool/iscsi
zfs create -p -o primarycache=metadata san-pool/iscsi/hypervisor
zfs create -p -o recordsize=128k san-pool/k3s-pv

    echo
    zpool status "$POOL"
    echo
    zfs list -r "$POOL"
    echo
    echo "Next steps:"
    echo "  1. Verify pool health: zpool status $POOL"
    echo "  2. Export the pool for Pacemaker ownership: zpool export $POOL"
    echo "  3. Run ha-san-configure-resources on the preferred node"
