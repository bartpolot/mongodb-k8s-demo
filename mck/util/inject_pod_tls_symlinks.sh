#!/usr/bin/env bash
set -euo pipefail

for i in 0 1 2; do
  echo "Injecting symlink into rs0-$i..."
  kubectl exec -it "rs0-$i" -c mongodb-enterprise-database -n mongodb -- sh -c "
    ln -sf /mongodb-automation/tls/..data/tls.pem /mongodb-automation/tls/YL37JIC4TCRCHSBSFIRYLE2RQH3SUG3AJI3D6BU3SJE23CQ6CIGA.pem 2>/dev/null || \
    cat /mongodb-automation/tls/tls.crt /mongodb-automation/tls/tls.key > /tmp/YL37JIC4TCRCHSBSFIRYLE2RQH3SUG3AJI3D6BU3SJE23CQ6CIGA.pem
  "
done
