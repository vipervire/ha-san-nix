#!/usr/bin/env bash
set -uo pipefail

ACTION=""
PORT=""
FENCE_METHOD=""
FENCE_IP=""
FENCE_USER=""
FENCE_PASS=""
TARGET_MGMT_IP=""
TARGET_STORAGE_IP=""
TARGET_CLIENT_IPS=""
VERIFY_WAIT="10"
STATUS_URL=""
STATUS_ON_REGEX="ON"
STATUS_OFF_REGEX="OFF"
SWITCH_NAME="relay"

parse_stdin() {
  while IFS="=" read -r KEY VALUE; do
    KEY="${KEY//[[:space:]]/}"
    VALUE="${VALUE//[[:space:]]/}"
    case "$KEY" in
      action) ACTION="$VALUE" ;;
      port) PORT="$VALUE" ;;
      fence_method) FENCE_METHOD="$VALUE" ;;
      fence_ip) FENCE_IP="$VALUE" ;;
      fence_user) FENCE_USER="$VALUE" ;;
      fence_pass) FENCE_PASS="$VALUE" ;;
      target_mgmt_ip) TARGET_MGMT_IP="$VALUE" ;;
      target_storage_ip) TARGET_STORAGE_IP="$VALUE" ;;
      target_client_ips) TARGET_CLIENT_IPS="$VALUE" ;;
      verify_wait) VERIFY_WAIT="$VALUE" ;;
      status_url) STATUS_URL="$VALUE" ;;
      status_on_regex) STATUS_ON_REGEX="$VALUE" ;;
      status_off_regex) STATUS_OFF_REGEX="$VALUE" ;;
      switch_name) SWITCH_NAME="$VALUE" ;;
    esac
  done
}

if [ -p /dev/stdin ] || [ ! -t 0 ]; then
  parse_stdin < /dev/stdin
fi

while [ $# -gt 0 ]; do
  case "$1" in
    -o|--action) ACTION="$2"; shift ;;
    -n|--plug) PORT="$2"; shift ;;
    --fence_method) FENCE_METHOD="$2"; shift ;;
    --fence_ip) FENCE_IP="$2"; shift ;;
    --fence_user) FENCE_USER="$2"; shift ;;
    --fence_pass) FENCE_PASS="$2"; shift ;;
    --target_mgmt_ip) TARGET_MGMT_IP="$2"; shift ;;
    --target_storage_ip) TARGET_STORAGE_IP="$2"; shift ;;
    --target_client_ips) TARGET_CLIENT_IPS="$2"; shift ;;
    --verify_wait) VERIFY_WAIT="$2"; shift ;;
    --status_url) STATUS_URL="$2"; shift ;;
    --status_on_regex) STATUS_ON_REGEX="$2"; shift ;;
    --status_off_regex) STATUS_OFF_REGEX="$2"; shift ;;
    --switch_name) SWITCH_NAME="$2"; shift ;;
    -h|--help) ACTION="metadata" ;;
  esac
  shift
done

if [ "${ACTION}" = "metadata" ]; then
  cat <<'EOF'
<?xml version="1.0" ?>
<resource-agent name="fence_check" shortdesc="Post-fence verification agent">
  <longdesc>
    Verifies that a fenced node is actually dead by querying the STONITH device
    power state and checking that the node is unreachable on all configured
    networks.
  </longdesc>
  <parameters>
    <parameter name="action" required="1"><getopt mixed="-o"/></parameter>
    <parameter name="port" required="1"><getopt mixed="-n"/></parameter>
    <parameter name="fence_method" required="1"><getopt mixed="--fence_method"/></parameter>
    <parameter name="fence_ip" required="1"><getopt mixed="--fence_ip"/></parameter>
    <parameter name="fence_user" required="0"><getopt mixed="--fence_user"/></parameter>
    <parameter name="fence_pass" required="0"><getopt mixed="--fence_pass"/></parameter>
    <parameter name="target_mgmt_ip" required="1"><getopt mixed="--target_mgmt_ip"/></parameter>
    <parameter name="target_storage_ip" required="1"><getopt mixed="--target_storage_ip"/></parameter>
    <parameter name="target_client_ips" required="1"><getopt mixed="--target_client_ips"/></parameter>
    <parameter name="verify_wait" required="0"><getopt mixed="--verify_wait"/></parameter>
    <parameter name="status_url" required="0"><getopt mixed="--status_url"/></parameter>
    <parameter name="status_on_regex" required="0"><getopt mixed="--status_on_regex"/></parameter>
    <parameter name="status_off_regex" required="0"><getopt mixed="--status_off_regex"/></parameter>
    <parameter name="switch_name" required="0"><getopt mixed="--switch_name"/></parameter>
  </parameters>
  <actions>
    <action name="off" timeout="120"/>
    <action name="on" timeout="30"/>
    <action name="status" timeout="30"/>
    <action name="monitor" timeout="30" interval="0"/>
    <action name="metadata" timeout="5"/>
  </actions>
</resource-agent>
EOF
  exit 0
fi

if [ "${ACTION}" = "monitor" ]; then
  exit 0
fi

if [ "${ACTION}" = "on" ]; then
  exit 0
fi

if [ -z "${FENCE_IP}" ] && [ "${ACTION}" != "monitor" ]; then
  echo "fence_check: fence_ip is required" >&2
  exit 1
fi

if [ -z "${FENCE_METHOD}" ] && [ "${ACTION}" != "monitor" ]; then
  echo "fence_check: fence_method is required" >&2
  exit 1
fi

query_power_state() {
  local result=""
  case "${FENCE_METHOD}" in
    ipmi)
      result="$(fence_ipmilan -a "${FENCE_IP}" -l "${FENCE_USER}" -p "${FENCE_PASS}" -P -o status 2>/dev/null || true)"
      if echo "${result}" | grep -qi "Status:.*ON"; then
        echo "on"
      elif echo "${result}" | grep -qi "Status:.*OFF"; then
        echo "off"
      else
        echo "unknown"
      fi
      ;;
    kasa)
      result="$(fence_kasa --ip "${FENCE_IP}" --action status 2>/dev/null || true)"
      if echo "${result}" | grep -qi "Status:.*ON"; then
        echo "on"
      elif echo "${result}" | grep -qi "Status:.*OFF"; then
        echo "off"
      else
        echo "unknown"
      fi
      ;;
    tasmota)
      result="$(curl -sf --max-time 8 "http://${FENCE_IP}/cm?cmnd=Power" 2>/dev/null || true)"
      if echo "${result}" | grep -q '"ON"'; then
        echo "on"
      elif echo "${result}" | grep -q '"OFF"'; then
        echo "off"
      else
        echo "unknown"
      fi
      ;;
    esphome)
      result="$(curl -sf --max-time 8 "http://${FENCE_IP}/switch/${SWITCH_NAME}" 2>/dev/null || true)"
      if echo "${result}" | grep -q '"state":"ON"'; then
        echo "on"
      elif echo "${result}" | grep -q '"state":"OFF"'; then
        echo "off"
      else
        echo "unknown"
      fi
      ;;
    http)
      result="$(curl -sf --max-time 8 "http://${FENCE_IP}${STATUS_URL}" 2>/dev/null || true)"
      if echo "${result}" | grep -qE "${STATUS_ON_REGEX}"; then
        echo "on"
      elif echo "${result}" | grep -qE "${STATUS_OFF_REGEX}"; then
        echo "off"
      else
        echo "unknown"
      fi
      ;;
    *)
      echo "unknown"
      ;;
  esac
}

is_reachable() {
  local ip="$1"
  ping -c 1 -W 2 "${ip}" &>/dev/null
}

if [ "${ACTION}" = "status" ]; then
  POWER="$(query_power_state)"
  REACHABLE=0

  if [ -n "${TARGET_MGMT_IP}" ] && is_reachable "${TARGET_MGMT_IP}"; then
    REACHABLE=$((REACHABLE + 1))
  fi

  if [ -n "${TARGET_STORAGE_IP}" ] && is_reachable "${TARGET_STORAGE_IP}"; then
    REACHABLE=$((REACHABLE + 1))
  fi

  if [ -n "${TARGET_CLIENT_IPS}" ]; then
    IFS=',' read -ra CLIENT_IP_ARRAY <<< "${TARGET_CLIENT_IPS}"
    for cip in "${CLIENT_IP_ARRAY[@]}"; do
      if is_reachable "${cip}"; then
        REACHABLE=$((REACHABLE + 1))
      fi
    done
  fi

  if [ "${REACHABLE}" -eq 0 ] && [ "${POWER}" = "off" ]; then
    echo "Status: OFF"
    exit 2
  fi

  echo "Status: ON"
  exit 0
fi

if [ "${ACTION}" = "off" ]; then
  echo "fence_check: waiting ${VERIFY_WAIT}s for node ${PORT} to fully power down..." >&2
  sleep "${VERIFY_WAIT}"

  POWER="$(query_power_state)"
  echo "fence_check: device reports power=${POWER}" >&2

  if [ "${POWER}" = "on" ]; then
    echo "fence_check: FAILED — STONITH device reports ${PORT} is still ON" >&2
    exit 1
  fi

  FAIL_COUNT=0

  if [ -n "${TARGET_MGMT_IP}" ] && is_reachable "${TARGET_MGMT_IP}"; then
    echo "fence_check: FAILED — management IP still reachable (${TARGET_MGMT_IP})" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi

  if [ -n "${TARGET_STORAGE_IP}" ] && is_reachable "${TARGET_STORAGE_IP}"; then
    echo "fence_check: FAILED — storage IP still reachable (${TARGET_STORAGE_IP})" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi

  if [ -n "${TARGET_CLIENT_IPS}" ]; then
    IFS=',' read -ra CLIENT_IP_ARRAY <<< "${TARGET_CLIENT_IPS}"
    for cip in "${CLIENT_IP_ARRAY[@]}"; do
      if is_reachable "${cip}"; then
        echo "fence_check: FAILED — client IP still reachable (${cip})" >&2
        FAIL_COUNT=$((FAIL_COUNT + 1))
      fi
    done
  fi

  if [ "${FAIL_COUNT}" -gt 0 ]; then
    echo "fence_check: FAILED — ${PORT} is still network-reachable after fencing" >&2
    exit 1
  fi

  echo "fence_check: VERIFIED — ${PORT} is dead" >&2
  exit 0
fi

echo "fence_check: unknown action '${ACTION}'" >&2
exit 1
