#!/usr/bin/env bash
# Crea el Secret db-credentials con contraseña aleatoria (nunca va a Git).
# Idempotente: si ya existe, no lo toca (para no cambiar la clave de una BD con datos).
set -euo pipefail
NS="${NAMESPACE:-andes-prod}"

kubectl get namespace "$NS" >/dev/null 2>&1 || kubectl create namespace "$NS"

if kubectl -n "$NS" get secret db-credentials >/dev/null 2>&1; then
  echo "Secret db-credentials ya existe en $NS: se conserva."
  exit 0
fi

PASS="${DB_PASSWORD:-$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 24)}"
kubectl -n "$NS" create secret generic db-credentials \
  --from-literal=POSTGRES_USER=andes \
  --from-literal=POSTGRES_PASSWORD="$PASS" \
  --from-literal=POSTGRES_DB=andes
echo "Secret db-credentials creado en $NS."
