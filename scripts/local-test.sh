#!/usr/bin/env bash
# Práctica local ANTES de gastar créditos: minikube (driver docker).
# Uso: scripts/local-test.sh up | down
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

case "${1:-up}" in
  up)
    minikube start --driver=docker --cpus=2 --memory=3072
    minikube addons enable metrics-server
    eval "$(minikube docker-env)"
    docker build -t andes-api:local --build-arg APP_VERSION=local "$ROOT/apps/api"
    docker build -t andes-frontend:local --build-arg BUILD_VERSION=local "$ROOT/apps/frontend"
    "$ROOT/scripts/bootstrap-secret.sh"
    kubectl apply -k "$ROOT/k8s/overlays/local"
    kubectl -n andes-prod rollout status statefulset/db --timeout=180s
    kubectl -n andes-prod rollout status deployment/api --timeout=180s
    kubectl -n andes-prod rollout status deployment/frontend --timeout=180s
    kubectl -n andes-prod get all
    echo
    echo "Abrir la tienda:  kubectl -n andes-prod port-forward svc/frontend 8080:80   ->  http://localhost:8080"
    ;;
  down)
    minikube delete
    ;;
esac
