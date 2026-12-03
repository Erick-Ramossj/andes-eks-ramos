#!/usr/bin/env bash
# Fases 5-7 · Despliega la aplicación en EKS (Secret + manifiestos + HPA + Ingress).
# Uso: scripts/deploy.sh [version, por defecto v1.0.0]
set -euo pipefail
VERSION="${1:-v1.0.0}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REGISTRY="$(terraform -chdir="$ROOT/infra" output -raw ecr_registry)"

"$ROOT/scripts/bootstrap-secret.sh"

kubectl kustomize "$ROOT/k8s/overlays/eks" \
  | sed "s#ECR_REGISTRY#${REGISTRY}#g; s#:v1.0.0#:${VERSION}#g" \
  | kubectl apply -f -

kubectl -n andes-prod rollout status statefulset/db --timeout=300s
kubectl -n andes-prod rollout status deployment/api --timeout=300s
kubectl -n andes-prod rollout status deployment/frontend --timeout=300s

echo
echo "Esperando el ALB (puede tardar 2-3 minutos)..."
for _ in $(seq 1 40); do
  HOST="$(kubectl -n andes-prod get ingress andes-market -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
  [[ -n "$HOST" ]] && break
  sleep 10
done
echo "URL pública: http://${HOST:-<pendiente>}"
