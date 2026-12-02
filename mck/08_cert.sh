#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CERTS_DIR="${SCRIPT_DIR}/certs"
mkdir -p "${CERTS_DIR}"
cd "${CERTS_DIR}"

# 1. Create the CA
openssl genrsa -out ca.key 4096
openssl req -x509 -new -nodes -key ca.key -sha256 -days 3650 -out ca.crt -subj "/CN=MongoDB-K8s-CA"

# 2. Create the Server Cert (for rs0 and rs0-search pods, using SANs from certs/san.cnf)
openssl genrsa -out db.key 2048
openssl req -new -key db.key -out db.csr -subj "/C=US/ST=NY/L=NYC/O=MongoDB-Server/OU=Database/CN=rs0"
openssl x509 -req -in db.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out db.crt -days 365 -sha256 -extfile san.cnf -extensions v3_req

# 3. Create the Agent Cert (Required because agents.mode is X509; must have different O/OU from server cert)
openssl genrsa -out agent.key 2048
openssl req -new -key agent.key -out agent.csr -subj "/C=US/ST=NY/L=NYC/O=MongoDB-Agent/OU=Kubernetes/CN=mms-automation-agent"
openssl x509 -req -in agent.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out agent.crt -days 365 -sha256

# 4. Upload to Kubernetes
kubectl -n mongodb delete configmap rs0-ca --ignore-not-found
kubectl -n mongodb create configmap rs0-ca --from-file=ca-pem=ca.crt --from-file=mms-ca.crt=ca.crt --from-file=ca.crt=ca.crt

kubectl -n mongodb delete secret rs0-cert --ignore-not-found
kubectl -n mongodb create secret tls rs0-cert --cert=db.crt --key=db.key

kubectl -n mongodb delete secret agent-certs --ignore-not-found
kubectl -n mongodb create secret tls agent-certs --cert=agent.crt --key=agent.key
