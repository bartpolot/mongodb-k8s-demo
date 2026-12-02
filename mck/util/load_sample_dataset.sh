#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/../config.env"

if [[ ! -f "${CONFIG_FILE}" ]]; then
  echo "Error: ${CONFIG_FILE} not found. Run 'cp mck/config.env.example mck/config.env' first." >&2
  exit 1
fi

# shellcheck source=/dev/null
source "${CONFIG_FILE}"

kubectl run mongo-restore --rm -i --tty --restart=Never --namespace mongodb \
  --image=quay.io/mongodb/mongodb-enterprise-server:9.0.8-ubi8 \
  --overrides="
{
  \"spec\": {
    \"containers\": [
      {
        \"name\": \"mongo-restore\",
        \"image\": \"quay.io/mongodb/mongodb-enterprise-server:9.0.8-ubi8\",
        \"env\": [
          {
            \"name\": \"MONGO_PWD\",
            \"value\": \"${PASSWORD}\"
          }
        ],
        \"command\": [\"sh\", \"-c\", \"curl -sL https://atlas-education.s3.amazonaws.com/sampledata.archive -o /tmp/sampledata.archive && mongorestore --uri=\\\"mongodb://user0:\${MONGO_PWD}@rs0-svc.mongodb.svc.cluster.local:27017/?replicaSet=rs0&authSource=admin\\\" --tls --tlsCAFile=/ca/ca-pem --archive=/tmp/sampledata.archive\"],
        \"volumeMounts\": [
          {
            \"name\": \"ca-vol\",
            \"mountPath\": \"/ca\"
          }
        ]
      }
    ],
    \"volumes\": [
      {
        \"name\": \"ca-vol\",
        \"configMap\": {
          \"name\": \"rs0-ca\"
        }
      }
    ]
  }
}"
