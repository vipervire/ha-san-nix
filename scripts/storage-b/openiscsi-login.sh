#!/usr/bin/env bash
set -euo pipefail

PEER_IP="10.10.10.1"
PEER_IQN="iqn.2025-01.lab.home:storage-a"
CHAP_USER="iscsi-repl-user"
MUTUAL_USER="iscsi-target-user"
CHAP_FILE="/var/lib/ha-san/secrets/backend-chap-password"
MUTUAL_FILE="/var/lib/ha-san/secrets/backend-mutual-chap-password"

iscsiadm -m discovery -t sendtargets -p "${PEER_IP}:3260" || true

for pair in       "node.startup automatic"       "node.session.timeo.replacement_timeout 5"       "node.conn[0].timeo.noop_out_interval 2"       "node.conn[0].timeo.noop_out_timeout 2"       "node.conn[0].timeo.login_timeout 10"       "node.session.queue_depth 32"       "node.session.cmds_max 128"
do
  name="${pair%% *}"
  value="${pair#* }"
  iscsiadm -m node -T "$PEER_IQN" -p "${PEER_IP}:3260" --op update -n "$name" -v "$value" || true
done

if [[ -r "$CHAP_FILE" && -r "$MUTUAL_FILE" ]]; then
  CHAP_PASS="$(tr -d '\r\n' < "$CHAP_FILE")"
  MUTUAL_PASS="$(tr -d '\r\n' < "$MUTUAL_FILE")"
  iscsiadm -m node -T "$PEER_IQN" -p "${PEER_IP}:3260" --op update -n node.session.auth.authmethod -v CHAP || true
  iscsiadm -m node -T "$PEER_IQN" -p "${PEER_IP}:3260" --op update -n node.session.auth.username -v "$CHAP_USER" || true
  iscsiadm -m node -T "$PEER_IQN" -p "${PEER_IP}:3260" --op update -n node.session.auth.password -v "$CHAP_PASS" || true
  iscsiadm -m node -T "$PEER_IQN" -p "${PEER_IP}:3260" --op update -n node.session.auth.username_in -v "$MUTUAL_USER" || true
  iscsiadm -m node -T "$PEER_IQN" -p "${PEER_IP}:3260" --op update -n node.session.auth.password_in -v "$MUTUAL_PASS" || true
fi

iscsiadm -m node -T "$PEER_IQN" -p "${PEER_IP}:3260" --login || true
echo "Peer iSCSI session ready for $PEER_IQN at $PEER_IP"
