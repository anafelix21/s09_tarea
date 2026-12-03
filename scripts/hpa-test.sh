#!/usr/bin/env bash
# Phase 7. Usage: BASE_URL=http://<alb> scripts/hpa-test.sh <output-dir>
# Samples the HPA while k6 runs (3m45s) and while it scales down again.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:-docs/evidencias/aws}; mkdir -p "$OUT"
kubectl -n andes-prod get hpa api -w > "$OUT/f7-hpa-watch.txt" & WATCH=$!
( while true; do echo "$(date +%H:%M:%S) $(kubectl -n andes-prod get hpa api --no-headers)"; sleep 15; done ) > "$OUT/f7-hpa-tiempos.txt" & SAMPLE=$!
trap 'kill $WATCH $SAMPLE 2>/dev/null || true' EXIT
docker run --rm -i ${DOCKER_ARGS:-} -e BASE_URL="$BASE_URL" grafana/k6 run --quiet --no-color - < load-test/products.js > "$OUT/f7-k6.txt" 2>&1 || echo "k6: umbral no cumplido, revisar f7-k6.txt"
echo "Carga terminada; esperando el descenso"
for _ in $(seq 60); do
  sleep 10
  [ "$(kubectl -n andes-prod get deploy api -o jsonpath='{.status.replicas}')" = 2 ] && break
done
sleep 16
kubectl -n andes-prod describe hpa api | sed -n '/Events/,$p' > "$OUT/f7-eventos.txt"
cat "$OUT/f7-k6.txt" "$OUT/f7-hpa-tiempos.txt"
