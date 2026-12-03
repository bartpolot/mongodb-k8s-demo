#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/config.env"
CA_FILE="${SCRIPT_DIR}/certs/ca.crt"

NAMESPACE="${NAMESPACE:-mongodb}"
RS_NAME="${RS_NAME:-rs0}"
MEMBERS="${MEMBERS:-3}"
DB_USER="${DB_USER:-root}"
DB_NAME="${DB_NAME:-catalog}"

RAW_ONLY=false
if [[ "${1:-}" == "--raw" || "${1:-}" == "-r" ]]; then
  RAW_ONLY=true
fi

if [[ -f "${CONFIG_FILE}" ]]; then
  # shellcheck source=/dev/null
  source "${CONFIG_FILE}"
else
  PASSWORD=$(kubectl get secret "${RS_NAME}-${DB_USER}-admin" -n "${NAMESPACE}" -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || true)
  if [[ -z "${PASSWORD}" ]]; then
    echo "Error: ${CONFIG_FILE} not found and could not read secret/${RS_NAME}-${DB_USER}-admin." >&2
    echo "Run 'cp config.env.example config.env' first." >&2
    exit 1
  fi
fi

urlencode_userinfo() {
  printf '%s' "$1" | jq -sRr @uri
}

ENC_USER="$(urlencode_userinfo "${DB_USER}")"
ENC_PASS="$(urlencode_userinfo "${PASSWORD}")"

# Detect current PRIMARY pod (defaults to rs0-0 if detection fails)
PRIMARY_HOST=$(kubectl exec "${RS_NAME}-0" -c mongodb-enterprise-database -n "${NAMESPACE}" -- sh -c '
  MONGOSH=$(ls /var/lib/mongodb-mms-automation/mongosh-*/bin/mongosh 2>/dev/null | head -n 1)
  "${MONGOSH:-mongosh}" --quiet "mongodb://localhost:27017/?directConnection=true" \
    --tls --tlsCAFile=/mongodb-automation/tls/ca/ca-pem --tlsAllowInvalidHostnames \
    --eval "db.hello().primary"
' 2>/dev/null | tr -d '\r\n' || true)

PRIMARY_POD="${RS_NAME}-0"
if [[ "${PRIMARY_HOST}" =~ ^(${RS_NAME}-[0-9]+)\. ]]; then
  PRIMARY_POD="${BASH_REMATCH[1]}"
fi

# Collect external LoadBalancer IPs/hostnames for each replica set member
declare -a EXT_HOSTS=()
PRIMARY_EXT_HOST=""

for ((i = 0; i < MEMBERS; i++)); do
  POD_NAME="${RS_NAME}-${i}"
  SVC_NAME="${POD_NAME}-svc-external"
  EXT_IP=$(kubectl get svc "${SVC_NAME}" -n "${NAMESPACE}" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
  if [[ -z "${EXT_IP}" ]]; then
    EXT_IP=$(kubectl get svc "${SVC_NAME}" -n "${NAMESPACE}" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
  fi
  EXT_HOSTS+=("${EXT_IP}")
  if [[ "${POD_NAME}" == "${PRIMARY_POD}" && -n "${EXT_IP}" ]]; then
    PRIMARY_EXT_HOST="${EXT_IP}"
  fi
done

# Fallback to first available external IP or localhost if primary IP wasn't found
if [[ -z "${PRIMARY_EXT_HOST}" ]]; then
  for host in "${EXT_HOSTS[@]}"; do
    if [[ -n "${host}" ]]; then
      PRIMARY_EXT_HOST="${host}"
      break
    fi
  done
fi
PRIMARY_EXT_HOST="${PRIMARY_EXT_HOST:-localhost}"

DIRECT_URI="mongodb://${ENC_USER}:${ENC_PASS}@${PRIMARY_EXT_HOST}:27017/${DB_NAME}?authSource=admin&directConnection=true&tls=true&tlsCAFile=${CA_FILE}&tlsAllowInvalidHostnames=true"

RS_INTERNAL_HOSTS=""
for ((i = 0; i < MEMBERS; i++)); do
  [[ -n "${RS_INTERNAL_HOSTS}" ]] && RS_INTERNAL_HOSTS+=","
  RS_INTERNAL_HOSTS+="${RS_NAME}-${i}.${RS_NAME}-svc.${NAMESPACE}.svc.cluster.local:27017"
done
RS_URI="mongodb://${ENC_USER}:${ENC_PASS}@${RS_INTERNAL_HOSTS}/${DB_NAME}?replicaSet=${RS_NAME}&authSource=admin&tls=true&tlsCAFile=${CA_FILE}"

if [[ "${RAW_ONLY}" == true ]]; then
  echo "${DIRECT_URI}"
  exit 0
fi

echo "================================================================================"
echo "MongoDB Replica Set (${RS_NAME}) External Endpoints"
echo "================================================================================"
for ((i = 0; i < MEMBERS; i++)); do
  POD_NAME="${RS_NAME}-${i}"
  ROLE_TAG=""
  if [[ "${POD_NAME}" == "${PRIMARY_POD}" ]]; then
    ROLE_TAG=" (PRIMARY)"
  fi
  echo "  ${POD_NAME}-svc-external : ${EXT_HOSTS[$i]:-<pending>}:27017${ROLE_TAG}"
done
echo "  TLS CA Certificate : ${CA_FILE}"
echo ""
echo "--------------------------------------------------------------------------------"
echo "1. Direct Connection URI (External LoadBalancer IP — no /etc/hosts needed)"
echo "--------------------------------------------------------------------------------"
echo "${DIRECT_URI}"
echo ""
echo "--------------------------------------------------------------------------------"
echo "2. Full Replica Set URI (with /etc/hosts mappings for K8s DNS names)"
echo "--------------------------------------------------------------------------------"
for ((i = 0; i < MEMBERS; i++)); do
  if [[ -n "${EXT_HOSTS[$i]}" ]]; then
    echo "# ${EXT_HOSTS[$i]} ${RS_NAME}-${i}.${RS_NAME}-svc.${NAMESPACE}.svc.cluster.local"
  fi
done
echo "${RS_URI}"
echo "================================================================================"
