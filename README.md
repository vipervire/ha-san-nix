# HA SAN on NixOS

This flake is a NixOS conversion of the uploaded Ansible repository for a highly available ZFS-over-iSCSI SAN with Corosync/Pacemaker, NFS, SMB, Cockpit, and STONITH.

It keeps the original architecture but moves the long-lived operating system, networking, service, and cluster-node state into declarative NixOS modules.

## What is included

- A flake with three host configurations:
  - `storage-a`
  - `storage-b`
  - `quorum`
- A shared NixOS module at `modules/ha-san.nix`
- A topology model at `topology.nix`
- Host hardware stubs under `hardware/`
- Bootstrap and operational helper scripts under `scripts/`

## What became declarative

- Node identity, hostnames, host IDs, and cluster topology
- Management, storage, and client VLAN addressing
- SSH hardening and admin user creation
- nftables policy
- Corosync and Pacemaker enablement
- NFS server configuration
- Samba configuration
- Cockpit configuration
- ZFS tunables, scrub timer, and sanoid policy
- Custom systemd units for:
  - backend LIO target configuration
  - peer open-iscsi login
  - client-facing iSCSI LUN sync
  - hacluster password provisioning
  - graceful Pacemaker standby on shutdown

## What remains explicit on purpose

These steps are still helper commands rather than fully automatic activation logic because they are destructive, order-sensitive, or both:

- initial cluster bootstrap
- STONITH enrollment and testing
- first pool creation
- first export of the pool to hand ownership to Pacemaker
- final Pacemaker resource creation

That mirrors the original Ansible repository, which also separated installation from the dangerous cluster-activation steps.

## Repository layout

- `flake.nix` - flake entrypoint
- `topology.nix` - cluster-wide topology and policy
- `modules/ha-san.nix` - shared NixOS module
- `hosts/` - host-specific NixOS entrypoints
- `hardware/` - placeholder hardware configs to replace with real ones
- `scripts/common/` - cluster-wide helper scripts
- `scripts/storage-a/`, `scripts/storage-b/` - node-specific storage scripts
- `secrets/README.md` - required secret files

## Important fixes made during the conversion

1. The original inventory exposed client iSCSI from `iscsi/hypervisor`, but the dataset list did not create `san-pool/iscsi/hypervisor`. This flake creates that dataset explicitly.
2. The original pool-creation flow checked local GPT partition labels before creating them. The generated helper now verifies raw disks first, labels them, waits for udev, and only then verifies the partlabels.
3. The original network templates referenced management and storage VLAN names without corresponding VLAN netdev definitions. This flake treats management and storage as dedicated physical interfaces and only builds VLAN interfaces on the client-facing parent NIC.
4. Pacemaker resource helpers were translated to the NixOS unit names used here.

## Before deployment

Replace all placeholders first.

### 1. Replace hardware stubs

On each node, generate a real hardware config and overwrite the matching file:

```bash
nixos-generate-config --show-hardware-config > hardware/storage-a.nix
nixos-generate-config --show-hardware-config > hardware/storage-b.nix
nixos-generate-config --show-hardware-config > hardware/quorum.nix
```

### 2. Edit `topology.nix`

At minimum, review and replace:

- `admin.authorizedKey`
- all placeholder `/dev/disk/by-id/...` values
- STONITH addresses and credentials
- iSCSI ACL IQNs
- any interface names that differ from your hardware
- any service VIPs, subnets, or MTUs that changed

### 3. Provide secrets on each node

Read `secrets/README.md` and install the required files under `/var/lib/ha-san/secrets`.

### 4. Confirm package names on your chosen nixpkgs revision

The module looks up a few packages by common nixpkgs attribute names, including `openiscsi`/`open-iscsi`, `targetcli`/`targetcli-fb`, and `ocf-resource-agents`/`resource-agents`.

## Build and deploy

From this repository:

```bash
sudo nixos-rebuild switch --flake .#storage-a
sudo nixos-rebuild switch --flake .#storage-b
sudo nixos-rebuild switch --flake .#quorum
```

If you want a lock file, generate one after cloning:

```bash
nix flake lock
```

## Bootstrap order

Run the cluster bootstrap only after all three systems are up, reachable, and rebuilt from this flake.

### 1. Verify the two storage nodes have their backend target and peer session ready

These units are configured declaratively, but you should still verify they succeeded:

```bash
systemctl status ha-san-lio-backend
systemctl status iscsid
systemctl status ha-san-openiscsi-login
iscsiadm -m session
```

### 2. Bootstrap the cluster

Run on one node with working connectivity to the others:

```bash
ha-san-bootstrap-cluster
```

### 3. Configure STONITH

```bash
ha-san-configure-stonith
```

Test fencing carefully before putting load on the cluster.

### 4. Create the pool on the preferred node

Run this only once, on the preferred storage node:

```bash
ha-san-create-pool
```

Then export the pool so Pacemaker can own it:

```bash
zpool export san-pool
```

### 5. Create Pacemaker resources

```bash
ha-san-configure-resources
```

### 6. Validate cluster state

```bash
pcs status
crm_mon -1Arf
```

## Operational notes

- Client-facing iSCSI export is synchronized from ZVOLs by `ha-san-sync-client-target`.
- The current sync helper creates and updates target objects but does not aggressively prune stale targetcli objects.
- `zfs-import-cache` and `zfs-import-scan` are disabled on the storage nodes to avoid fighting Pacemaker ownership.
- NFS, Samba, and Cockpit are configured declaratively but prevented from auto-starting outside Pacemaker ownership.
- The admin user is created as `storageadmin` to match the source repository.

## Known limitations

- This conversion uses custom systemd wrappers for open-iscsi, targetcli, pcsd, and the helper scripts because the NixOS module surface for this stack is incomplete.
- The monitoring/exporter pieces from the Ansible repository were not fully converted here.
- I shell-syntax-checked the generated helper scripts, but I could not run `nix` evaluation in this environment because the container does not include the Nix CLI.

## Suggested next improvements

- replace file-based secrets with your preferred Nix-compatible secret workflow
- add a NixOS test or VM test for cluster convergence
- add exporter/monitoring modules if you want parity with the full observability side of the Ansible repo
