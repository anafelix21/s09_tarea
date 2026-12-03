#!/usr/bin/env bash
# Saves the AWS command outputs the report needs. Run it with the cluster up.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT=docs/evidencias/aws; mkdir -p "$OUT"
tf() { terraform -chdir=infra output -raw "$1"; }
REGION=$(tf region); CLUSTER=$(tf cluster_name)
HOST=$(kubectl -n andes-prod get ingress andes -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
run() { echo "\$ $*"; "$@" 2>&1; echo; }
# Hide the account id and public node addresses before saving
save() { sed -E 's/[0-9]{12}/<cuenta>/g' > "$OUT/$1"; }
run aws ec2 describe-subnets --region "$REGION" --filters Name=vpc-id,Values="$(tf vpc_id)" --query 'Subnets[].[CidrBlock,AvailabilityZone,MapPublicIpOnLaunch]' --output table | save f1-subredes.txt
run kubectl get nodes -o wide | save f2-nodos.txt
{ run kubectl get pods -n kube-system; run kubectl top nodes; run aws eks list-pod-identity-associations --region "$REGION" --cluster-name "$CLUSTER" --query 'associations[].[namespace,serviceAccount]' --output text; } | save f3-complementos.txt
{ for r in andes-api andes-frontend; do run aws ecr describe-images --region "$REGION" --repository-name $r --query 'imageDetails[].[imageTags[0],imageScanStatus.status]' --output text; done; } | save f4-ecr.txt
run kubectl get all,pvc -n andes-prod | save f5-get-all.txt
{ run curl -s -XPOST -H 'content-type: application/json' -d '{"name":"Quinua real 1kg","price":18.5}' "http://$HOST/api/products"; run curl -s "http://$HOST/api/products"; } | save f5-crear-listar.txt
run kubectl -n andes-prod describe ingress andes | save f6-ingress.txt
MSYS_NO_PATHCONV=1 aws logs filter-log-events --region "$REGION" --log-group-name "/aws/containerinsights/$CLUSTER/application" --filter-pattern '"/api/products"' --max-items 8 --query 'events[].message' --output text 2>&1 | cut -c1-300 | save f9-logs.txt
ls "$OUT"
