#!/usr/bin/env bash
# Live HPA demo: starts the k6 load in the background and prints the HPA and pods every 10 s. Ctrl+C to stop.
set -uo pipefail
cd "$(dirname "$0")/.."
HOST=$(kubectl -n andes-prod get ingress andes -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
trap 'docker rm -f ap7-k6 >/dev/null 2>&1; exit 0' INT TERM
docker rm -f ap7-k6 >/dev/null 2>&1
docker run -d --rm --name ap7-k6 -v "$(pwd -W 2>/dev/null || pwd)/load-test:/t" -e BASE_URL="http://$HOST" grafana/k6 run --quiet //t/products.js >/dev/null
echo "Carga iniciada contra http://$HOST/api/products"
while true; do
  echo; date +%H:%M:%S
  kubectl -n andes-prod get hpa api
  kubectl -n andes-prod get pods -l app=api --no-headers
  docker ps -q -f name=ap7-k6 | grep -q . && echo "[carga en curso]" || echo "[carga terminada: esperando que bajen las replicas]"
  sleep 10
done
