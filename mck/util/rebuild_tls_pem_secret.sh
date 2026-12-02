#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CERTS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)/certs"
mkdir -p "${CERTS_DIR}"
cd "${CERTS_DIR}"

# Extract the cert and key directly from the K8s secret and combine them in certs/
kubectl get secret rs0-cert -n mongodb -o jsonpath='{.data.tls\.crt}' | base64 --decode > combined.pem
kubectl get secret rs0-cert -n mongodb -o jsonpath='{.data.tls\.key}' | base64 --decode >> combined.pem

# Delete the old operator secret and recreate it with BOTH naming conventions
kubectl delete secret rs0-cert-pem -n mongodb --ignore-not-found
kubectl create secret generic rs0-cert-pem -n mongodb \
  --from-file=YL37JIC4TCRCHSBSFIRYLE2RQH3SUG3AJI3D6BU3SJE23CQ6CIGA=combined.pem \
  --from-file=YL37JIC4TCRCHSBSFIRYLE2RQH3SUG3AJI3D6BU3SJE23CQ6CIGA.pem=combined.pem \
  --from-file=tls.pem=combined.pem
