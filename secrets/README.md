# Required secret files

Create these files on the target nodes under:

```text
/var/lib/ha-san/secrets
```

Recommended permissions:

```bash
install -d -m 700 /var/lib/ha-san/secrets
install -m 600 /path/to/source /var/lib/ha-san/secrets/<name>
```

## Files

### `hacluster-password`

Used by:

- `ha-san-set-hacluster-password.service`
- `ha-san-bootstrap-cluster`

Contents:

- one line with the plaintext password for the `hacluster` account

### `storage-a-ipmi-password`

Used by:

- `ha-san-configure-stonith`
- `fence_check`

Contents:

- one line with the IPMI password for `storage-a`

### `backend-chap-password`

Used by:

- `ha-san-lio-backend`
- `ha-san-openiscsi-login`

Contents:

- one line with the CHAP password for backend storage-node replication iSCSI

### `backend-mutual-chap-password`

Used by:

- `ha-san-lio-backend`
- `ha-san-openiscsi-login`

Contents:

- one line with the mutual CHAP password for backend storage-node replication iSCSI

## Distribution notes

- `hacluster-password` should exist on all nodes that run pcs/pcsd.
- `storage-a-ipmi-password` must exist anywhere you may run `ha-san-configure-stonith`.
- `backend-chap-password` and `backend-mutual-chap-password` should exist on both storage nodes.
