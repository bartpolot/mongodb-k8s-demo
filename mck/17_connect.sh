#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/config.env"

if [[ ! -f "${CONFIG_FILE}" ]]; then
  echo "Error: ${CONFIG_FILE} not found. Run 'cp config.env.example config.env' first." >&2
  exit 1
fi

# shellcheck source=/dev/null
source "${CONFIG_FILE}"

kubectl exec -it rs0-0 -c mongodb-enterprise-database -n mongodb -- env MONGO_PWD="${PASSWORD}" sh -c '
  MONGOSH=$(ls /var/lib/mongodb-mms-automation/mongosh-*/bin/mongosh 2>/dev/null | head -n 1)
  exec "${MONGOSH:-mongosh}" "mongodb://root:${MONGO_PWD}@rs0-svc.mongodb.svc.cluster.local:27017/catalog?replicaSet=rs0&authSource=admin" \
    --tls --tlsCAFile=/mongodb-automation/tls/ca/ca-pem
'
