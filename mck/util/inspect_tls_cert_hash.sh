#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CERTS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)/certs"
cd "${CERTS_DIR}"

cat tls.crt tls.key > combined.pem
HASH=$(kubectl get secret demo-project-rs0-automation-config -n mongodb -o jsonpath='{.data.cluster-config\.json}' | base64 -d | jq -r '.tls.clientCertificateSecret // empty')
echo "Operator expects hash: $HASH"
