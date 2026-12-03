#!/usr/bin/env bash
# Creates the db Secret with a random password, once. Never overwrites: the db keeps its first password.
set -euo pipefail
NS=andes-prod
kubectl get ns "$NS" >/dev/null 2>&1 || kubectl apply -f "$(dirname "$0")/../k8s/base/namespace.yaml"
if kubectl -n "$NS" get secret db-credentials >/dev/null 2>&1; then
  echo "Secret db-credentials ya existe"
else
  kubectl -n "$NS" create secret generic db-credentials \
    --from-literal=DB_USER=andes --from-literal=DB_PASSWORD="$(openssl rand -hex 24)"
fi
