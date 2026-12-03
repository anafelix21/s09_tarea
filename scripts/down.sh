#!/usr/bin/env bash
# Destroys everything and checks that nothing billable is left.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=docs/evidencias/aws; mkdir -p "$OUT"
tf() { terraform -chdir=infra output -raw "$1"; }
REGION=$(tf region); CLUSTER=$(tf cluster_name); VPC=$(tf vpc_id)
aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER"

# The controllers must remove the ALB and the EBS volume while they still exist
kubectl delete namespace andes-prod --ignore-not-found --timeout=600s
for _ in $(seq 30); do [ -z "$(kubectl get pv -o name)" ] && break; sleep 10; done
[ -z "$(kubectl get pv -o name)" ] || { echo "Quedan volumenes; no se destruye el cluster"; exit 1; }

terraform -chdir=infra destroy -auto-approve | tee "$OUT/f9-destroy-completo.log" | tail -5 | tee "$OUT/f9-destroy.txt"
for lg in $(aws logs describe-log-groups --region "$REGION" --query "logGroups[?contains(logGroupName,'$CLUSTER')].logGroupName" --output text); do
  MSYS_NO_PATHCONV=1 aws logs delete-log-group --region "$REGION" --log-group-name "$lg"
done
{
  echo "== Verificacion $(date)"
  echo "-- Clusters";      aws eks list-clusters --region "$REGION" --query clusters
  echo "-- ALB";           aws elbv2 describe-load-balancers --region "$REGION" --query "LoadBalancers[?VpcId=='$VPC'].LoadBalancerName"
  echo "-- NAT Gateway";   aws ec2 describe-nat-gateways --region "$REGION" --filter Name=state,Values=pending,available,deleting --query "NatGateways[].NatGatewayId"
  echo "-- Volumenes EBS"; aws ec2 describe-volumes --region "$REGION" --query "Volumes[].VolumeId"
  echo "-- IP elasticas";  aws ec2 describe-addresses --region "$REGION" --query "Addresses[].PublicIp"
  echo "-- Instancias";    aws ec2 describe-instances --region "$REGION" --filters Name=instance-state-name,Values=pending,running,stopping,stopped --query "Reservations[].Instances[].InstanceId"
} | tee "$OUT/f9-limpieza.txt"
