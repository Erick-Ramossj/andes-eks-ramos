#!/usr/bin/env bash
# Comprueba que no quedan recursos facturables DE ESTE PROYECTO (etiqueta Proyecto=AP7).
# Cada sección debe mostrar [] (la cuenta puede tener recursos de otros proyectos: no se listan).
set -uo pipefail
REGION="${AWS_REGION:-us-east-1}"
T="Name=tag:Proyecto,Values=AP7"

echo "== Clústeres EKS =="
aws eks list-clusters --region "$REGION" --query 'clusters' --output json
echo "== Load Balancers (ALB/NLB) =="
aws elbv2 describe-load-balancers --region "$REGION" --query 'LoadBalancers[].LoadBalancerArn' --output json
echo "== NAT Gateways activos =="
aws ec2 describe-nat-gateways --region "$REGION" --filter "Name=state,Values=pending,available" "$T" --query 'NatGateways[].NatGatewayId' --output json
echo "== Instancias EC2 (nodos) activas =="
aws ec2 describe-instances --region "$REGION" --filters "$T" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query 'Reservations[].Instances[].InstanceId' --output json
echo "== Volúmenes EBS del proyecto =="
aws ec2 describe-volumes --region "$REGION" --filters "$T" --query 'Volumes[].VolumeId' --output json
echo "== Elastic IPs del proyecto =="
aws ec2 describe-addresses --region "$REGION" --filters "$T" --query 'Addresses[].AllocationId' --output json
echo "== VPCs del proyecto =="
aws ec2 describe-vpcs --region "$REGION" --filters "$T" --query 'Vpcs[].VpcId' --output json
echo "== Repositorios ECR =="
aws ecr describe-repositories --region "$REGION" --query 'repositories[].repositoryName' --output json 2>/dev/null || echo "[]"
