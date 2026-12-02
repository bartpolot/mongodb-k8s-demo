#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CERTS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)/certs"
mkdir -p "${CERTS_DIR}"
cd "${CERTS_DIR}"

# 1. Generate a CSR and Key with O=MongoDB-Server
openssl req -new -newkey rsa:2048 -nodes \
  -keyout tls.key -out tls.csr \
  -subj "/C=US/ST=NY/L=NYC/O=MongoDB-Server/OU=Database/CN=rs0"

# 2. Sign the certificate with the existing CA using SANs from certs/san.cnf
openssl x509 -req -in tls.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
  -out tls.crt -days 365 -sha256 -extfile san.cnf -extensions v3_req

kubectl delete secret rs0-cert -n mongodb --ignore-not-found
kubectl create secret tls rs0-cert \
  --cert=tls.crt \
  --key=tls.key \
  -n mongodb

kubectl rollout restart sts rs0 -n mongodb
