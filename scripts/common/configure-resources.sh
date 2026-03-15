#!/usr/bin/env bash
set -euo pipefail

PCS_BIN="${PCS_BIN:-pcs}"

echo "Configuring Pacemaker resources"

"$PCS_BIN" resource create zfs-pool ocf:heartbeat:ZFS \
  pool="san-pool" \
  op start timeout=150s \
  op stop timeout=90s \
  op monitor interval=30s timeout=30s \
  2>/dev/null || \
  "$PCS_BIN" resource update zfs-pool pool="san-pool"

"$PCS_BIN" resource create vip-enduser ocf:heartbeat:IPaddr2 \
  ip="10.30.30.10" cidr_netmask=24 nic="enduser-vlan" \
  op monitor interval=10s \
  2>/dev/null || \
  "$PCS_BIN" resource update vip-enduser ip="10.30.30.10" cidr_netmask=24 nic="enduser-vlan"

"$PCS_BIN" resource create vip-hypervisor ocf:heartbeat:IPaddr2 \
  ip="10.40.40.10" cidr_netmask=24 nic="hypervisor-vlan" \
  op monitor interval=10s \
  2>/dev/null || \
  "$PCS_BIN" resource update vip-hypervisor ip="10.40.40.10" cidr_netmask=24 nic="hypervisor-vlan"

"$PCS_BIN" resource create vip-cockpit ocf:heartbeat:IPaddr2 \
  ip="10.20.20.10" cidr_netmask=24 nic="eno1" \
  op monitor interval=10s \
  2>/dev/null || \
  "$PCS_BIN" resource update vip-cockpit ip="10.20.20.10" cidr_netmask=24 nic="eno1"

"$PCS_BIN" resource create nfs-server systemd:nfs-server \
  op start timeout=30s op stop timeout=30s \
  op monitor interval=30s \
  2>/dev/null || echo "  (nfs-server already exists)"

"$PCS_BIN" resource create smb-server systemd:samba-smbd \
  op start timeout=30s op stop timeout=30s \
  op monitor interval=30s \
  2>/dev/null || echo "  (smb-server already exists)"

"$PCS_BIN" resource create cockpit-service systemd:cockpit.socket \
  op start timeout=30s op stop timeout=30s \
  op monitor interval=30s \
  2>/dev/null || echo "  (cockpit-service already exists)"

"$PCS_BIN" resource create sync-iscsi-luns systemd:ha-san-sync-iscsi-luns \
  op start timeout=60s op stop timeout=30s \
  op monitor interval=0 \
  2>/dev/null || echo "  (sync-iscsi-luns already exists)"

for spec in \
  "enduser nfs 10.30.30.10 2049" \
  "enduser smb 10.30.30.10 445" \
  "hypervisor iscsi 10.40.40.10 3260"
do
  read -r vlan svc ip port <<<"$spec"
  "$PCS_BIN" resource create "portblock-${vlan}-${svc}" ocf:heartbeat:portblock \
    ip="$ip" portno="$port" protocol=tcp action=block \
    op start timeout=20s op stop timeout=20s op monitor interval=0 \
    2>/dev/null || echo "  (portblock-${vlan}-${svc} already exists)"
  "$PCS_BIN" resource create "portunblock-${vlan}-${svc}" ocf:heartbeat:portblock \
    ip="$ip" portno="$port" protocol=tcp action=unblock \
    tickle_dir=/run/portblock reset_local_on_unblock_stop=true \
    op start timeout=20s op stop timeout=20s op monitor interval=0 \
    2>/dev/null || echo "  (portunblock-${vlan}-${svc} already exists)"
done

"$PCS_BIN" resource group add san-services \
  portblock-enduser-nfs \
  portblock-enduser-smb \
  portblock-hypervisor-iscsi \
  vip-enduser \
  vip-hypervisor \
  sync-iscsi-luns \
  nfs-server \
  smb-server \
  portunblock-enduser-nfs \
  portunblock-enduser-smb \
  portunblock-hypervisor-iscsi \
  2>/dev/null || echo "  (san-services group already exists)"

"$PCS_BIN" resource group add cockpit-group vip-cockpit cockpit-service \
  2>/dev/null || echo "  (cockpit-group already exists)"

"$PCS_BIN" constraint order zfs-pool then san-services \
  2>/dev/null || echo "  (order zfs-pool->san-services already exists)"
"$PCS_BIN" constraint order zfs-pool then cockpit-group \
  2>/dev/null || echo "  (order zfs-pool->cockpit-group already exists)"

"$PCS_BIN" constraint colocation add san-services with zfs-pool INFINITY \
  2>/dev/null || echo "  (colocation san-services already exists)"
"$PCS_BIN" constraint colocation add cockpit-group with zfs-pool INFINITY \
  2>/dev/null || echo "  (colocation cockpit-group already exists)"

"$PCS_BIN" constraint location zfs-pool rule score=-INFINITY \#uname eq quorum \
  2>/dev/null || true

"$PCS_BIN" constraint location zfs-pool prefers storage-a=100 \
  2>/dev/null || echo "  (preference for storage-a may already exist)"

echo
echo "Pacemaker resources configured."
"$PCS_BIN" status || true
