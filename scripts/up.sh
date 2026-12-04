#!/usr/bin/env bash
# Creates everything from zero: infrastructure, images, Secret and application.
set -euo pipefail
cd "$(dirname "$0")/.."
terraform -chdir=infra init -input=false
terraform -chdir=infra apply -auto-approve
tf() { terraform -chdir=infra output -raw "$1"; }
REGION=$(tf region); REG=$(tf ecr_registry); CLUSTER=$(tf cluster_name)

aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER"
# Windows Credential Manager rejects long ECR tokens: keep it in a temporary config instead
DOCKER_CONFIG=$(mktemp -d); export DOCKER_CONFIG
trap 'rm -rf "$DOCKER_CONFIG"' EXIT
AUTH=$(printf 'AWS:%s' "$(aws ecr get-login-password --region "$REGION" | tr -d '
')" | base64 -w0)
(umask 077; printf '{"auths":{"%s":{"auth":"%s"}}}' "$REG" "$AUTH" > "$DOCKER_CONFIG/config.json")

# Each image is built from its Git tag, so a version always has the same content
push() { # app version
  local img="$REG/andes-$1:$2"
  aws ecr describe-images --region "$REGION" --repository-name "andes-$1" --image-ids imageTag="$2" >/dev/null 2>&1 && return
  git archive "$2:apps/$1" | docker build --platform linux/amd64 --provenance=false --build-arg APP_VERSION="$2" -t "$img" -
  docker push "$img"
}
push api v1.0.0
push api v1.1.0
push frontend v1.0.0

bash scripts/secret.sh
kubectl kustomize k8s/overlays/eks \
  | sed -E "s#image: andes-(api|frontend):#image: $REG/andes-\1:#; s#ALUMNO_TAG#$(tf alumno)#" \
  | kubectl apply -f -
kubectl -n andes-prod annotate deploy/api kubernetes.io/change-cause="api v1.0.0: version inicial" --overwrite
kubectl -n andes-prod rollout status statefulset/db --timeout=300s
kubectl -n andes-prod rollout status deploy/api --timeout=300s
kubectl -n andes-prod rollout status deploy/frontend --timeout=300s

for _ in $(seq 60); do
  HOST=$(kubectl -n andes-prod get ingress andes -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
  [ -n "$HOST" ] && curl -sf -o /dev/null "http://$HOST/api/products" && break
  sleep 10
done
echo "Tienda:           http://${HOST:-pendiente}"
echo "AWS_ROLE_ARN:     $(tf github_role_arn)   (variable del repositorio en GitHub)"
