#!/usr/bin/env bash
# Fase 4 · Construye y publica las imágenes en ECR con etiqueta de versión.
# Uso: scripts/build-push.sh v1.0.0 [api|frontend|all]
set -euo pipefail
VERSION="${1:?Uso: build-push.sh <version, ej. v1.0.0> [api|frontend|all]}"
WHAT="${2:-all}"
REGION="${AWS_REGION:-us-east-1}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

REGISTRY="$(terraform -chdir="$ROOT/infra" output -raw ecr_registry)"
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$REGISTRY"

if [[ "$WHAT" == "api" || "$WHAT" == "all" ]]; then
  docker build --provenance=false --sbom=false -t "$REGISTRY/andes-api:$VERSION" --build-arg APP_VERSION="$VERSION" "$ROOT/apps/api"
  docker push "$REGISTRY/andes-api:$VERSION"
fi
if [[ "$WHAT" == "frontend" || "$WHAT" == "all" ]]; then
  docker build --provenance=false --sbom=false -t "$REGISTRY/andes-frontend:$VERSION" --build-arg BUILD_VERSION="$VERSION" "$ROOT/apps/frontend"
  docker push "$REGISTRY/andes-frontend:$VERSION"
fi
echo "Publicado $WHAT $VERSION en $REGISTRY"
