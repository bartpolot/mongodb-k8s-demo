#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

NAMESPACE="${NAMESPACE:-mongodb}"
OM_RESOURCE="${OM_RESOURCE:-demoopsmanager}"
ADMIN_KEY_SECRET="${ADMIN_KEY_SECRET:-${NAMESPACE}-${OM_RESOURCE}-admin-key}"
ORG_NAME="${ORG_NAME:-demo}"
PROJECT_NAME="${PROJECT_NAME:-project0}"
LOCAL_PORT="${LOCAL_PORT:-18080}"

API_SECRET_FILE="${SCRIPT_DIR}/06_operator_api_secret.yaml"
PROJECT_CM_FILE="${SCRIPT_DIR}/07_project.yaml"

PF_PID=""
cleanup() {
  if [[ -n "${PF_PID}" ]] && kill -0 "${PF_PID}" 2>/dev/null; then
    kill "${PF_PID}" 2>/dev/null || true
    wait "${PF_PID}" 2>/dev/null || true
  fi
}
trap cleanup EXIT

for cmd in kubectl curl jq base64; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "Error: required command '${cmd}' is not installed." >&2
    exit 1
  fi
done

# 1. Wait for the MCK operator to finish initializing Ops Manager and create the global admin key secret
if ! kubectl get secret "${ADMIN_KEY_SECRET}" -n "${NAMESPACE}" >/dev/null 2>&1; then
  echo "Waiting for Ops Manager (${OM_RESOURCE}) to create global admin secret '${ADMIN_KEY_SECRET}' in namespace '${NAMESPACE}'..."
  until kubectl get secret "${ADMIN_KEY_SECRET}" -n "${NAMESPACE}" >/dev/null 2>&1; do
    APPDB_PHASE=$(kubectl get om "${OM_RESOURCE}" -n "${NAMESPACE}" -o jsonpath='{.status.applicationDatabase.phase}' 2>/dev/null || echo "Unknown")
    OM_PHASE=$(kubectl get om "${OM_RESOURCE}" -n "${NAMESPACE}" -o jsonpath='{.status.opsManager.phase}' 2>/dev/null || echo "Unknown")
    echo "  AppDB: ${APPDB_PHASE} | OpsManager: ${OM_PHASE} (retrying in 10s...)"
    sleep 10
  done
fi

# 2. Extract Global Owner API credentials created by MCK
OM_PUBLIC_KEY=$(kubectl get secret "${ADMIN_KEY_SECRET}" -n "${NAMESPACE}" -o jsonpath='{.data.publicKey}' | base64 -d)
if [[ -z "${OM_PUBLIC_KEY}" ]]; then
  OM_PUBLIC_KEY=$(kubectl get secret "${ADMIN_KEY_SECRET}" -n "${NAMESPACE}" -o jsonpath='{.data.user}' | base64 -d)
fi

OM_PRIVATE_KEY=$(kubectl get secret "${ADMIN_KEY_SECRET}" -n "${NAMESPACE}" -o jsonpath='{.data.privateKey}' | base64 -d)
if [[ -z "${OM_PRIVATE_KEY}" ]]; then
  OM_PRIVATE_KEY=$(kubectl get secret "${ADMIN_KEY_SECRET}" -n "${NAMESPACE}" -o jsonpath='{.data.publicApiKey}' | base64 -d)
fi

if [[ -z "${OM_PUBLIC_KEY}" || -z "${OM_PRIVATE_KEY}" ]]; then
  echo "Error: could not extract publicKey/privateKey from secret/${ADMIN_KEY_SECRET}." >&2
  exit 1
fi

OM_CREDS="${OM_PUBLIC_KEY}:${OM_PRIVATE_KEY}"

# 3. Determine reachable Ops Manager endpoint (External LoadBalancer IP first, fallback to port-forward)
EXT_HOST=$(kubectl get svc "${OM_RESOURCE}-svc-ext" -n "${NAMESPACE}" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
if [[ -z "${EXT_HOST}" ]]; then
  EXT_HOST=$(kubectl get svc "${OM_RESOURCE}-svc-ext" -n "${NAMESPACE}" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
fi

OM_API_URL=""
if [[ -n "${EXT_HOST}" ]] && curl -sf --connect-timeout 5 --max-time 10 --digest --user "${OM_CREDS}" \
  -H "Accept: application/json" "http://${EXT_HOST}:8080/api/public/v1.0/orgs" >/dev/null 2>&1; then
  OM_API_URL="http://${EXT_HOST}:8080"
  echo "Connected to Ops Manager via LoadBalancer: ${OM_API_URL}"
else
  echo "Connecting to Ops Manager via temporary port-forward on localhost:${LOCAL_PORT}..."
  kubectl port-forward "svc/${OM_RESOURCE}-svc" "${LOCAL_PORT}:8080" -n "${NAMESPACE}" >/dev/null 2>&1 &
  PF_PID=$!
  for _ in {1..15}; do
    if curl -sf --connect-timeout 2 --max-time 5 --digest --user "${OM_CREDS}" \
      -H "Accept: application/json" "http://127.0.0.1:${LOCAL_PORT}/api/public/v1.0/orgs" >/dev/null 2>&1; then
      OM_API_URL="http://127.0.0.1:${LOCAL_PORT}"
      break
    fi
    sleep 1
  done
fi

if [[ -z "${OM_API_URL}" ]]; then
  echo "Error: unable to reach Ops Manager API." >&2
  exit 1
fi

# 4. Find existing Organization or create a new one, and extract orgId
ORG_ID=$(curl -sf --digest --user "${OM_CREDS}" \
  -H "Accept: application/json" \
  "${OM_API_URL}/api/public/v1.0/orgs?name=${ORG_NAME}" \
  | jq -r --arg NAME "${ORG_NAME}" '.results[]? | select(.isDeleted == false and .name == $NAME) | .id' | head -n 1)

if [[ -z "${ORG_ID}" ]]; then
  echo "Creating Ops Manager organization '${ORG_NAME}'..."
  CREATE_ORG_RESP=$(curl -sf --digest --user "${OM_CREDS}" \
    -H "Accept: application/json" \
    -H "Content-Type: application/json" \
    -X POST "${OM_API_URL}/api/public/v1.0/orgs" \
    -d "{\"name\": \"${ORG_NAME}\"}")
  ORG_ID=$(echo "${CREATE_ORG_RESP}" | jq -r '.id // empty')
fi

if [[ -z "${ORG_ID}" ]]; then
  echo "Error: failed to retrieve or create organization '${ORG_NAME}'." >&2
  exit 1
fi

# 5. Create an Organization Owner Programmatic API Key
echo "Creating ORG_OWNER programmatic API key in organization '${ORG_NAME}' (${ORG_ID})..."
API_KEY_RESP=$(curl -sf --digest --user "${OM_CREDS}" \
  -H "Accept: application/json" \
  -H "Content-Type: application/json" \
  -X POST "${OM_API_URL}/api/public/v1.0/orgs/${ORG_ID}/apiKeys" \
  -d '{
    "desc": "MCK Operator Organization Owner API Key",
    "roles": ["ORG_OWNER"]
  }')

API_KEY_ID=$(echo "${API_KEY_RESP}" | jq -r '.id // empty')
ORG_PUBLIC_KEY=$(echo "${API_KEY_RESP}" | jq -r '.publicKey // empty')
ORG_PRIVATE_KEY=$(echo "${API_KEY_RESP}" | jq -r '.privateKey // empty')

if [[ -z "${ORG_PUBLIC_KEY}" || -z "${ORG_PRIVATE_KEY}" ]]; then
  echo "Error: failed to create organization API key." >&2
  exit 1
fi

# Add broad IPv4 CIDR entries so cluster pods can use the key even if API access lists are enabled
if [[ -n "${API_KEY_ID}" ]]; then
  curl -sf --digest --user "${OM_CREDS}" \
    -H "Accept: application/json" \
    -H "Content-Type: application/json" \
    -X POST "${OM_API_URL}/api/public/v1.0/orgs/${ORG_ID}/apiKeys/${API_KEY_ID}/accessList" \
    -d '[{"cidrBlock": "0.0.0.0/1"}, {"cidrBlock": "128.0.0.0/1"}]' >/dev/null 2>&1 || true
fi

# 6. Write 06_operator_api_secret.yaml and 07_project.yaml
cat <<EOF > "${API_SECRET_FILE}"
apiVersion: v1
kind: Secret
metadata:
  name: apikey
  namespace: ${NAMESPACE}
type: Opaque
stringData:
  publicKey: ${ORG_PUBLIC_KEY}
  privateKey: ${ORG_PRIVATE_KEY}
EOF

UI_COMMENT="# or external LoadBalancer IP: http://<EXTERNAL_IP>:8080"
if [[ -n "${EXT_HOST}" ]]; then
  UI_COMMENT="# Ops Manager UI: http://${EXT_HOST}:8080"
fi

cat <<EOF > "${PROJECT_CM_FILE}"
apiVersion: v1
kind: ConfigMap
metadata:
  name: demo-project
  namespace: ${NAMESPACE}
data:
  projectName: ${PROJECT_NAME} # optional; when omitted, the Operator creates a project with the resource name
  orgId: ${ORG_ID}
  baseUrl: http://${OM_RESOURCE}-svc.${NAMESPACE}.svc.cluster.local:8080 ${UI_COMMENT}
EOF

echo ""
echo "Successfully configured Ops Manager credentials and project files:"
echo "  Organization : ${ORG_NAME} (orgId: ${ORG_ID})"
echo "  Public Key   : ${ORG_PUBLIC_KEY}"
if [[ -n "${EXT_HOST}" ]]; then
  echo "  Ops Manager  : http://${EXT_HOST}:8080"
fi
echo "  Updated      : ${API_SECRET_FILE}"
echo "  Updated      : ${PROJECT_CM_FILE}"
