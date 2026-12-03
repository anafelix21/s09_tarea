#!/usr/bin/env bash
# Phase 8. Usage: BASE_URL=http://<alb> IMAGE=<registry>/andes-api scripts/rolling-test.sh <output-dir>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:-docs/evidencias/aws}; mkdir -p "$OUT"
K="kubectl -n andes-prod"
LOG="$OUT/f8-curl-bucle.txt"
CID=$(docker run -d ${DOCKER_ARGS:-} --entrypoint sh curlimages/curl -c \
  "while true; do rm -f /tmp/b; curl -s -m 5 -o /tmp/b -w '%{http_code} ' $BASE_URL/api/products; grep -o '\"version\":\"[^\"]*\"' /tmp/b 2>/dev/null || echo sin-version; sleep 0.2; done")
trap 'docker rm -f $CID >/dev/null 2>&1 || true' EXIT
sleep 5
$K set image deploy/api api="$IMAGE:v1.1.0"
$K annotate deploy/api kubernetes.io/change-cause="api v1.1.0: campo version" --overwrite
$K rollout status deploy/api --timeout=300s | tee "$OUT/f8-rollout-v110.txt"
sleep 25
docker logs "$CID" > "$LOG" 2>&1
{ echo "Resumen (codigo HTTP + version):"; sort "$LOG" | uniq -c; echo; echo "Primeras lineas:"; head -3 "$LOG"; echo "..."; echo "Ultimas lineas:"; tail -3 "$LOG"; } > "$OUT/f8-curl-resumen.txt"
cat "$OUT/f8-curl-resumen.txt"

{
  echo "\$ kubectl set image deploy/api api=$IMAGE:v1.2.0   (la etiqueta no existe)"
  $K set image deploy/api api="$IMAGE:v1.2.0"
  $K annotate deploy/api kubernetes.io/change-cause="api v1.2.0: etiqueta inexistente" --overwrite >/dev/null
  echo; echo '$ kubectl rollout status deploy/api --timeout=45s'; $K rollout status deploy/api --timeout=45s || true
  echo; echo '$ kubectl get pods -l app=api'; $K get pods -l app=api
  BAD=$($K get pods -l app=api -o jsonpath="{range .items[?(@.spec.containers[0].image=='$IMAGE:v1.2.0')]}{.metadata.name}{end}")
  echo; echo "\$ kubectl describe pod $BAD"; $K describe pod "$BAD" | sed -n '/^Events/,$p'
  echo; echo "\$ kubectl logs $BAD"; $K logs "$BAD" || true
} 2>&1 | tee "$OUT/f8-fallo-v120.txt"
{
  echo '$ kubectl rollout undo deploy/api'; $K rollout undo deploy/api; $K rollout status deploy/api --timeout=120s
  echo; echo '$ kubectl rollout history deploy/api'; $K rollout history deploy/api
  echo '$ imagen activa'; $K get deploy api -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
} 2>&1 | tee "$OUT/f8-rollback.txt"
echo "Bucle completo (incluye el fallo y el rollback):"
docker logs "$CID" > "$LOG" 2>&1
{ echo; echo "Bucle completo, incluidos el fallo y el rollback:"; sort "$LOG" | uniq -c; } | tee -a "$OUT/f8-curl-resumen.txt"
