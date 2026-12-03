#!/usr/bin/env bash
# Evidence for questions 2 and 3. Usage: scripts/preguntas-test.sh <output-dir>
set -uo pipefail
cd "$(dirname "$0")/.."
OUT=${1:-docs/evidencias/aws}; mkdir -p "$OUT"
K="kubectl -n andes-prod"
# The comparison is only valid if the HPA has a metric before the change
for _ in $(seq 60); do $K get hpa api --no-headers | grep -q unknown || break; sleep 5; done
{
  echo '$ kubectl get hpa api   (con requests.cpu = 100m)'; $K get hpa api
  echo; echo '$ quitar requests.cpu (y limits.cpu: si no, el request hereda el valor del limit)'
  $K patch deploy api --type=json -p '[{"op":"remove","path":"/spec/template/spec/containers/0/resources/requests/cpu"},{"op":"remove","path":"/spec/template/spec/containers/0/resources/limits/cpu"}]'
  $K rollout status deploy/api --timeout=180s | tail -1
  sleep 150
  echo; echo '$ kubectl get hpa api   (sin requests.cpu)'; $K get hpa api
  echo; echo '$ kubectl describe hpa api'; $K describe hpa api | sed -n '/^Conditions/,$p' | grep -E 'ScalingActive|missing request' | tail -6
  $K rollout undo deploy/api; $K rollout status deploy/api --timeout=180s | tail -1
} 2>&1 | tee "$OUT/p2-hpa-sin-requests.txt"
SQL="SELECT count(*) AS productos, max(id) AS ultimo_id FROM products"
{
  echo '$ antes'; $K exec db-0 -- psql -U andes -d andes -c "$SQL"
  echo "pod uid: $($K get pod db-0 -o jsonpath='{.metadata.uid}')  pvc: $($K get pvc data-db-0 -o jsonpath='{.spec.volumeName}')"
  echo; echo '$ kubectl delete pod db-0'; $K delete pod db-0
  $K rollout status statefulset/db --timeout=180s | tail -1
  sleep 5
  echo; echo '$ despues'; $K exec db-0 -- psql -U andes -d andes -c "$SQL"
  echo "pod uid: $($K get pod db-0 -o jsonpath='{.metadata.uid}')  pvc: $($K get pvc data-db-0 -o jsonpath='{.spec.volumeName}')"
} 2>&1 | tee "$OUT/p3-borrar-db.txt"
