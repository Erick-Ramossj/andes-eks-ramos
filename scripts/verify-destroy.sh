#!/usr/bin/env bash
# Comprueba que no quedan recursos facturables. Cada sección debe mostrar [] / vacío.
set -uo pipefail
REGION="${AWS_REGION:-us-east-1}"
Q='Proyecto,Values=AP7'

echo "== Clústeres EKS =="
aws eks list-clusters --region "$REGION" --query 'clusters' --output json
echo "== Load Balancers (ALB/NLB) =="
aws elbv2 describe-load-balancers --region "$REGION" --query 'LoadBalancers[].LoadBalancerArn' --output json
echo "== NAT Gateways activos =="
aws ec2 describe-nat-gateways --region "$REGION" --filter "Name=state,Values=pending,available" --query 'NatGateways[].NatGatewayId' --output json
echo "== Volúmenes EBS =="
aws ec2 describe-volumes --region "$REGION" --query 'Volumes[].VolumeId' --output json
echo "== Elastic IPs =="
aws ec2 describe-addresses --region "$REGION" --query 'Addresses[].AllocationId' --output json
echo "== VPCs no predeterminadas =="
aws ec2 describe-vpcs --region "$REGION" --filters "Name=isDefault,Values=false" --query 'Vpcs[].VpcId' --output json
echo "== Repositorios ECR =="
aws ecr describe-repositories --region "$REGION" --query 'repositories[].repositoryName' --output json 2>/dev/null || echo "[]"
echo "== Recursos con etiqueta $Q =="
aws resourcegroupstaggingapi get-resources --region "$REGION" --tag-filters "Key=Proyecto,Values=AP7" --query 'ResourceTagMappingList[].ResourceARN' --output json
