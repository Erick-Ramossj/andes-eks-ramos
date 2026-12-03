#!/usr/bin/env bash
# Fase 9 · Destruye TODO sin dejar ALB, NAT ni volúmenes EBS huérfanos.
# Orden importante: primero lo que Kubernetes creó fuera de Terraform (ALB, EBS).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REGION="${AWS_REGION:-us-east-1}"

echo "1) Eliminando Ingress (borra el ALB y sus target groups)..."
kubectl -n andes-prod delete ingress --all --wait=true --timeout=300s || true

echo "2) Eliminando StatefulSet y PVC (borra el volumen EBS)..."
kubectl -n andes-prod delete statefulset db --wait=true --timeout=120s || true
kubectl -n andes-prod delete pvc --all --wait=true --timeout=180s || true
kubectl delete namespace andes-prod --wait=true --timeout=180s || true

echo "3) Pausa para que AWS libere ENIs y balanceadores..."
sleep 45

echo "4) terraform destroy..."
terraform -chdir="$ROOT/infra" destroy -auto-approve

echo "5) Verificación..."
"$ROOT/scripts/verify-destroy.sh"
